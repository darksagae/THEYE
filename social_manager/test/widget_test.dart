import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:social_manager/db/social_manager_database.dart';
import 'package:social_manager/models/platform.dart';
import 'package:social_manager/models/post_status.dart';
import 'package:social_manager/models/validation.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/theye_pos.dart';

/// The rules a client would be judged on.
///
/// Everything here came out of `build/RESEARCH/social-platforms.md` rather
/// than from convenience: the fan-out, the double-post guard, the real
/// per-platform limits, the rolling window Instagram actually counts over,
/// and the token warning that has to arrive before the weekend rather than
/// after it. If one of these breaks, a client's post goes out twice, goes out
/// wrong, or does not go out at all.
void main() {
  late Directory tmp;
  final db = SocialDatabase.instance;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    databaseFactory = databaseFactoryFfi;
    tmp = Directory.systemTemp.createTempSync('social_');
    SocialDatabase.debugDatabasePath = '${tmp.path}/test.db';
    Ledger.configure(database: () => db.db, vatRate: () => 0);
  });

  tearDown(() async {
    await db.close();
    SocialDatabase.debugDatabasePath = null;
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  // ------------------------------------------------------------------------
  group('fan-out and roll-up', () {
    test('some sent and some not is partly_sent, never sent', () {
      // The status that justifies the whole schema. A post row with one
      // status column cannot say this, and a product that cannot say it tells
      // an operator a post "sent" when only Instagram took it.
      expect(
        PostRollup.of([
          TargetStatus.sent,
          TargetStatus.sent,
          TargetStatus.failed,
          TargetStatus.scheduled,
        ]),
        PostStatus.partlySent,
      );
    });

    test('everything sent is sent', () {
      expect(
        PostRollup.of([TargetStatus.sent, TargetStatus.sent]),
        PostStatus.sent,
      );
    });

    test('everything failed is failed, not partly sent', () {
      expect(
        PostRollup.of([TargetStatus.failed, TargetStatus.abandoned]),
        PostStatus.failed,
      );
    });

    test('a cancelled target is neither a success nor a failure', () async {
      // Two targets, one cancelled and one sent: the post went out
      // everywhere it was still meant to, so it is sent — not partly sent.
      expect(
        PostRollup.of([TargetStatus.sent, TargetStatus.cancelled]),
        PostStatus.sent,
      );
      // And a post whose only live target was called off did not fail.
      expect(
        PostRollup.of([TargetStatus.cancelled]),
        PostStatus.cancelled,
      );
    });

    test('no targets is still a draft', () {
      expect(PostRollup.of([]), PostStatus.draft);
    });

    test('the database rolls a post up from its targets', () async {
      final post = await db.createPost(title: 'Launch', body: 'We are open');
      final fb = await db.addChannel(
        platform: Platform.facebook,
        handle: 'the-shop',
      );
      final ig = await db.addChannel(
        platform: Platform.instagram,
        handle: 'theshop',
      );
      final a = await db.addTarget(postId: post, channelId: fb);
      final b = await db.addTarget(postId: post, channelId: ig);

      await db.scheduleTarget(a, DateTime.now().add(const Duration(hours: 1)));
      await db.scheduleTarget(b, DateTime.now().add(const Duration(hours: 1)));
      await db.markSent(a, 'fb_123');

      final rows = await db.posts();
      expect(rows.single['status'], PostStatus.partlySent.id);

      await db.markSent(b, 'ig_456');
      expect((await db.posts()).single['status'], PostStatus.sent.id);
    });
  });

  // ------------------------------------------------------------------------
  group('never post twice', () {
    test('the same target and time produce the same key', () {
      final when = DateTime.utc(2026, 9, 1, 6);
      expect(
        Idempotency.keyFor(targetId: 7, scheduledFor: when),
        Idempotency.keyFor(targetId: 7, scheduledFor: when),
      );
    });

    test('a different time produces a different key', () {
      // A genuine reschedule is a new attempt and must be allowed through;
      // a retry of the same attempt must not.
      expect(
        Idempotency.keyFor(targetId: 7, scheduledFor: DateTime.utc(2026, 9, 1)),
        isNot(
          Idempotency.keyFor(
            targetId: 7,
            scheduledFor: DateTime.utc(2026, 9, 2),
          ),
        ),
      );
    });

    test('the key does not change with the local timezone', () {
      final utc = DateTime.utc(2026, 9, 1, 6);
      expect(
        Idempotency.keyFor(targetId: 7, scheduledFor: utc),
        Idempotency.keyFor(targetId: 7, scheduledFor: utc.toLocal()),
      );
    });

    test('a second publish of the same target is refused', () async {
      final post = await db.createPost(title: 'Once', body: 'Only once');
      final account = await db.addChannel(
        platform: Platform.facebook,
        handle: 'the-shop',
      );
      final target = await db.addTarget(postId: post, channelId: account);
      await db.scheduleTarget(target, DateTime.now());

      expect(await db.markSent(target, 'fb_first'), isTrue);
      // The worker retried after a timeout it never saw the response to. The
      // platform had already accepted the first one.
      expect(await db.markSent(target, 'fb_second'), isFalse);

      final rows = await db.targetsOf(post);
      expect(rows.single['external_post_id'], 'fb_first');
    });
  });

  // ------------------------------------------------------------------------
  group('what each platform will refuse', () {
    List<PostProblem> checkOn(
      Platform platform, {
      String caption = 'Hello',
      List<MediaFacts> media = const [],
    }) => PostValidator.check(
      policy: PlatformPolicy.forPlatform(platform),
      caption: caption,
      media: media,
    );

    const jpeg = (
      filename: 'shopfront.jpg',
      bytes: 900 * 1024,
      width: 1080,
      height: 1080,
      isVideo: false,
    );

    test('Instagram takes JPEG only — a PNG is refused', () {
      final png = (
        filename: 'poster.png',
        bytes: 500 * 1024,
        width: 1080,
        height: 1080,
        isVideo: false,
      );
      final problems = checkOn(Platform.instagram, media: [png]);
      expect(problems.any((p) => p.field == 'media'), isTrue);
      expect(PostValidator.blocks(problems), isTrue);

      // The same file is fine on Facebook. That difference is the reason the
      // limits are per platform rather than per app.
      expect(
        checkOn(Platform.facebook, media: [png])
            .any((p) => p.field == 'media'),
        isFalse,
      );
    });

    test('a 9:16 phone photo is refused by Instagram', () {
      // The single most common file a small business has, and the one
      // Instagram will not take: 0.5625 is outside 4:5 to 1.91:1.
      final portrait = (
        filename: 'phone.jpg',
        bytes: 900 * 1024,
        width: 1080,
        height: 1920,
        isVideo: false,
      );
      expect(
        checkOn(Platform.instagram, media: [portrait])
            .any((p) => p.field == 'media'),
        isTrue,
      );
    });

    test('an 8MB ceiling is a ceiling', () {
      final big = (
        filename: 'huge.jpg',
        bytes: 9 * 1024 * 1024,
        width: 1080,
        height: 1080,
        isVideo: false,
      );
      expect(
        checkOn(Platform.instagram, media: [big])
            .any((p) => p.message.contains('MB')),
        isTrue,
      );
    });

    test('an unmeasured image is not judged on its shape', () {
      // Zero dimensions mean nobody has measured it, which is not the same as
      // a picture zero pixels wide. Not knowing is not a failure.
      final unmeasured = (
        filename: 'ok.jpg',
        bytes: 100 * 1024,
        width: 0,
        height: 0,
        isVideo: false,
      );
      expect(
        checkOn(Platform.instagram, media: [unmeasured])
            .any((p) => p.message.contains(':1')),
        isFalse,
      );
    });

    test('captions are counted in characters, not bytes', () {
      // An emoji is one character to a person and four bytes to a computer,
      // and the platform counts the way the person does.
      final caption = '🎉' * 2200;
      expect(caption.runes.length, 2200);
      expect(
        checkOn(Platform.instagram, caption: caption, media: [jpeg])
            .any((p) => p.field == 'caption'),
        isFalse,
      );
      expect(
        checkOn(Platform.instagram, caption: '🎉' * 2201, media: [jpeg])
            .any((p) => p.field == 'caption'),
        isTrue,
      );
    });

    test('the video platforms refuse a post with no media', () {
      for (final p in [Platform.instagram, Platform.youtube, Platform.tiktok]) {
        expect(
          checkOn(p).any((problem) => problem.field == 'media'),
          isTrue,
          reason: '${p.label} should require media',
        );
      }
      // Facebook will publish text on its own.
      expect(
        checkOn(Platform.facebook).any((problem) => problem.field == 'media'),
        isFalse,
      );
    });

    test('a time that has passed is refused', () {
      final problems = PostValidator.check(
        policy: PlatformPolicy.forPlatform(Platform.facebook),
        caption: 'Hello',
        media: const [],
        scheduledFor: DateTime(2026, 1, 1),
        now: DateTime(2026, 8, 26),
      );
      expect(problems.any((p) => p.field == 'schedule'), isTrue);
    });

    test('an unaudited TikTok client warns but does not block', () {
      // It will publish. It will publish privately. That is the operator's
      // call to make, and refusing to let them try would be us overruling it.
      final problems = PostValidator.check(
        policy: PlatformPolicy.forPlatform(Platform.tiktok),
        caption: 'Hello',
        media: const [
          (
            filename: 'clip.mp4',
            bytes: 4 * 1024 * 1024,
            width: 1080,
            height: 1920,
            isVideo: true,
          ),
        ],
        platformAudited: false,
      );
      final audit = problems.where((p) => p.field == 'account');
      expect(audit, hasLength(1));
      expect(audit.single.fatal, isFalse);
      expect(PostValidator.blocks(problems), isFalse);
    });

    test('a disconnected account blocks', () {
      final problems = PostValidator.check(
        policy: PlatformPolicy.forPlatform(Platform.facebook),
        caption: 'Hello',
        media: const [],
        accountConnected: false,
      );
      expect(PostValidator.blocks(problems), isTrue);
    });
  });

  // ------------------------------------------------------------------------
  group('daily caps', () {
    test('the cap counts backwards from the moment, not from midnight',
        () async {
      // Instagram counts its hundred over a *moving* 24 hours. A cap that
      // reset at midnight would be right for most of the day and wrong
      // exactly when somebody is scheduling an evening campaign.
      final channel = await db.addChannel(
        platform: Platform.instagram,
        handle: 'theshop',
      );
      final base = DateTime(2026, 9, 1, 20);

      // Three inside the last 24 hours, one comfortably outside it. Each
      // needs its own post: targets are unique per (post, channel) on
      // purpose, so reusing one post would quietly replace the same row.
      for (final hoursAgo in [2, 10, 23, 30]) {
        final post = await db.createPost(title: 'p$hoursAgo', body: 'x');
        final target = await db.addTarget(postId: post, channelId: channel);
        await db.scheduleTarget(target, base.subtract(Duration(hours: hoursAgo)));
      }

      expect(
        await db.postsInWindow(
          channelId: channel,
          when: base,
          window: const Duration(hours: 24),
        ),
        3,
        reason: 'the one 30 hours back is outside the window',
      );

      // And the window really does move: eight hours later, the one from 23
      // hours ago has fallen out of it too.
      expect(
        await db.postsInWindow(
          channelId: channel,
          when: base.add(const Duration(hours: 8)),
          window: const Duration(hours: 24),
        ),
        2,
      );
    });

    test('being at the cap blocks a further post', () {
      final policy = PlatformPolicy.forPlatform(Platform.instagram);
      final problems = PostValidator.check(
        policy: policy,
        caption: 'Hello',
        media: const [
          (
            filename: 'a.jpg',
            bytes: 1024,
            width: 1080,
            height: 1080,
            isVideo: false,
          ),
        ],
        postsInWindow: policy.dailyCap,
      );
      expect(problems.any((p) => p.field == 'schedule'), isTrue);
      expect(PostValidator.blocks(problems), isTrue);
    });

    test('the caps are the researched ones', () {
      // 100/24h for Instagram, not the 25 every out-of-date write-up repeats;
      // 100/day for YouTube since the December 2025 quota change, not six.
      expect(PlatformPolicy.instagram.dailyCap, 100);
      expect(PlatformPolicy.youtube.dailyCap, 100);
      expect(PlatformPolicy.tiktok.dailyCap, 15);
      expect(PlatformPolicy.instagram.imageFormats, ['jpg', 'jpeg']);
    });

    test('limits come from the table, not the constants', () async {
      // Every one of these has moved in the last eighteen months. An operator
      // must be able to follow a platform without waiting for a release.
      await db.setPolicy(Platform.instagram, dailyCap: 40);
      final policy = await db.policyFor(Platform.instagram);
      expect(policy.dailyCap, 40);
      expect(policy.imageFormats, ['jpg', 'jpeg']);
    });

    test('a cap of zero is refused as a typo', () async {
      await expectLater(
        db.setPolicy(Platform.instagram, dailyCap: 0),
        throwsArgumentError,
      );
    });
  });

  // ------------------------------------------------------------------------
  group('retries', () {
    test('backoff grows and then stops growing', () {
      expect(Backoff.delayAfter(1), const Duration(minutes: 1));
      expect(Backoff.delayAfter(2), const Duration(minutes: 5));
      expect(Backoff.delayAfter(3), const Duration(minutes: 25));
      expect(Backoff.delayAfter(4), const Duration(minutes: 60));
    });

    test('a target is abandoned rather than retried forever', () async {
      final post = await db.createPost(title: 'Doomed', body: 'x');
      final account = await db.addChannel(
        platform: Platform.facebook,
        handle: 'the-shop',
      );
      final target = await db.addTarget(postId: post, channelId: account);
      await db.scheduleTarget(target, DateTime.now());

      DateTime? next;
      for (var i = 0; i < Backoff.maxAttempts; i++) {
        next = await db.markFailed(target, 'the page token has expired');
      }
      expect(next, isNull);

      final rows = await db.targetsOf(post);
      expect(rows.single['status'], TargetStatus.abandoned.id);
      // The reason is kept. A post that stopped for no stated reason is a
      // post nobody can act on.
      expect(rows.single['last_error'], contains('expired'));
      expect((await db.posts()).single['status'], PostStatus.failed.id);
    });
  });

  // ------------------------------------------------------------------------
  group('token health', () {
    test('expiring within a day warns before the weekend', () {
      final now = DateTime(2026, 8, 26, 9);
      expect(
        TokenHealth.of(now.add(const Duration(hours: 20)), now: now),
        TokenState.expiring,
      );
      expect(
        TokenHealth.of(now.add(const Duration(days: 5)), now: now),
        TokenState.connected,
      );
      expect(
        TokenHealth.of(now.subtract(const Duration(hours: 1)), now: now),
        TokenState.dead,
      );
    });

    test('no expiry of its own is connected, not dead', () {
      // A Facebook Page token reports expires_at: 0 — it has no expiry of its
      // own and dies only with the user token behind it. Treating "unknown"
      // as "dead" would light the dashboard up permanently.
      expect(TokenHealth.of(null), TokenState.connected);
    });

    test('the database recomputes state against the clock', () async {
      final account = await db.addChannel(
        platform: Platform.tiktok,
        handle: 'theshop',
        expiresAt: DateTime.now().add(const Duration(hours: 6)),
      );
      await db.refreshTokenStates();
      final rows = await db.channels();
      expect(rows.single['id'], account);
      expect(rows.single['token_state'], TokenState.expiring.id);
    });
  });

  // ------------------------------------------------------------------------
  group('core schema comes through', () {
    test('the first manager can sign in', () async {
      final d = await db.db;
      final rows = await d.query(
        'staff',
        where: 'username = ? AND password_hash = ?',
        whereArgs: [
          'manager',
          PosCoreSchema.hashPassword(SocialDatabase.productSalt, 'manager'),
        ],
      );
      expect(rows, hasLength(1));
    });

    test('the salt is this product, not another', () {
      expect(
        PosCoreSchema.hashPassword(SocialDatabase.productSalt, 'manager'),
        isNot(PosCoreSchema.hashPassword('school_manager', 'manager')),
      );
    });

    test('no table here can hold a token', () async {
      // Phase one stores account *state* and nothing that could publish.
      // A credential in this file would be a credential in a plain SQLite
      // database on somebody's desktop.
      final d = await db.db;
      final columns = <String>[];
      for (final t in ['channels', 'posts', 'targets', 'media']) {
        for (final c in await d.rawQuery('PRAGMA table_info($t)')) {
          columns.add((c['name'] as String).toLowerCase());
        }
      }
      expect(columns, isNot(contains('access_token')));
      expect(columns, isNot(contains('refresh_token')));
      expect(columns, isNot(contains('client_secret')));
    });
  });
}
