import 'dart:io';

import '../db/social_manager_database.dart';
import '../models/post_status.dart';
import 'worker_client.dart';
import 'worker_config.dart';

/// What one synchronisation round did.
class SyncReport {
  const SyncReport({
    this.handedOff = 0,
    this.applied = 0,
    this.uploaded = 0,
    this.reachable = false,
    this.problem = '',
  });

  final int handedOff;
  final int applied;
  final int uploaded;
  final bool reachable;
  final String problem;

  bool get didSomething => handedOff > 0 || applied > 0 || uploaded > 0;
}

/// Moves work to the worker, and outcomes back.
///
/// Runs when the operator opens the queue or presses Refresh, not on a timer.
/// The worker is the thing that has to be punctual; the desktop only has to be
/// honest about what it knows, and polling every thirty seconds so a screen
/// nobody is looking at stays fresh is a cost with no reader.
class WorkerSync {
  WorkerSync({required this.client, SocialDatabase? database})
    : db = database ?? SocialDatabase.instance;

  final WorkerClient client;
  final SocialDatabase db;

  static Future<WorkerSync> load() async =>
      WorkerSync(client: WorkerClient(config: await WorkerConfig.load()));

  Future<SyncReport> run({DateTime? now}) async {
    if (!client.enabled) {
      return const SyncReport(problem: 'No worker is set up on this install.');
    }

    final health = await client.health();
    if (health == null) {
      // Deliberately does not hand anything off. Queuing into a worker that is
      // not answering would leave targets marked `queued at the worker` when
      // no worker has them, which is the one lie this screen must not tell.
      return const SyncReport(
        problem:
            'The worker did not answer. Nothing was handed to it, so nothing '
            'is waiting anywhere it should not be.',
      );
    }

    final applied = await _readOutcomes();
    final due = await db.targetsToHandOff();
    final handedOff = await _handOff(due);

    // A round that hands over nothing when something was due is the failure
    // this product is least able to afford being quiet about: the operator
    // reads "0" and concludes the feature works, and the post never goes out.
    // So the count and the reason travel together.
    final skipped = due.length - handedOff;
    final problems = <String>[
      if (!health.mediaLooksConfigured)
        'The worker has no public media address set, so Instagram will have '
            'nowhere to fetch pictures from. Set MEDIA_PUBLIC_BASE.',
      if (skipped > 0)
        '$skipped could not be handed over: $_lastHandOffProblem',
    ];

    return SyncReport(
      handedOff: handedOff,
      applied: applied,
      uploaded: _uploaded,
      reachable: true,
      problem: problems.join('  '),
    );
  }

  /// Outcomes first, hand-off second.
  ///
  /// The order matters. Reading first means a target the worker has already
  /// finished is marked sent before the hand-off pass looks at it, so it is
  /// never offered to the worker a second time.
  Future<int> _readOutcomes() async {
    final cursor = await db.outcomeCursor();
    final outcomes = await client.outcomes(since: cursor);
    if (outcomes.isEmpty) return 0;

    var applied = 0;
    var highest = cursor;
    for (final outcome in outcomes) {
      final changed = await db.applyOutcome(
        targetId: outcome.targetId,
        state: outcome.state,
        externalPostId: outcome.externalPostId,
        message: outcome.message,
      );
      if (changed) applied++;
      if (outcome.id > highest) highest = outcome.id;
    }
    // Advanced even for outcomes that changed nothing. They have been seen,
    // and re-reading them forever would grow the round without end.
    await db.setOutcomeCursor(highest);
    return applied;
  }

  /// Why the last round left something behind. Empty when it did not.
  String _lastHandOffProblem = '';
  int _uploaded = 0;

  Future<int> _handOff(List<Map<String, Object?>> due) async {
    var count = 0;
    _lastHandOffProblem = '';
    _uploaded = 0;

    for (final target in due) {
      final targetId = target['id'] as int;
      final postId = target['post_id'] as int;
      final scheduledRaw = target['scheduled_for'] as String?;
      if (scheduledRaw == null) continue;
      final scheduledFor = DateTime.tryParse(scheduledRaw);
      if (scheduledFor == null) continue;

      final mediaIds = await _uploadMediaFor(targetId, postId);
      if (mediaIds == null) {
        // Left where it is, to be retried next round. Never handed over
        // without its media: Instagram fetches the picture from a URL, so a
        // post whose media never reached the worker would fail at the
        // platform rather than here, hours later and with a worse message.
        continue;
      }

      final jobId = await client.enqueue(
        targetId: targetId,
        workerChannelRef: (target['worker_ref'] ?? '') as String,
        caption: (target['caption'] ?? '') as String,
        mediaIds: mediaIds,
        scheduledFor: scheduledFor,
        idempotencyKey: (target['idempotency_key'] ?? '') as String,
      );
      if (jobId == null) {
        _lastHandOffProblem =
            'the worker would not accept the job. Check that the accounts are '
            'still connected there.';
        continue;
      }

      await db.markQueuedAtWorker(targetId, jobId);
      count++;
    }
    return count;
  }

  /// Gets this target's media into R2 and returns the worker's ids for them.
  ///
  /// Returns null rather than an empty list when an upload fails, because the
  /// two mean opposite things: an empty list is a text post, and a failure
  /// must not become one.
  Future<List<String>?> _uploadMediaFor(int targetId, int postId) async {
    final media = await db.mediaForTarget(targetId, postId);
    final ids = <String>[];

    for (final item in media) {
      final existing = (item['remote_url'] ?? '') as String;
      final workerId = _workerIdFrom(existing);
      if (workerId != null) {
        ids.add(workerId);
        continue;
      }

      final path = (item['path'] ?? '') as String;
      final uploaded = await client.uploadMedia(path);
      if (uploaded == null) {
        final name = (item['filename'] ?? 'a file') as String;
        _lastHandOffProblem = File(path).existsSync()
            ? 'the worker would not take $name. It may be over the 8MB '
                  'Instagram allows.'
            : 'the file $name is missing from this machine.';
        return null;
      }
      _uploaded++;

      await db.setMediaRemoteUrl(
        item['id'] as int,
        '${uploaded.id}|${uploaded.url}',
      );
      ids.add(uploaded.id);
    }
    return ids;
  }

  /// `remote_url` holds `<worker id>|<public url>`.
  ///
  /// One column rather than two because the id is meaningless without the URL
  /// and the URL is unusable without the id — they are one fact about where
  /// this file now lives, and a migration for the pair was not worth it.
  static String? _workerIdFrom(String stored) {
    if (stored.isEmpty) return null;
    final parts = stored.split('|');
    return parts.length == 2 && parts.first.isNotEmpty ? parts.first : null;
  }

  static String? publicUrlFrom(String stored) {
    final parts = stored.split('|');
    return parts.length == 2 && parts.last.isNotEmpty ? parts.last : null;
  }

  /// Matches the desktop's channels up with the worker's.
  ///
  /// Run after a connect. The worker is the authority on what is actually
  /// connected — it is the only side holding a credential — so an account it
  /// does not know about is marked dead here regardless of what this database
  /// previously believed.
  Future<int> linkChannels() async {
    final remote = await client.channels();
    if (remote.isEmpty) return 0;

    final local = await db.channels();
    var linked = 0;

    for (final channel in local) {
      final platform = (channel['platform'] ?? '') as String;
      final handle = ((channel['handle'] ?? '') as String).toLowerCase();

      final match = remote.where((r) {
        final sameHandle = ((r['handle'] ?? '') as String).toLowerCase() == handle;
        return (r['platform'] ?? '') == platform && sameHandle;
      }).firstOrNull;

      if (match == null) continue;
      await db.linkChannelToWorker(
        channel['id'] as int,
        (match['id'] ?? '') as String,
      );
      await db.setChannelState(
        channel['id'] as int,
        (match['state'] ?? 'connected') as String,
        expiresAt: DateTime.tryParse((match['expires_at'] ?? '') as String? ?? ''),
      );
      linked++;
    }
    return linked;
  }
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}

/// The statuses that mean "the worker has this now".
const workerHeldStatuses = {TargetStatus.queued};
