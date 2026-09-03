import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:theye_ui/theye_ui.dart';

import '../config/movie_box_config.dart';
import '../models/models.dart';
import '../services/archive_org_source.dart';
import '../services/tmdb_client.dart';
import '../widgets/content_rail.dart';
import '../widgets/poster_card.dart';
import '../widgets/back_shortcut.dart';

/// Finding things to put in the catalogue.
///
/// Two rails that look alike and mean very different things, which is why the
/// screen says so in plain words rather than trusting the operator to infer it:
///
///  * **Trending this week** is TMDB. Metadata only — it is what is popular,
///    not something this app can play. Listing a title it cannot open would be
///    the one genuinely dishonest thing a catalogue shell can do, so these
///    cards are labelled and cannot be added.
///  * **Free to watch** is the Internet Archive's public-domain feature films.
///    These are real streams, legitimately redistributable, and adding one puts
///    a playable entry in the library immediately.
///
/// Neither is a route to current commercial films. Those are licensed per
/// title and per territory; no API sells access to them, and a product that
/// pretends otherwise cannot be sold to a named business.
class DiscoverScreen extends StatefulWidget {
  const DiscoverScreen({super.key});

  @override
  State<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends State<DiscoverScreen> {
  final _archive = ArchiveOrgSource();
  late final _tmdb = TmdbClient(
    apiKey: MovieBoxConfig.instance.profile.tmdbApiKey,
  );
  final _searchController = TextEditingController();

  /// The operator's own Archive query, blank unless they set one in Settings.
  String get _ownScope => MovieBoxConfig.instance.profile.archiveQuery.trim();
  bool get _ownConfigured => _ownScope.isNotEmpty;

  List<TmdbMatch> _trending = const [];
  List<ArchiveItem> _free = const [];
  List<ArchiveItem> _own = const [];
  final Set<String> _addedIdentifiers = {};

  bool _loadingFree = true;
  bool _loadingOwn = true;
  String? _busyIdentifier;
  String? _status;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _archive.close();
    _tmdb.close();
    super.dispose();
  }

  Future<void> _load() async {
    // Fired together: the Archive browse is the slow one, and there is no
    // reason for TMDB to queue behind it.
    final results = await Future.wait([
      _tmdb.trending(),
      _archive.browse(query: _searchController.text),
      if (_ownConfigured)
        _archive.browse(query: _searchController.text, scope: _ownScope),
    ]);
    if (!mounted) return;
    setState(() {
      _trending = results[0] as List<TmdbMatch>;
      _free = results[1] as List<ArchiveItem>;
      if (_ownConfigured) _own = results[2] as List<ArchiveItem>;
      _loadingFree = false;
      _loadingOwn = false;
    });
  }

  Future<void> _search() async {
    setState(() {
      _loadingFree = true;
      _loadingOwn = true;
    });
    final found = await _archive.browse(query: _searchController.text);
    final mine = _ownConfigured
        ? await _archive.browse(query: _searchController.text, scope: _ownScope)
        : const <ArchiveItem>[];
    if (!mounted) return;
    setState(() {
      _free = found;
      _own = mine;
      _loadingFree = false;
      _loadingOwn = false;
    });
  }

  /// One rail of Archive results.
  ///
  /// Both rails behave identically -- same cards, same add button, same
  /// "In your library" state -- because they differ only in where the items
  /// came from. Sharing the widget is what keeps them from drifting apart.
  Widget _archiveRail({
    required bool loading,
    required List<ArchiveItem> items,
    required String heading,
    required String emptyMessage,
  }) {
    if (loading) {
      return const Padding(
        padding: EdgeInsets.all(GlassLiquidTheme.spacingXLarge),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (items.isEmpty) return _empty(emptyMessage);
    return ContentRail(
      heading: heading,
      height: 320,
      children: [
        for (final item in items)
          PosterCard(
            title: _asTitle(item),
            subtitle: _addedIdentifiers.contains(item.identifier)
                ? 'In your library'
                : _busyIdentifier == item.identifier
                ? 'Adding\u2026'
                : 'Add to library',
            onPressed:
                _busyIdentifier != null ||
                    _addedIdentifiers.contains(item.identifier)
                ? null
                : () => _add(item),
          ),
      ],
    );
  }

  Future<void> _add(ArchiveItem item) async {
    setState(() {
      _busyIdentifier = item.identifier;
      _status = null;
    });
    final outcome = await _archive.addAll([item]);
    if (!mounted) return;
    setState(() {
      _busyIdentifier = null;
      if (outcome.added > 0) {
        _addedIdentifiers.add(item.identifier);
        _status = 'Added "${item.name}" to your library.';
      } else {
        // Almost always an item with no video derivative — a poster scan or an
        // audio-only upload that still sits in the films collection.
        _status = '"${item.name}" has no playable video file.';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final hasKey = _tmdb.enabled;

    return BackShortcut(
      child: Scaffold(
        backgroundColor: GlassLiquidTheme.currentBackground,
        body: Container(
          decoration: BoxDecoration(gradient: GlassLiquidTheme.glassGradient),
          child: SafeArea(
            child: Column(
              children: [
                const GlassHeader(
                  icon: Icons.explore_rounded,
                  title: 'Discover',
                  pill: 'Add to catalogue',
                  leading: BackChip(),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.symmetric(
                      vertical: GlassLiquidTheme.spacingLarge,
                    ),
                    children: [
                      _searchBar(),
                      const SizedBox(height: GlassLiquidTheme.spacingLarge),
                      if (_ownConfigured) ...[
                        _note(
                          'Your uploads — Internet Archive',
                          'Films you have uploaded yourself. Public-domain or '
                              'openly licensed only: the Archive is a public '
                              'library, so anything here is world-readable.',
                        ),
                        _archiveRail(
                          loading: _loadingOwn,
                          items: _own,
                          heading: 'Your uploads',
                          emptyMessage:
                              'Nothing matched your query yet. Uploads can '
                              'take a few minutes to appear in search.',
                        ),
                        const SizedBox(height: GlassLiquidTheme.spacingXLarge),
                      ],
                      _note(
                        'Free to watch — Internet Archive',
                        'Public-domain and openly licensed films. These stream '
                            'directly and are yours to show.',
                      ),
                      _archiveRail(
                        loading: _loadingFree,
                        items: _free,
                        heading: 'Free to watch',
                        emptyMessage:
                            'Nothing came back. Check the connection, or try '
                            'a different search.',
                      ),
                      if (_status != null)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: GlassLiquidTheme.spacingXLarge,
                          ),
                          child: Text(
                            _status!,
                            style: GoogleFonts.poppins(
                              fontSize: 13,
                              color: GlassLiquidTheme.textTertiary,
                            ),
                          ),
                        ),
                      const SizedBox(height: GlassLiquidTheme.spacingXLarge),
                      _note(
                        'Trending this week — TMDB',
                        hasKey
                            ? 'What is popular right now. Listings only: these '
                                  'are not playable here unless you already hold '
                                  'the film.'
                            : 'Add a TMDB key in Settings to see what is '
                                  'popular right now, and to pull posters and '
                                  'synopses into your own library.',
                      ),
                      if (_trending.isNotEmpty)
                        ContentRail(
                          heading: 'Trending this week',
                          height: 320,
                          children: [
                            for (final match in _trending)
                              PosterCard(
                                title: match.toDisplayTitle(),
                                subtitle: 'Not in your library',
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// An Archive item drawn as a catalogue card. Not saved anywhere — the
  /// operator is browsing, and nothing touches their library until they add it.
  MediaTitle _asTitle(ArchiveItem item) => MediaTitle(
    name: item.name,
    year: item.year,
    synopsis: item.synopsis,
    posterPath: item.thumbnailUrl,
  );

  Widget _searchBar() => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: GlassLiquidTheme.spacingXLarge,
    ),
    child: Row(
      children: [
        Expanded(
          child: GlassInputField(
            controller: _searchController,
            hintText: 'Search free films by title',
            onSubmitted: (_) => _search(),
          ),
        ),
        const SizedBox(width: GlassLiquidTheme.spacingMedium),
        GlassButton(onPressed: _search, child: const Text('Search')),
      ],
    ),
  );

  Widget _note(String heading, String body) => Padding(
    padding: const EdgeInsets.only(
      left: GlassLiquidTheme.spacingXLarge,
      right: GlassLiquidTheme.spacingXLarge,
      bottom: GlassLiquidTheme.spacingMedium,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          heading,
          style: GoogleFonts.poppins(
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: GlassLiquidTheme.textPrimary,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          body,
          style: GoogleFonts.poppins(
            fontSize: 13,
            color: GlassLiquidTheme.textTertiary,
          ),
        ),
      ],
    ),
  );

  Widget _empty(String message) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: GlassLiquidTheme.spacingXLarge,
      vertical: GlassLiquidTheme.spacingLarge,
    ),
    child: Text(
      message,
      style: GoogleFonts.poppins(
        fontSize: 13,
        color: GlassLiquidTheme.textTertiary,
      ),
    ),
  );
}
