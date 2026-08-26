import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:social_manager/db/social_manager_database.dart';
import 'package:social_manager/models/platform.dart';
import 'package:social_manager/models/post_status.dart';
import 'package:social_manager/models/validation.dart';
import 'package:social_manager/services/worker_client.dart';
import 'package:social_manager/services/worker_config.dart';
import 'package:social_manager/services/worker_sync.dart';
import 'package:http/http.dart' as http;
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

    test('the worker columns did not smuggle a credential in', () async {
      // Phase two added `worker_job_id`, `worker_ref` and a sync cursor. None
      // of them is a secret, and this is the check that keeps it that way as
      // the schema grows — the worker's URL and install token live in
      // worker.json precisely so this file stays safe to hand somebody.
      final d = await db.db;
      final columns = <String>[];
      for (final t in ['channels', 'targets', 'worker_sync']) {
        for (final c in await d.rawQuery('PRAGMA table_info($t)')) {
          columns.add((c['name'] as String).toLowerCase());
        }
      }
      expect(columns, contains('worker_ref'));
      expect(columns, contains('worker_job_id'));
      for (final forbidden in [
        'access_token',
        'refresh_token',
        'client_secret',
        'install_token',
        'app_secret',
      ]) {
        expect(columns, isNot(contains(forbidden)));
      }
    });
  });

  // ------------------------------------------------------------------------
  group('the schema moves forward without losing anything', () {
    test('a phase one database upgrades and keeps its posts', () async {
      await db.close();
      final path = '${tmp.path}/v1.db';

      // The real v1 schema, as shipped. Written out rather than generated so
      // that a later change to `_create` cannot quietly rewrite what "version
      // one" means and make this test agree with whatever it became.
      final old = await databaseFactory.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (d, _) async {
            await PosCoreSchema.create(d, productSalt: SocialDatabase.productSalt);
            await d.execute('''
              CREATE TABLE channels(
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                platform TEXT NOT NULL, handle TEXT NOT NULL,
                display_name TEXT NOT NULL DEFAULT '',
                account_type TEXT NOT NULL DEFAULT '',
                external_id TEXT NOT NULL DEFAULT '',
                connected_at TEXT, expires_at TEXT,
                token_state TEXT NOT NULL DEFAULT 'dead',
                audited INTEGER NOT NULL DEFAULT 0,
                last_error TEXT NOT NULL DEFAULT '',
                active INTEGER NOT NULL DEFAULT 1,
                UNIQUE(platform, handle))''');
            await d.execute('''
              CREATE TABLE posts(
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                title TEXT NOT NULL DEFAULT '', body TEXT NOT NULL DEFAULT '',
                status TEXT NOT NULL DEFAULT 'draft', created_at TEXT NOT NULL,
                created_by TEXT NOT NULL DEFAULT '', source_product TEXT,
                source_table TEXT, source_row_id INTEGER)''');
            await d.execute('''
              CREATE TABLE targets(
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                post_id INTEGER NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
                channel_id INTEGER NOT NULL REFERENCES channels(id) ON DELETE CASCADE,
                caption TEXT NOT NULL DEFAULT '', scheduled_for TEXT,
                status TEXT NOT NULL DEFAULT 'draft',
                external_post_id TEXT NOT NULL DEFAULT '',
                idempotency_key TEXT NOT NULL DEFAULT '',
                attempts INTEGER NOT NULL DEFAULT 0, next_attempt_at TEXT,
                last_error TEXT NOT NULL DEFAULT '', sent_at TEXT,
                UNIQUE(post_id, channel_id))''');
            await d.execute('''
              CREATE TABLE media(
                id INTEGER PRIMARY KEY AUTOINCREMENT, path TEXT NOT NULL,
                filename TEXT NOT NULL, sha256 TEXT NOT NULL DEFAULT '',
                is_video INTEGER NOT NULL DEFAULT 0,
                bytes INTEGER NOT NULL DEFAULT 0,
                width INTEGER NOT NULL DEFAULT 0,
                height INTEGER NOT NULL DEFAULT 0,
                remote_url TEXT, added_at TEXT NOT NULL)''');
            await d.execute('''
              CREATE TABLE post_media(
                post_id INTEGER NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
                media_id INTEGER NOT NULL REFERENCES media(id) ON DELETE CASCADE,
                sort_order INTEGER NOT NULL DEFAULT 0,
                PRIMARY KEY(post_id, media_id))''');
            await d.execute('''
              CREATE TABLE target_media(
                target_id INTEGER NOT NULL REFERENCES targets(id) ON DELETE CASCADE,
                media_id INTEGER NOT NULL REFERENCES media(id) ON DELETE CASCADE,
                sort_order INTEGER NOT NULL DEFAULT 0,
                PRIMARY KEY(target_id, media_id))''');
            await d.execute('''
              CREATE TABLE metrics(
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                target_id INTEGER NOT NULL REFERENCES targets(id) ON DELETE CASCADE,
                metric TEXT NOT NULL, value REAL NOT NULL,
                captured_at TEXT NOT NULL,
                UNIQUE(target_id, metric, captured_at))''');
            await d.execute('''
              CREATE TABLE policy(
                platform TEXT PRIMARY KEY, caption_limit INTEGER NOT NULL,
                daily_cap INTEGER NOT NULL,
                cap_window_hours INTEGER NOT NULL DEFAULT 24,
                image_formats TEXT NOT NULL, max_image_bytes INTEGER NOT NULL,
                min_aspect REAL NOT NULL, max_aspect REAL NOT NULL,
                needs_media INTEGER NOT NULL DEFAULT 0,
                note TEXT NOT NULL DEFAULT '')''');
          },
        ),
      );
      await old.insert('channels', {
        'platform': 'instagram',
        'handle': 'nakawacoffee',
        'token_state': 'connected',
      });
      await old.insert('posts', {
        'title': 'Fresh beans',
        'body': 'in this morning',
        'created_at': DateTime.now().toIso8601String(),
      });
      await old.insert('targets', {
        'post_id': 1,
        'channel_id': 1,
        'caption': 'Fresh beans in this morning.',
      });
      await old.close();

      SocialDatabase.debugDatabasePath = path;
      final upgraded = await db.db;

      expect(await upgraded.getVersion(), SocialDatabase.schemaVersion);
      final posts = await upgraded.query('posts');
      expect(posts.single['title'], 'Fresh beans');
      final targets = await upgraded.query('targets');
      expect(targets.single['caption'], 'Fresh beans in this morning.');
      // The new columns exist and are empty rather than null, so nothing has
      // to null-check them for the rest of the product's life.
      expect(targets.single['worker_job_id'], '');
      expect((await upgraded.query('channels')).single['worker_ref'], '');
      expect(await db.outcomeCursor(), 0);
    });
  });

  // ------------------------------------------------------------------------
  group('the worker client keeps its promises', () {
    WorkerClient clientThat(Future<http.Response> Function(http.Request) reply) =>
        WorkerClient(
          config: const WorkerConfig(
            baseUrl: 'https://worker.invalid',
            installToken: 'tok',
          ),
          httpClient: MockClient(reply),
        );

    test('an unconfigured client does nothing rather than throwing', () async {
      final client = WorkerClient(
        config: const WorkerConfig(),
        httpClient: MockClient((_) async => http.Response('{}', 200)),
      );
      expect(client.enabled, isFalse);
      expect(await client.health(), isNull);
      expect(await client.channels(), isEmpty);
      expect(await client.outcomes(since: 0), isEmpty);
    });

    test('every failure degrades to null, never an exception', () async {
      // A desktop that cannot reach its worker must still open, still show the
      // queue, and still be usable by hand.
      final failures = <Future<http.Response> Function(http.Request)>[
        (_) async => http.Response('unauthorised', 401),
        (_) async => http.Response('not json', 200),
        (_) async => http.Response('[]', 200), // valid JSON, wrong shape
        (_) async => throw const SocketException('no route to host'),
      ];
      for (final failure in failures) {
        expect(await clientThat(failure).health(), isNull);
      }
    });

    test('the install token goes on every call', () async {
      String? seen;
      final client = clientThat((request) async {
        seen = request.headers['authorization'];
        return http.Response('{"ok":true}', 200);
      });
      await client.health();
      expect(seen, 'Bearer tok');
    });

    test('a worker that says nothing useful reports nothing', () async {
      final client = clientThat(
        (_) async => http.Response('{"outcomes":[{"bad":1}]}', 200),
      );
      // A malformed entry is dropped rather than becoming a half-built
      // outcome that later gets applied to target 0.
      expect(await client.outcomes(since: 0), isEmpty);
    });
  });

  // ------------------------------------------------------------------------
  group('outcomes from the worker', () {
    Future<int> aTarget() async {
      final channel = await db.addChannel(
        platform: Platform.instagram,
        handle: 'nakawacoffee',
      );
      final post = await db.createPost(title: 'Beans', body: 'x');
      return db.addTarget(postId: post, channelId: channel, caption: 'Beans');
    }

    test('a sent outcome records the id and rolls the post up', () async {
      final target = await aTarget();
      final applied = await db.applyOutcome(
        targetId: target,
        state: 'sent',
        externalPostId: 'ig-1006',
        message: '',
      );

      expect(applied, isTrue);
      final row = (await db.targetsOf(1)).single;
      expect(row['status'], TargetStatus.sent.id);
      expect(row['external_post_id'], 'ig-1006');
      expect((await db.posts()).single['status'], PostStatus.sent.id);
    });

    test('replaying an outcome does not overwrite what is already recorded', () async {
      // The outcome feed is append-only and a desktop closed for a week reads
      // a week of it at once. Applying the same one twice has to be harmless.
      final target = await aTarget();
      await db.applyOutcome(
        targetId: target,
        state: 'sent',
        externalPostId: 'ig-1006',
        message: '',
      );
      final again = await db.applyOutcome(
        targetId: target,
        state: 'sent',
        externalPostId: 'ig-9999',
        message: '',
      );

      expect(again, isFalse);
      expect((await db.targetsOf(1)).single['external_post_id'], 'ig-1006');
    });

    test('an unknown outcome shows the reason without inventing a status', () async {
      final target = await aTarget();
      await db.scheduleTarget(target, DateTime.now());
      await db.applyOutcome(
        targetId: target,
        state: 'unknown',
        externalPostId: '',
        message: 'The platform did not answer. Checking the account.',
      );

      final row = (await db.targetsOf(1)).single;
      // Still scheduled — 'unknown' is a thing the worker is doing, not a
      // state the rest of the app has to understand.
      expect(row['status'], TargetStatus.scheduled.id);
      expect(row['last_error'], contains('did not answer'));
    });

    test('an outcome for a target that no longer exists is ignored', () async {
      expect(
        await db.applyOutcome(
          targetId: 9999,
          state: 'sent',
          externalPostId: 'x',
          message: '',
        ),
        isFalse,
      );
    });

    test('handing off marks the target queued, not scheduled', () async {
      final target = await aTarget();
      await db.scheduleTarget(target, DateTime.now());
      await db.markQueuedAtWorker(target, 'job-abc');

      final row = (await db.targetsOf(1)).single;
      expect(row['status'], TargetStatus.queued.id);
      expect(row['worker_job_id'], 'job-abc');
    });

    test('only linked accounts are offered to the worker', () async {
      // An account the worker has never heard of cannot be published to, and
      // queuing for it would leave a target saying it is at the worker when
      // no worker has it.
      final channel = await db.addChannel(
        platform: Platform.instagram,
        handle: 'nakawacoffee',
      );
      final post = await db.createPost(title: 'Beans', body: 'x');
      final target = await db.addTarget(postId: post, channelId: channel);
      await db.scheduleTarget(target, DateTime.now());

      expect(await db.targetsToHandOff(), isEmpty);

      await db.linkChannelToWorker(channel, 'wchan-1');
      expect((await db.targetsToHandOff()).single['id'], target);
    });

    test('the cursor only ever moves forward', () async {
      expect(await db.outcomeCursor(), 0);
      await db.setOutcomeCursor(42);
      expect(await db.outcomeCursor(), 42);
    });
  });

  // ------------------------------------------------------------------------
  group('worker settings stay out of the database', () {
    test('a saved worker config round trips through its own file', () async {
      WorkerConfig.debugPath = '${tmp.path}/worker.json';
      addTearDown(() => WorkerConfig.debugPath = null);

      expect((await WorkerConfig.load()).isConfigured, isFalse);
      await const WorkerConfig(
        baseUrl: 'https://w.example',
        installToken: 'secret',
      ).save();

      final loaded = await WorkerConfig.load();
      expect(loaded.baseUrl, 'https://w.example');
      expect(loaded.installToken, 'secret');
      expect(loaded.isConfigured, isTrue);
    });

    test('a corrupt file means not configured, never a crash at startup', () async {
      WorkerConfig.debugPath = '${tmp.path}/broken.json';
      addTearDown(() => WorkerConfig.debugPath = null);
      File(WorkerConfig.debugPath!).writeAsStringSync('{not json');

      expect((await WorkerConfig.load()).isConfigured, isFalse);
    });

    test('a media URL and its worker id travel together', () {
      expect(WorkerSync.publicUrlFrom('abc|https://media.x/abc/a.jpg'),
          'https://media.x/abc/a.jpg');
      expect(WorkerSync.publicUrlFrom(''), isNull);
      expect(WorkerSync.publicUrlFrom('no-separator'), isNull);
    });
  });
}

/// A tiny stand-in for `http.Client`, so none of the above touches a network.
class MockClient extends http.BaseClient {
  MockClient(this.reply);
  final Future<http.Response> Function(http.Request) reply;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final response = await reply(request as http.Request);
    return http.StreamedResponse(
      Stream.value(response.bodyBytes),
      response.statusCode,
      headers: response.headers,
      request: request,
    );
  }
}
