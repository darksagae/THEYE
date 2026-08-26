// Fills a fresh install with a plausible week of social posting.
//
// A developer utility, not shipped in the app. It goes through the product's
// own public API rather than raw SQL, so a seed that succeeds is also a check
// that the paths the UI uses work.
//
// Run it with `flutter test tool/seed_demo.dart`.
//
// What it builds is deliberately awkward in three places, because those are
// the states the screens exist to show and a tidy demo hides all of them:
// a post that went out on one platform and failed on another, a TikTok
// connection that is not audited, and a YouTube token about to expire.
//
// A developer seed script, not shipped code: printing is how it reports.
// ignore_for_file: avoid_print

import 'dart:math';

import 'package:social_manager/db/social_manager_database.dart';
import 'package:social_manager/models/platform.dart';
import 'package:theye_pos/theye_pos.dart';

Future<void> main() async {
  TheyeStorage.configure('SocialManager');
  SocialDatabase.initialiseFactory();
  final db = SocialDatabase.instance;
  Ledger.configure(
    database: () => db.db,
    vatRate: () => PosConfig.instance.profile.vatRate,
  );

  final config = PosConfig.instance;
  await config.load();
  config.profile
    ..companyName = 'Nakawa Coffee House'
    ..phonePrimary = '0772004455'
    ..address = '7 Jinja Road, Kampala'
    ..email = 'hello@nakawacoffee.ug'
    ..currency = 'UGX'
    ..vatRate = 0
    ..setupComplete = true;
  await config.save();

  final rng = Random(4);
  final now = DateTime.now();

  // ------------------------------------------------------------- channels
  //
  // Facebook has no expiry of its own — a Page token reports expires_at: 0 —
  // so it seeds as null rather than as a date. YouTube is deliberately hours
  // from expiry so the dashboard warning is visible rather than theoretical.
  final channels = <String, int>{
    'facebook': await db.addChannel(
      platform: Platform.facebook,
      handle: 'NakawaCoffeeHouse',
      displayName: 'Nakawa Coffee House',
      accountType: 'Page',
    ),
    'instagram': await db.addChannel(
      platform: Platform.instagram,
      handle: 'nakawacoffee',
      displayName: 'Nakawa Coffee',
      accountType: 'Professional',
      expiresAt: now.add(const Duration(days: 52)),
    ),
    'youtube': await db.addChannel(
      platform: Platform.youtube,
      handle: 'NakawaCoffeeHouse',
      displayName: 'Nakawa Coffee House',
      accountType: 'Channel',
      expiresAt: now.add(const Duration(hours: 9)),
    ),
    'tiktok': await db.addChannel(
      platform: Platform.tiktok,
      handle: 'nakawacoffee',
      displayName: 'Nakawa Coffee',
      accountType: 'Creator',
      // Not audited. Posts would go out private and only five accounts a day
      // could post at all — the screens have to say so rather than fail later.
      audited: false,
    ),
  };

  // ---------------------------------------------------------------- media
  //
  // No files are created: this seeds the rows, with the dimensions that make
  // the fitness column interesting. The 9:16 phone photo is the one Instagram
  // refuses, and it is the commonest file a small business owns.
  final media = <String, int>{
    'square': await db.addMedia(
      path: '/seed/latte-square.jpg',
      filename: 'latte-square.jpg',
      bytes: 1200 * 1024,
      width: 1080,
      height: 1080,
    ),
    'phone': await db.addMedia(
      path: '/seed/counter-phone.jpg',
      filename: 'counter-phone.jpg',
      bytes: 2400 * 1024,
      width: 1080,
      height: 1920,
    ),
    'poster': await db.addMedia(
      path: '/seed/offer-poster.png',
      filename: 'offer-poster.png',
      bytes: 780 * 1024,
      width: 1200,
      height: 1200,
    ),
    'clip': await db.addMedia(
      path: '/seed/roastery.mp4',
      filename: 'roastery.mp4',
      bytes: 18 * 1024 * 1024,
      width: 1080,
      height: 1920,
      isVideo: true,
    ),
  };

  // ---------------------------------------------------------------- posts
  const captions = [
    'New single-origin from Mount Elgon, on the bar from Monday.',
    'Open at 7 tomorrow. The pastries come out at half past.',
    'Behind the counter: how we roast on a Tuesday morning.',
    'Two-for-one on cold brew until Friday.',
    'Our barista Rita took second place at the nationals. Come and say well done.',
  ];

  var posted = 0;
  var scheduled = 0;

  for (final (i, caption) in captions.indexed) {
    final post = await db.createPost(
      title: caption.split(' ').take(4).join(' '),
      body: caption,
      createdBy: 'manager',
    );
    await db.attachMedia(
      postId: post,
      mediaId: media.values.elementAt(i % media.length),
    );

    // The first two are in the past and have been dealt with; the rest are
    // ahead, spread across the coming week at plausible hours.
    final when = i < 2
        ? now.subtract(Duration(days: 2 - i, hours: rng.nextInt(6)))
        : now.add(Duration(days: i - 1, hours: 7 + rng.nextInt(9)));

    for (final key in ['facebook', 'instagram', 'youtube', 'tiktok']) {
      // Not every post goes everywhere. A roastery clip is not a Facebook
      // status, and a seed where all four always fire looks like a mock.
      if (rng.nextInt(4) == 0) continue;

      final target = await db.addTarget(
        postId: post,
        channelId: channels[key]!,
        caption: caption,
      );
      await db.scheduleTarget(target, when);

      if (i == 0) {
        // The awkward one, and the reason `partly_sent` exists: Facebook took
        // it and Instagram did not.
        //
        // Each refusal names the platform's own rule. A seeded failure that
        // quotes Instagram's reason on a TikTok row teaches an operator to
        // stop reading the reason column, which is the only column on this
        // screen worth reading.
        if (key == 'facebook' || key == 'youtube') {
          await db.markSent(target, '${key}_${1000 + posted++}');
        } else {
          await db.markFailed(
            target,
            key == 'instagram'
                ? 'The media is a PNG. Instagram accepts JPEG only.'
                : 'TikTok publishes video. This post carries a still image.',
          );
        }
      } else if (i == 1) {
        await db.markSent(target, '${key}_${1000 + posted++}');
      } else {
        scheduled++;
      }
    }
  }

  print(
    'Seeded ${config.profile.companyName}: ${channels.length} channels '
    '(TikTok deliberately unaudited, YouTube expiring in 9 hours), '
    '${media.length} media, ${captions.length} posts — $posted published, '
    '$scheduled queued, and one post that went out on some platforms and '
    'failed on another so partly_sent is visible.',
  );
  await db.close();
}
