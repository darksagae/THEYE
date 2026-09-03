import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:theye_ui/theye_ui.dart';

import '../config/movie_box_config.dart';
import '../db/movie_box_database.dart';
import '../models/models.dart';
import '../widgets/content_rail.dart';
import '../widgets/hero_banner.dart';
import '../widgets/poster_card.dart';
import '../widgets/top_nav_rail.dart';
import 'detail_screen.dart';
import 'discover_screen.dart';
import 'player_screen.dart';
import 'search_screen.dart';
import 'settings_screen.dart';

/// The app's frame: the top nav rail, and whichever section is showing.
///
/// The POS products' equivalent is `home_screen.dart` with its `_tabs` record
/// list and 280px sidebar. Same idea — one place that owns navigation, adding a
/// section is one entry — but laid out for a room rather than a counter.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  final _db = MovieBoxDatabase.instance;

  List<Category> _categories = const [];
  int _section = 0; // 0 = Home; 1..n = categories
  bool _loading = true;

  /// Bumped whenever something a section reads might have changed underneath
  /// it — playback progress, my-list, or titles added from Discover. It is fed
  /// into the body's `key`, which is what actually forces the reload: the
  /// bodies load in `initState`, so rebuilding them with the same key leaves
  /// them showing what they read on the way in. Before this, exiting a player
  /// at 30% left Continue Watching claiming the old position until the app was
  /// restarted.
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final categories = await _db.categories();
    if (!mounted) return;
    setState(() {
      _categories = categories;
      _loading = false;
    });
  }

  List<String> get _sections => ['Home', for (final c in _categories) c.name];

  Future<void> _open(Widget screen) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => screen));
    if (mounted) setState(() => _revision++);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: GlassLiquidTheme.currentBackground,
      body: Container(
        decoration: BoxDecoration(gradient: GlassLiquidTheme.glassGradient),
        child: SafeArea(
          child: Column(
            children: [
              TopNavRail(
                sections: _sections,
                selectedIndex: _section,
                onSelected: (i) => setState(() => _section = i),
                onSearch: () => _open(const SearchScreen()),
                onDiscover: () => _open(const DiscoverScreen()),
                onSettings: () => _open(const SettingsScreen()),
              ),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _section == 0
                    ? HomeBody(key: ValueKey('home-$_revision'), onOpen: _open)
                    : CategoryBody(
                        key: ValueKey(
                          'cat-${_categories[_section - 1].id}-$_revision',
                        ),
                        category: _categories[_section - 1],
                        onOpen: _open,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Home: featured title, Continue Watching, then a rail per category.
class HomeBody extends StatefulWidget {
  const HomeBody({super.key, required this.onOpen});

  final Future<void> Function(Widget) onOpen;

  @override
  State<HomeBody> createState() => _HomeBodyState();
}

class _HomeBodyState extends State<HomeBody> {
  final _db = MovieBoxDatabase.instance;

  MediaTitle? _featured;
  List<ResumeEntry> _resume = const [];
  Map<Category, List<MediaTitle>> _rails = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final profile = MovieBoxConfig.instance.profile;
    final all = await _db.titles(limit: 1);
    final resume = await _db.continueWatching(
      finishedAtPercent: profile.resumeThresholdPercent,
    );
    final categories = await _db.categories();
    final rails = <Category, List<MediaTitle>>{};
    for (final c in categories) {
      final titles = await _db.titlesInCategory(c.id!);
      if (titles.isNotEmpty) rails[c] = titles;
    }
    if (!mounted) return;
    setState(() {
      _featured = all.isEmpty ? null : all.first;
      _resume = resume;
      _rails = rails;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    final featured = _featured;
    if (featured == null) return const _EmptyCatalogue();

    return ListView(
      padding: const EdgeInsets.only(bottom: GlassLiquidTheme.spacingXXLarge),
      children: [
        HeroBanner(
          title: featured,
          autofocus: true,
          onPlay: () => widget.onOpen(PlayerScreen(title: featured)),
          onDetails: () => widget.onOpen(DetailScreen(title: featured)),
        ),
        const SizedBox(height: GlassLiquidTheme.spacingLarge),
        if (_resume.isNotEmpty)
          ContentRail(
            heading: 'Continue Watching',
            children: [
              for (final entry in _resume)
                PosterCard(
                  title: entry.title,
                  progressPercent: entry.progress.percent,
                  subtitle: '${entry.progress.percent}% watched',
                  onPressed: () => widget.onOpen(
                    PlayerScreen(
                      title: entry.title,
                      resumeFrom: entry.progress.positionSeconds,
                    ),
                  ),
                ),
            ],
          ),
        for (final entry in _rails.entries)
          ContentRail(
            heading: entry.key.name,
            children: [
              for (final t in entry.value)
                PosterCard(
                  title: t,
                  onPressed: () => widget.onOpen(DetailScreen(title: t)),
                ),
            ],
          ),
      ],
    );
  }
}

/// One section: everything in a category, as a grid.
class CategoryBody extends StatefulWidget {
  const CategoryBody({super.key, required this.category, required this.onOpen});

  final Category category;
  final Future<void> Function(Widget) onOpen;

  @override
  State<CategoryBody> createState() => _CategoryBodyState();
}

class _CategoryBodyState extends State<CategoryBody> {
  List<MediaTitle> _titles = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final titles = await MovieBoxDatabase.instance.titlesInCategory(
      widget.category.id!,
    );
    if (!mounted) return;
    setState(() {
      _titles = titles;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_titles.isEmpty) return const _EmptyCatalogue();

    return GridView.builder(
      padding: const EdgeInsets.all(GlassLiquidTheme.spacingXLarge),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 190,
        childAspectRatio: 0.56,
        mainAxisSpacing: GlassLiquidTheme.spacingMedium,
      ),
      itemCount: _titles.length,
      itemBuilder: (context, i) => PosterCard(
        title: _titles[i],
        autofocus: i == 0,
        onPressed: () => widget.onOpen(DetailScreen(title: _titles[i])),
      ),
    );
  }
}

/// What a fresh install looks like. The operator has finished setup but the
/// catalogue is still empty — say so, and say what to do about it, rather than
/// showing a blank screen that reads as a bug.
class _EmptyCatalogue extends StatelessWidget {
  const _EmptyCatalogue();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(GlassLiquidTheme.spacingXXLarge),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.video_library_outlined,
              size: 56,
              color: GlassLiquidTheme.textTertiary,
            ),
            const SizedBox(height: GlassLiquidTheme.spacingMedium),
            Text(
              'Nothing here yet',
              style: GoogleFonts.poppins(
                fontSize: 20,
                fontWeight: FontWeight.w600,
                color: GlassLiquidTheme.textSecondary,
              ),
            ),
            const SizedBox(height: GlassLiquidTheme.spacingSmall),
            Text(
              'Point Movie Box at your library in Settings, then scan it.',
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(
                fontSize: 14,
                color: GlassLiquidTheme.textTertiary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
