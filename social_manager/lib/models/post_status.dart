import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Where one platform target has got to.
///
/// Per **target**, not per post — see [PostRollup] for why that distinction is
/// the whole data model.
enum TargetStatus {
  draft('draft'),
  scheduled('scheduled'),

  /// Handed to the worker and out of the desktop's hands. Distinct from
  /// `scheduled` on purpose: once it is queued, cancelling is a request the
  /// worker may already have acted on.
  queued('queued'),
  sent('sent'),
  failed('failed'),

  /// Given up on. Not the same as failed — failed may still retry.
  abandoned('abandoned'),

  /// The operator pulled it before it went.
  cancelled('cancelled');

  const TargetStatus(this.id);
  final String id;

  static TargetStatus byId(String id) =>
      TargetStatus.values.firstWhere((s) => s.id == id, orElse: () => draft);

  bool get isTerminal =>
      this == sent || this == abandoned || this == cancelled;
}

/// Where a whole post has got to, across all its targets.
enum PostStatus {
  draft('draft'),
  scheduled('scheduled'),

  /// **The status that justifies the schema.** Some targets are out and some
  /// are not. A post row with one status column cannot say this, and a
  /// product that cannot say this tells an operator a post "sent" when
  /// Instagram published and TikTok did not.
  partlySent('partly_sent'),
  sent('sent'),
  failed('failed'),
  cancelled('cancelled');

  const PostStatus(this.id);
  final String id;
}

/// Rolls a post's targets up into one status.
///
/// The rules, in the order they are checked:
///
///  1. No targets at all — it is still a draft.
///  2. Anything sent *and* anything not sent — `partly_sent`. This is checked
///     before the happy path deliberately: the pleasant answer must never win
///     over the true one.
///  3. Everything sent — `sent`.
///  4. Everything cancelled — `cancelled`.
///  5. Nothing sent and something failed or abandoned — `failed`.
///  6. Otherwise it is still on its way.
class PostRollup {
  const PostRollup._();

  static PostStatus of(List<TargetStatus> targets) {
    if (targets.isEmpty) return PostStatus.draft;

    final sent = targets.where((t) => t == TargetStatus.sent).length;
    final cancelled =
        targets.where((t) => t == TargetStatus.cancelled).length;
    final broken = targets
        .where((t) => t == TargetStatus.failed || t == TargetStatus.abandoned)
        .length;

    // Cancelled targets are not failures and are not successes; a post whose
    // only live target was cancelled did not fail, it was called off.
    final live = targets.length - cancelled;
    if (live == 0) return PostStatus.cancelled;

    if (sent > 0 && sent < live) return PostStatus.partlySent;
    if (sent == live) return PostStatus.sent;
    if (broken == live) return PostStatus.failed;
    if (targets.every((t) => t == TargetStatus.draft)) return PostStatus.draft;
    return PostStatus.scheduled;
  }
}

/// Stops a post going out twice.
///
/// The failure this exists for is specific: the worker publishes, the network
/// drops before the response arrives, the worker retries, and the platform —
/// which succeeded the first time — accepts the second one too. The client
/// sees the same thing posted twice, notices immediately, and does not forget.
///
/// The key is derived, never random, so that a retry of the *same* attempt
/// produces the *same* key while a genuine reschedule produces a new one.
class Idempotency {
  const Idempotency._();

  static String keyFor({
    required int targetId,
    required DateTime scheduledFor,
  }) {
    // Whole seconds, UTC. A key that varied with the local timezone would
    // change the moment a laptop crossed one, and microseconds would make
    // every recomputation a different key — which would defeat the point.
    final stamp = scheduledFor.toUtc().millisecondsSinceEpoch ~/ 1000;
    return sha256.convert(utf8.encode('$targetId:$stamp')).toString();
  }
}

/// When to try again after a failure, and when to stop.
///
/// Exponential with a ceiling, because the two things that go wrong are a
/// blip (retry soon) and an outage (do not hammer it). Capped attempts,
/// because a post retried forever is a post nobody is told about.
class Backoff {
  const Backoff._();

  /// Give up after this many attempts and say so.
  static const maxAttempts = 5;

  /// 1 → 1 min, 2 → 5, 3 → 25, 4 → 125 (capped to 60).
  static Duration delayAfter(int attempt) {
    if (attempt < 1) return Duration.zero;
    var minutes = 1;
    for (var i = 1; i < attempt; i++) {
      minutes *= 5;
      if (minutes >= 60) return const Duration(minutes: 60);
    }
    return Duration(minutes: minutes);
  }

  static DateTime? nextAttemptAt(int attempt, DateTime from) =>
      attempt >= maxAttempts ? null : from.add(delayAfter(attempt));

  static bool exhausted(int attempt) => attempt >= maxAttempts;
}

/// How healthy a connection is, as one word for the dashboard.
enum TokenState {
  connected('connected'),

  /// Expires within [TokenHealth.warnWithin]. The point is to say so *before*
  /// the weekend, not after it.
  expiring('expiring'),
  dead('dead');

  const TokenState(this.id);
  final String id;
}

class TokenHealth {
  const TokenHealth._();

  /// A day's notice. TikTok access tokens last 24 hours and YouTube's last
  /// about one, so the thing being warned about here is the *refresh* token
  /// or the Meta user token behind it — the credential whose death needs a
  /// human to sign in again.
  static const warnWithin = Duration(hours: 24);

  static TokenState of(DateTime? expiresAt, {DateTime? now}) {
    if (expiresAt == null) return TokenState.connected; // no expiry of its own
    final reference = now ?? DateTime.now();
    if (!expiresAt.isAfter(reference)) return TokenState.dead;
    return expiresAt.difference(reference) <= warnWithin
        ? TokenState.expiring
        : TokenState.connected;
  }
}
