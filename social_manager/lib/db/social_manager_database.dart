import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/theye_pos.dart';

import '../models/platform.dart';
import '../models/post_status.dart';

/// Social Manager's database.
///
/// The eight tables every THEYE till has come from [PosCoreSchema.create].
/// What is written out here is a publishing schedule, and its shape is driven
/// by one fact that took real research to establish:
///
/// **A post is not a row.** One composed idea goes to several platforms, and
/// each of them has its own caption, its own media, its own send time, its own
/// failure and its own external id. A single `posts` row with four status
/// columns cannot express "Instagram published, TikTok failed, do not retry
/// Instagram" — and that is the normal case, not the edge one.
///
/// So: `posts` is the idea, `targets` is the work, and every status question
/// anybody actually asks is a question about targets.
///
/// The other load-bearing decisions, each with its reason:
///
///  * **`policy` is a table.** Every published limit — 100 posts/24h, JPEG
///    only, 8MB, 4:5 to 1.91:1 — has moved in the last eighteen months. A
///    limit compiled into a release is wrong in whichever month the platform
///    changes it.
///  * **`metrics` is long, not wide.** Meta deprecated `impressions`,
///    `profile_views` and `website_clicks` in Graph API v21 and folded them
///    into `views`. A table with an `impressions` column would today hold a
///    column the platform no longer returns.
///  * **No token is ever stored here.** `channels` holds a *state* —
///    connected, expiring, dead — and nothing that could publish anything.
///    Credentials live server-side, from phase 2 onward.
///
/// The full write-up is `build/RESEARCH/social-platforms.md`.
class SocialDatabase {
  SocialDatabase._();
  static final SocialDatabase instance = SocialDatabase._();

  static const productSalt = 'social_manager';

  /// Bumped whenever a table changes. Every bump needs a step in `_upgrade`
  /// *and* the same DDL in [_create].
  ///
  /// 2 — the worker landed. Targets carry the worker's job id, channels carry
  /// its channel id, and `worker_sync` remembers how far the outcome feed has
  /// been read.
  static const schemaVersion = 2;

  Database? _db;

  /// Overrides the database location. For tests: [TheyeStorage] resolves to a
  /// real, stable, user-visible folder by design.
  static String? debugDatabasePath;

  static void initialiseFactory() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }

  Future<Database> get db async {
    final existing = _db;
    if (existing != null) return existing;

    initialiseFactory();
    return _db = await databaseFactory.openDatabase(
      debugDatabasePath ?? await TheyeStorage.databaseFile('social.db'),
      options: OpenDatabaseOptions(
        version: schemaVersion,
        onCreate: _create,
        onUpgrade: _upgrade,
        onOpen: (d) => d.execute('PRAGMA foreign_keys = ON'),
      ),
    );
  }

  Future<void> _create(Database d, int version) async {
    await PosCoreSchema.create(d, productSalt: productSalt);

    // A connected account, called `channels` because `PosCoreSchema` already
    // owns `accounts` — that one is the ledger's chart of accounts, and two
    // tables of that name in one database is a collision SQLite reports at
    // create time and a maintainer spends an afternoon on. "Channel" is also
    // what the rest of this industry calls the thing.
    //
    // **Never a token** — see the class comment. Phase
    // one has no tokens at all; the row exists so the composer knows what a
    // post could be aimed at, and so the dashboard can say what is not
    // connected yet.
    await d.execute('''
      CREATE TABLE channels(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        platform TEXT NOT NULL,
        handle TEXT NOT NULL,
        display_name TEXT NOT NULL DEFAULT '',
        account_type TEXT NOT NULL DEFAULT '',
        external_id TEXT NOT NULL DEFAULT '',
        connected_at TEXT,
        expires_at TEXT,
        token_state TEXT NOT NULL DEFAULT 'dead',
        worker_ref TEXT NOT NULL DEFAULT '',
        audited INTEGER NOT NULL DEFAULT 0,
        last_error TEXT NOT NULL DEFAULT '',
        active INTEGER NOT NULL DEFAULT 1,
        UNIQUE(platform, handle))
    ''');

    // The idea. Deliberately thin: everything platform-specific is on the
    // target, because the moment a caption is shared between platforms
    // somebody wants a different one for TikTok.
    //
    // source_* are nullable and unused in phase one. They are the hook for
    // "post this menu item" from another THEYE product later, added now so
    // that is not a migration then.
    await d.execute('''
      CREATE TABLE posts(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL DEFAULT '',
        body TEXT NOT NULL DEFAULT '',
        status TEXT NOT NULL DEFAULT 'draft',
        created_at TEXT NOT NULL,
        created_by TEXT NOT NULL DEFAULT '',
        source_product TEXT,
        source_table TEXT,
        source_row_id INTEGER)
    ''');

    // **The table this product is about.** One row per platform per post.
    //
    // `idempotency_key` is not decoration: a worker that retries after a
    // timeout it never saw the response to will publish twice, and a double
    // post is the one failure a client notices immediately and never forgets.
    await d.execute('''
      CREATE TABLE targets(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        post_id INTEGER NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
        channel_id INTEGER NOT NULL REFERENCES channels(id) ON DELETE CASCADE,
        caption TEXT NOT NULL DEFAULT '',
        scheduled_for TEXT,
        status TEXT NOT NULL DEFAULT 'draft',
        external_post_id TEXT NOT NULL DEFAULT '',
        idempotency_key TEXT NOT NULL DEFAULT '',
        attempts INTEGER NOT NULL DEFAULT 0,
        next_attempt_at TEXT,
        last_error TEXT NOT NULL DEFAULT '',
        sent_at TEXT,
        worker_job_id TEXT NOT NULL DEFAULT '',
        UNIQUE(post_id, channel_id))
    ''');

    // Imported into the company's own folder, never referenced where it was
    // picked from — same rule as the company logo, for the same reason: a
    // path into somebody's Downloads stops working the moment it is tidied.
    //
    // `remote_url` stays null through phase one. It is where the public URL
    // lands once media is uploaded, which is the thing Instagram requires.
    await d.execute('''
      CREATE TABLE media(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        path TEXT NOT NULL,
        filename TEXT NOT NULL,
        sha256 TEXT NOT NULL DEFAULT '',
        is_video INTEGER NOT NULL DEFAULT 0,
        bytes INTEGER NOT NULL DEFAULT 0,
        width INTEGER NOT NULL DEFAULT 0,
        height INTEGER NOT NULL DEFAULT 0,
        remote_url TEXT,
        added_at TEXT NOT NULL)
    ''');

    // Media on the post is the default; media on a target overrides it. That
    // is how a 9:16 cut goes to TikTok while a 4:5 crop goes to Instagram
    // without either of them being a different post.
    await d.execute('''
      CREATE TABLE post_media(
        post_id INTEGER NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
        media_id INTEGER NOT NULL REFERENCES media(id) ON DELETE CASCADE,
        sort_order INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY(post_id, media_id))
    ''');
    await d.execute('''
      CREATE TABLE target_media(
        target_id INTEGER NOT NULL REFERENCES targets(id) ON DELETE CASCADE,
        media_id INTEGER NOT NULL REFERENCES media(id) ON DELETE CASCADE,
        sort_order INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY(target_id, media_id))
    ''');

    // Long, not wide. See the class comment.
    await d.execute('''
      CREATE TABLE metrics(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        target_id INTEGER NOT NULL REFERENCES targets(id) ON DELETE CASCADE,
        metric TEXT NOT NULL,
        value REAL NOT NULL,
        captured_at TEXT NOT NULL,
        UNIQUE(target_id, metric, captured_at))
    ''');

    // Every published limit, as rows an operator can edit when a platform
    // moves one.
    await d.execute('''
      CREATE TABLE policy(
        platform TEXT PRIMARY KEY,
        caption_limit INTEGER NOT NULL,
        daily_cap INTEGER NOT NULL,
        cap_window_hours INTEGER NOT NULL DEFAULT 24,
        image_formats TEXT NOT NULL,
        max_image_bytes INTEGER NOT NULL,
        min_aspect REAL NOT NULL,
        max_aspect REAL NOT NULL,
        needs_media INTEGER NOT NULL DEFAULT 0,
        note TEXT NOT NULL DEFAULT '')
    ''');

    await _createWorkerSync(d);

    await d.execute('CREATE INDEX idx_targets_post ON targets(post_id)');
    await d.execute(
      'CREATE INDEX idx_targets_due ON targets(status, scheduled_for)',
    );

    await _seedPolicy(d);
  }

  /// Migrations. Each step is what a version bump added, and nothing else — a
  /// step that "tidies up" while it is there is a step that cannot be reasoned
  /// about when a database three versions old turns up.
  Future<void> _upgrade(Database d, int from, int to) async {
    if (from < 2) await _addWorkerColumns(d);
  }

  static Future<void> _addWorkerColumns(Database d) async {
    await d.execute(
      "ALTER TABLE targets ADD COLUMN worker_job_id TEXT NOT NULL DEFAULT ''",
    );
    await d.execute(
      "ALTER TABLE channels ADD COLUMN worker_ref TEXT NOT NULL DEFAULT ''",
    );
    await _createWorkerSync(d);
  }

  /// How far the worker's outcome feed has been read.
  ///
  /// One row, and a cursor rather than a timestamp: the worker's outcomes are
  /// append-only with a monotonic id, so "everything after id N" is exact where
  /// "everything since 10:04" would double-apply anything written in the same
  /// second, and clock skew between a Ugandan desktop and a Cloudflare edge is
  /// not a thing worth betting a duplicate post on.
  static Future<void> _createWorkerSync(Database d) async {
    await d.execute('''
      CREATE TABLE worker_sync(
        id INTEGER PRIMARY KEY CHECK (id = 1),
        outcome_cursor INTEGER NOT NULL DEFAULT 0,
        last_polled_at TEXT)
    ''');
    await d.insert('worker_sync', {'id': 1, 'outcome_cursor': 0});
  }

  /// Seeds what the platforms currently allow, all of it editable afterwards.
  static Future<void> _seedPolicy(Database d) async {
    for (final p in PlatformPolicy.defaults) {
      await d.insert('policy', {
        'platform': p.platform.id,
        'caption_limit': p.captionLimit,
        'daily_cap': p.dailyCap,
        'cap_window_hours': p.capWindow.inHours,
        'image_formats': p.imageFormats.join(','),
        'max_image_bytes': p.maxImageBytes,
        'min_aspect': p.minAspect,
        'max_aspect': p.maxAspect,
        'needs_media': p.needsMedia ? 1 : 0,
        'note': p.note,
      });
    }
  }

  // --------------------------------------------------------------- policy

  /// The limits as the operator currently has them — **not** the constants.
  Future<PlatformPolicy> policyFor(Platform platform) async {
    final rows = await (await db).query(
      'policy',
      where: 'platform = ?',
      whereArgs: [platform.id],
      limit: 1,
    );
    if (rows.isEmpty) return PlatformPolicy.forPlatform(platform);
    final r = rows.first;
    return PlatformPolicy(
      platform: platform,
      captionLimit: r['caption_limit'] as int,
      dailyCap: r['daily_cap'] as int,
      capWindow: Duration(hours: r['cap_window_hours'] as int),
      imageFormats: (r['image_formats'] as String)
          .split(',')
          .where((s) => s.isNotEmpty)
          .toList(),
      maxImageBytes: r['max_image_bytes'] as int,
      minAspect: (r['min_aspect'] as num).toDouble(),
      maxAspect: (r['max_aspect'] as num).toDouble(),
      needsMedia: r['needs_media'] == 1,
      note: (r['note'] ?? '') as String,
    );
  }

  Future<void> setPolicy(
    Platform platform, {
    int? captionLimit,
    int? dailyCap,
    int? maxImageBytes,
  }) async {
    if (captionLimit != null && captionLimit < 1) {
      throw ArgumentError('A caption limit below one character is a typo');
    }
    if (dailyCap != null && dailyCap < 1) {
      throw ArgumentError('A daily cap of zero would stop every post');
    }
    final values = <String, Object?>{
      if (captionLimit != null) 'caption_limit': captionLimit,
      if (dailyCap != null) 'daily_cap': dailyCap,
      if (maxImageBytes != null) 'max_image_bytes': maxImageBytes,
    };
    if (values.isEmpty) return;
    await (await db).update(
      'policy',
      values,
      where: 'platform = ?',
      whereArgs: [platform.id],
    );
  }

  // -------------------------------------------------------------- channels

  Future<int> addChannel({
    required Platform platform,
    required String handle,
    String displayName = '',
    String accountType = '',
    DateTime? expiresAt,
    bool audited = false,
  }) async {
    if (handle.trim().isEmpty) {
      throw ArgumentError('An account needs a handle');
    }
    return (await db).insert('channels', {
      'platform': platform.id,
      'handle': handle.trim(),
      'display_name': displayName.trim(),
      'account_type': accountType.trim(),
      'connected_at': DateTime.now().toIso8601String(),
      'expires_at': expiresAt?.toIso8601String(),
      'token_state': TokenHealth.of(expiresAt).id,
      'audited': audited ? 1 : 0,
      'active': 1,
    });
  }

  Future<List<Map<String, Object?>>> channels({Platform? platform}) async =>
      (await db).query(
        'channels',
        where: platform == null ? 'active = 1' : 'active = 1 AND platform = ?',
        whereArgs: platform == null ? null : [platform.id],
        orderBy: 'platform, handle',
      );

  /// Recomputes every account's token state against the clock.
  ///
  /// Called when the dashboard loads rather than on a timer: the answer only
  /// changes with the passage of time, and nobody needs to be told at 3am.
  Future<void> refreshTokenStates({DateTime? now}) async {
    final d = await db;
    for (final row in await d.query('channels')) {
      final raw = row['expires_at'] as String?;
      final state = TokenHealth.of(
        raw == null ? null : DateTime.tryParse(raw),
        now: now,
      );
      await d.update(
        'channels',
        {'token_state': state.id},
        where: 'id = ?',
        whereArgs: [row['id']],
      );
    }
  }

  /// Sets an account's state from what the worker reports.
  ///
  /// The worker is the authority: it is the side that holds the credential and
  /// therefore the only side that can know whether it still works.
  Future<void> setChannelState(
    int channelId,
    String state, {
    DateTime? expiresAt,
  }) async => (await db).update(
    'channels',
    {
      'token_state': state,
      if (expiresAt != null) 'expires_at': expiresAt.toIso8601String(),
    },
    where: 'id = ?',
    whereArgs: [channelId],
  );

  Future<void> disconnectChannel(int channelId) async => (await db).update(
    'channels',
    {'token_state': TokenState.dead.id, 'expires_at': null},
    where: 'id = ?',
    whereArgs: [channelId],
  );

  // ----------------------------------------------------------------- posts

  Future<int> createPost({
    required String title,
    required String body,
    String createdBy = '',
  }) async => (await db).insert('posts', {
    'title': title.trim(),
    'body': body,
    'status': PostStatus.draft.id,
    'created_at': DateTime.now().toIso8601String(),
    'created_by': createdBy,
  });

  Future<void> updatePost(
    int postId, {
    String? title,
    String? body,
  }) async {
    final values = <String, Object?>{
      if (title != null) 'title': title.trim(),
      if (body != null) 'body': body,
    };
    if (values.isEmpty) return;
    await (await db).update(
      'posts',
      values,
      where: 'id = ?',
      whereArgs: [postId],
    );
  }

  Future<List<Map<String, Object?>>> posts({String? status}) async =>
      (await db).query(
        'posts',
        where: status == null ? null : 'status = ?',
        whereArgs: status == null ? null : [status],
        orderBy: 'created_at DESC',
      );

  Future<void> deletePost(int postId) async =>
      (await db).delete('posts', where: 'id = ?', whereArgs: [postId]);

  // --------------------------------------------------------------- targets

  /// Aims a post at one account. Idempotent on (post, account): aiming twice
  /// updates rather than duplicating, because a second row for the same
  /// account is a second post to it.
  Future<int> addTarget({
    required int postId,
    required int channelId,
    String caption = '',
    DateTime? scheduledFor,
  }) async {
    final id = await (await db).insert('targets', {
      'post_id': postId,
      'channel_id': channelId,
      'caption': caption,
      'scheduled_for': scheduledFor?.toIso8601String(),
      'status': TargetStatus.draft.id,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    await _rollup(postId);
    return id;
  }

  Future<List<Map<String, Object?>>> targetsOf(int postId) async =>
      (await db).rawQuery(
        '''SELECT t.*, a.platform, a.handle, a.token_state, a.audited
           FROM targets t JOIN channels a ON a.id = t.channel_id
           WHERE t.post_id = ? ORDER BY a.platform''',
        [postId],
      );

  Future<void> setTargetCaption(int targetId, String caption) async =>
      (await db).update(
        'targets',
        {'caption': caption},
        where: 'id = ?',
        whereArgs: [targetId],
      );

  /// Moves a target to `scheduled` and stamps its idempotency key.
  ///
  /// The key is derived from the target and the time, so rescheduling
  /// deliberately produces a new one while a retry of the same attempt does
  /// not. That is exactly the distinction that stops a double post.
  Future<void> scheduleTarget(int targetId, DateTime when) async {
    final d = await db;
    await d.update(
      'targets',
      {
        'scheduled_for': when.toIso8601String(),
        'status': TargetStatus.scheduled.id,
        'idempotency_key': Idempotency.keyFor(
          targetId: targetId,
          scheduledFor: when,
        ),
        'attempts': 0,
        'next_attempt_at': null,
        'last_error': '',
      },
      where: 'id = ?',
      whereArgs: [targetId],
    );
    await _rollupForTarget(targetId);
  }

  /// Records a successful publish.
  ///
  /// **Refuses to overwrite an external id that is already there.** If the row
  /// already carries one, this attempt is the second half of a retry whose
  /// first half actually worked, and the honest answer is to keep the original
  /// id rather than record the duplicate as though it were the real post.
  Future<bool> markSent(int targetId, String externalPostId) async {
    final d = await db;
    final rows = await d.query(
      'targets',
      where: 'id = ?',
      whereArgs: [targetId],
      limit: 1,
    );
    if (rows.isEmpty) return false;
    if ((rows.first['external_post_id'] as String).isNotEmpty) return false;

    await d.update(
      'targets',
      {
        'status': TargetStatus.sent.id,
        'external_post_id': externalPostId,
        'sent_at': DateTime.now().toIso8601String(),
        'last_error': '',
        'next_attempt_at': null,
      },
      where: 'id = ?',
      whereArgs: [targetId],
    );
    await _rollupForTarget(targetId);
    return true;
  }

  /// Records a failure and works out whether to try again.
  ///
  /// Returns when the next attempt is due, or null when the target has been
  /// abandoned — which is a state the operator is shown, never a silent stop.
  Future<DateTime?> markFailed(int targetId, String error) async {
    final d = await db;
    final rows = await d.query(
      'targets',
      where: 'id = ?',
      whereArgs: [targetId],
      limit: 1,
    );
    if (rows.isEmpty) return null;

    final attempts = (rows.first['attempts'] as int) + 1;
    final next = Backoff.nextAttemptAt(attempts, DateTime.now());

    await d.update(
      'targets',
      {
        'attempts': attempts,
        'status': next == null
            ? TargetStatus.abandoned.id
            : TargetStatus.failed.id,
        'next_attempt_at': next?.toIso8601String(),
        'last_error': error,
      },
      where: 'id = ?',
      whereArgs: [targetId],
    );
    await _rollupForTarget(targetId);
    return next;
  }

  Future<void> cancelTarget(int targetId) async {
    await (await db).update(
      'targets',
      {'status': TargetStatus.cancelled.id, 'next_attempt_at': null},
      where: 'id = ?',
      whereArgs: [targetId],
    );
    await _rollupForTarget(targetId);
  }

  /// How many posts are already committed to an account inside the platform's
  /// cap window, counted **backwards from [when]** rather than from midnight.
  ///
  /// Instagram counts its hundred over a moving 24 hours. A cap that reset at
  /// midnight would be right for most of the day and wrong exactly when
  /// somebody is scheduling an evening campaign.
  Future<int> postsInWindow({
    required int channelId,
    required DateTime when,
    required Duration window,
  }) async {
    final from = when.subtract(window).toIso8601String();
    final to = when.toIso8601String();
    final rows = await (await db).rawQuery(
      '''SELECT COUNT(*) AS n FROM targets
         WHERE channel_id = ?
           AND status IN ('scheduled', 'queued', 'sent')
           AND scheduled_for IS NOT NULL
           AND scheduled_for > ? AND scheduled_for <= ?''',
      [channelId, from, to],
    );
    return ((rows.first['n'] ?? 0) as int);
  }

  /// Everything due to go out, soonest first. The Queue screen.
  Future<List<Map<String, Object?>>> queue({DateTime? until}) async =>
      (await db).rawQuery(
        '''SELECT t.*, a.platform, a.handle, p.title
           FROM targets t
           JOIN channels a ON a.id = t.channel_id
           JOIN posts p ON p.id = t.post_id
           WHERE t.status IN ('scheduled', 'queued', 'failed')
             ${until == null ? '' : 'AND t.scheduled_for <= ?'}
           ORDER BY t.scheduled_for''',
        [if (until != null) until.toIso8601String()],
      );

  /// Recomputes a post's status from its targets. Never set directly.
  Future<void> _rollup(int postId) async {
    final d = await db;
    final rows = await d.query(
      'targets',
      columns: ['status'],
      where: 'post_id = ?',
      whereArgs: [postId],
    );
    final status = PostRollup.of([
      for (final r in rows) TargetStatus.byId(r['status'] as String),
    ]);
    await d.update(
      'posts',
      {'status': status.id},
      where: 'id = ?',
      whereArgs: [postId],
    );
  }

  Future<void> _rollupForTarget(int targetId) async {
    final rows = await (await db).query(
      'targets',
      columns: ['post_id'],
      where: 'id = ?',
      whereArgs: [targetId],
      limit: 1,
    );
    if (rows.isNotEmpty) await _rollup(rows.first['post_id'] as int);
  }

  // ----------------------------------------------------------------- media

  Future<int> addMedia({
    required String path,
    required String filename,
    int bytes = 0,
    int width = 0,
    int height = 0,
    bool isVideo = false,
    String sha256 = '',
  }) async => (await db).insert('media', {
    'path': path,
    'filename': filename,
    'bytes': bytes,
    'width': width,
    'height': height,
    'is_video': isVideo ? 1 : 0,
    'sha256': sha256,
    'added_at': DateTime.now().toIso8601String(),
  });

  /// Records where a piece of media now lives publicly.
  ///
  /// Stored as `<worker id>|<public url>` — see `WorkerSync` for why the pair
  /// travels together.
  Future<void> setMediaRemoteUrl(int mediaId, String remoteUrl) async =>
      (await db).update(
        'media',
        {'remote_url': remoteUrl},
        where: 'id = ?',
        whereArgs: [mediaId],
      );

  Future<List<Map<String, Object?>>> mediaLibrary() async =>
      (await db).query('media', orderBy: 'added_at DESC');

  Future<void> attachMedia({
    required int postId,
    required int mediaId,
    int sortOrder = 0,
  }) async => (await db).insert('post_media', {
    'post_id': postId,
    'media_id': mediaId,
    'sort_order': sortOrder,
  }, conflictAlgorithm: ConflictAlgorithm.replace);

  Future<void> detachMedia({
    required int postId,
    required int mediaId,
  }) async => (await db).delete(
    'post_media',
    where: 'post_id = ? AND media_id = ?',
    whereArgs: [postId, mediaId],
  );

  /// The media a target will actually go out with: its own override if it has
  /// one, otherwise the post's.
  Future<List<Map<String, Object?>>> mediaForTarget(
    int targetId,
    int postId,
  ) async {
    final d = await db;
    final own = await d.rawQuery(
      '''SELECT m.* FROM target_media tm JOIN media m ON m.id = tm.media_id
         WHERE tm.target_id = ? ORDER BY tm.sort_order''',
      [targetId],
    );
    if (own.isNotEmpty) return own;
    return d.rawQuery(
      '''SELECT m.* FROM post_media pm JOIN media m ON m.id = pm.media_id
         WHERE pm.post_id = ? ORDER BY pm.sort_order''',
      [postId],
    );
  }

  // ---------------------------------------------------------- worker sync

  /// Marks a target as handed to the worker.
  ///
  /// A distinct state from `scheduled`, and the distinction is the honest one:
  /// once a job is at the worker, cancelling is a request the worker may
  /// already have acted on, and the queue screen says so rather than offering
  /// a Cancel button that might be a lie.
  Future<void> markQueuedAtWorker(int targetId, String workerJobId) async {
    await (await db).update(
      'targets',
      {'status': TargetStatus.queued.id, 'worker_job_id': workerJobId},
      where: 'id = ?',
      whereArgs: [targetId],
    );
    await _rollupForTarget(targetId);
  }

  /// Everything scheduled that the worker has not been told about yet.
  Future<List<Map<String, Object?>>> targetsToHandOff({DateTime? until}) async =>
      (await db).rawQuery(
        '''SELECT t.*, c.platform, c.handle, c.worker_ref, p.title
             FROM targets t
             JOIN channels c ON c.id = t.channel_id
             JOIN posts p ON p.id = t.post_id
            WHERE t.status = 'scheduled'
              AND t.worker_job_id = ''
              AND c.worker_ref != ''
              AND t.scheduled_for IS NOT NULL
              ${until == null ? '' : 'AND t.scheduled_for <= ?'}
            ORDER BY t.scheduled_for''',
        [if (until != null) until.toIso8601String()],
      );

  Future<int> outcomeCursor() async {
    final rows = await (await db).query('worker_sync', limit: 1);
    return rows.isEmpty ? 0 : (rows.first['outcome_cursor'] as int?) ?? 0;
  }

  Future<void> setOutcomeCursor(int cursor) async => (await db).update(
    'worker_sync',
    {'outcome_cursor': cursor, 'last_polled_at': DateTime.now().toIso8601String()},
    where: 'id = 1',
  );

  /// Applies one outcome from the worker.
  ///
  /// Returns false when nothing changed, which is the normal case rather than
  /// an error: the outcome feed is append-only and replaying it must be
  /// harmless, because a desktop that was closed for a week will read a
  /// week of outcomes at once and some of them will already have been applied.
  ///
  /// `sent` in particular defers to [markSent], which refuses to overwrite an
  /// external id that is already there — so an outcome for a target that has
  /// already been recorded is ignored rather than double-applied.
  Future<bool> applyOutcome({
    required int targetId,
    required String state,
    required String externalPostId,
    required String message,
  }) async {
    final rows = await (await db).query(
      'targets',
      where: 'id = ?',
      whereArgs: [targetId],
      limit: 1,
    );
    if (rows.isEmpty) return false;

    switch (state) {
      case 'sent':
        return markSent(targetId, externalPostId);
      case 'failed':
        await markFailed(targetId, message);
        return true;
      case 'abandoned':
        await (await db).update(
          'targets',
          {
            'status': TargetStatus.abandoned.id,
            'last_error': message,
            'next_attempt_at': null,
          },
          where: 'id = ?',
          whereArgs: [targetId],
        );
        await _rollupForTarget(targetId);
        return true;
      case 'unknown':
      case 'waiting':
        // Not a status of its own on the desktop. The target stays where it is
        // and the reason is shown, because "we are checking whether this
        // posted" is information the operator wants and not a new state the
        // rest of the app should have to understand.
        await (await db).update(
          'targets',
          {'last_error': message},
          where: 'id = ?',
          whereArgs: [targetId],
        );
        return true;
      default:
        return false;
    }
  }

  /// Records which worker channel an account corresponds to.
  Future<void> linkChannelToWorker(int channelId, String workerRef) async =>
      (await db).update(
        'channels',
        {'worker_ref': workerRef},
        where: 'id = ?',
        whereArgs: [channelId],
      );

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}
