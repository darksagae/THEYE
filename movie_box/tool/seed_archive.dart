// Bulk-adds real, playable public-domain media from the Internet Archive,
// across several shelves rather than dumping everything into Movies.
// Run with: flutter test tool/seed_archive.dart
//
// A developer seed script, not shipped code: printing is how it reports.
// Uses exactly the path Discover's "Add to library" button does
// (ArchiveOrgSource.browse + addAll), just for many titles in one go rather
// than one click at a time.
// ignore_for_file: avoid_print

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:movie_box/db/movie_box_database.dart';
import 'package:movie_box/services/archive_org_source.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // flutter_test's mocked HttpOverrides mangles a real request to a host it
  // has no fixture for -- archive.org comes back 400 with an empty body
  // under it. This script means to hit the real Archive, so it drops back
  // to dart:io's own HttpClient, the same one the shipped app uses.
  HttpOverrides.global = null;
  MovieBoxDatabase.initialiseFactory();

  test('bulk-add public-domain media from the Internet Archive', () async {
    final archive = ArchiveOrgSource();

    // Real Archive collections, each an honest fit for the shelf it's aimed
    // at -- with one deliberately left out. `collection:(classic_tv)` was
    // tried here and dropped: sorted by popularity it surfaces Spider-Man:
    // The Animated Series (1994), Ken Burns' The Civil War (1990), the 1995
    // BBC Pride and Prejudice, Shogun, The Twilight Zone, and more --
    // unauthorized reuploads sitting under a collection tag, not genuine
    // public-domain clearances, unlike `feature_films` and
    // `animationandcartoons` which check out against the well-documented
    // pre-1964/non-renewal lists. TV Series is left with whatever legitimate
    // titles TMDB's own genre/series detection finds among titles already
    // in the library. There is no equivalent bulk source for Anime either
    // -- almost none has lapsed into the public domain -- so that shelf
    // stays on the same footing.
    //
    // Even inside the two collections used here, spot-check before trusting
    // a fresh run wholesale: a 1994 Marvel/Sony series and a 1934 Disney
    // Silly Symphony both turned up once inside `animationandcartoons`
    // despite neither being remotely public domain.
    final batches = [
      (
        label: 'feature films',
        scope: 'collection:(feature_films)',
        shelves: ['Movies'],
        rows: 60,
      ),
      (
        // A short cartoon is honestly both -- filed on both shelves rather
        // than picking one and hiding it from the other.
        label: 'classic cartoons',
        scope: 'collection:(animationandcartoons)',
        shelves: ['Kids', 'Short'],
        rows: 30,
      ),
    ];

    for (final batch in batches) {
      final items = await archive.browse(scope: batch.scope, rows: batch.rows);
      print('${batch.label}: found ${items.length} candidates.');

      final safe = items.where(_isSafeForDemo).toList();
      print('${batch.label}: ${items.length - safe.length} dropped by the '
          'content filter.');

      final outcome = await archive.addAll(
        safe,
        shelves: batch.shelves,
        onProgress: (done, total) {
          if (done % 10 == 0 || done == total) {
            print('  ${batch.label}: resolved $done/$total');
          }
        },
      );
      print('${batch.label}: ${outcome.summary}');
    }

    archive.close();
    await MovieBoxDatabase.instance.close();
  }, timeout: const Timeout(Duration(minutes: 20)));
}

/// Popular-first browsing of the Archive's public-domain collections
/// surfaces a lot of 1960s exploitation cinema and disturbing historical
/// footage (Nazi-era newsreels turn up near the top of `short_films`, for
/// instance) alongside genuine classics -- copyright lapses on forgotten or
/// wartime material far more often than on respectable studio output. This
/// is a blunt keyword screen for *this demo/screenshot batch specifically*,
/// not a change to what the shipped Discover screen lets an operator add --
/// a real venue gets to decide that for itself.
const _demoDenylist = [
  'sex', 'nudist', 'nude', 'nudity', 'molest', 'nazi', 'concentration camp',
  'wehrmacht', 'wochenschau', 'rape', 'incest', 'snuff', 'porn', 'erotic',
  'striptease', 'brothel', 'prostitut', 'teaserama', 'burlesque', 'pin-up',
  'pinup', 'girlie',
];

/// Exact titles caught by hand rather than by keyword: a euphemism the
/// denylist above doesn't happen to contain ("Teaserama" is 1955 burlesque
/// footage with no flagged word in its name), or a generic bucket label that
/// isn't really a single title at all ("Public Domain Movies" is a
/// compilation upload, not a film called that).
const _demoNameDenylist = [
  'the naked witch',
  'public domain movies',
  'recurring dinosaur infestation films',
];

/// A tell for an unauthorized modern reupload rather than a genuine
/// public-domain scan: nobody re-encodes a 1930s cartoon at "1080p" or runs
/// it through an "AI Upscale" -- that vocabulary belongs to a recent
/// commercial release somebody ripped, the way "Spider-Man: The Animated
/// Series (Complete 1994 Series) [1080p AI Upscale]" turned up here once.
const _reuploadTells = ['1080p', 'ai upscale', 'ai-upscale', 'remastered'];

bool _isSafeForDemo(ArchiveItem item) {
  final text = '${item.name} ${item.synopsis}'.toLowerCase();
  return !_demoDenylist.any(text.contains) &&
      !_reuploadTells.any(text.contains) &&
      !_demoNameDenylist.contains(item.name.trim().toLowerCase());
}
