// Points Movie Box at a demo library and scans it.
// Run with: flutter test tool/seed_demo.dart
// A developer seed script, not shipped code: printing is how it reports.
// ignore_for_file: avoid_print

import 'package:movie_box/config/movie_box_config.dart';
import 'package:movie_box/db/movie_box_database.dart';
import 'package:movie_box/models/models.dart';
import 'package:movie_box/services/catalogue_import.dart';

Future<void> main() async {
  MovieBoxDatabase.initialiseFactory();
  final config = MovieBoxConfig.instance;
  await config.load();
  config.profile
    ..operatorName = 'Kampala Film Club'
    ..catalogueSource = CatalogueSource.folderScan
    ..cataloguePath = '/tmp/demo_library'
    ..setupComplete = true;
  await config.save();

  final result = await CatalogueImport.run();
  print('Movie Box seeded: ${result.summary}');

  // Leave a couple part-watched so Continue Watching is not empty.
  final db = MovieBoxDatabase.instance;
  final titles = await db.titles();
  for (final (i, t) in titles.take(3).indexed) {
    await db.saveProgress(_progressFor(t.id!, [21, 9, 63][i]));
  }
  print('Titles: ${titles.length}, posters found: '
      '${titles.where((t) => t.posterPath != null).length}');
  await db.close();
}

/// Small helper so the seed reads as intent rather than arithmetic.
WatchProgress _progressFor(int titleId, int percent) => WatchProgress(
  titleId: titleId,
  positionSeconds: percent * 60,
  durationSeconds: 100 * 60,
);
