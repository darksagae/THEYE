// Bulk-adds real, playable public-domain films from the Internet Archive.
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

  test('bulk-add public-domain films from the Internet Archive', () async {
    final archive = ArchiveOrgSource();
    // Popular first (the Archive's own `feature_films` collection, sorted by
    // downloads) rather than one query -- a mixed batch reads as a library,
    // not a search result.
    final items = await archive.browse(rows: 60);
    print('Found ${items.length} candidates from the Archive.');

    final safe = items.where(_isSafeForDemo).toList();
    print('${items.length - safe.length} dropped by the content filter.');

    final outcome = await archive.addAll(
      safe,
      onProgress: (done, total) {
        if (done % 10 == 0 || done == total) print('  resolved $done/$total');
      },
    );
    print('Archive import: ${outcome.summary}');

    archive.close();
    await MovieBoxDatabase.instance.close();
  }, timeout: const Timeout(Duration(minutes: 10)));
}

/// The Archive's public-domain `feature_films` collection, sorted by raw
/// popularity, surfaces a lot of 1960s exploitation cinema and some
/// genuinely disturbing historical footage alongside the Chaplin and Sita
/// Sings the Blues -- copyright lapses on forgotten grindhouse pictures far
/// more often than on respectable studio films. This is a blunt keyword
/// screen for *this demo/screenshot batch specifically*, not a change to
/// what the shipped Discover screen lets an operator add -- a real venue
/// (a midnight-movie house, say) gets to decide that for itself.
const _demoDenylist = [
  'sex', 'nudist', 'nude', 'nudity', 'molest', 'nazi', 'concentration camp',
  'rape', 'incest', 'snuff', 'porn', 'erotic', 'striptease', 'brothel',
  'prostitut',
];

bool _isSafeForDemo(ArchiveItem item) {
  final text = '${item.name} ${item.synopsis}'.toLowerCase();
  return !_demoDenylist.any(text.contains);
}
