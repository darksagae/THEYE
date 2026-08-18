import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/movie_box_database.dart';
import '../models/models.dart';
import '../widgets/focus_ring.dart';
import '../widgets/hero_banner.dart';
import 'player_screen.dart';
import '../widgets/back_shortcut.dart';

/// One title: metadata, and either a Play button (movie) or its episodes.
class DetailScreen extends StatefulWidget {
  const DetailScreen({super.key, required this.title});

  final MediaTitle title;

  @override
  State<DetailScreen> createState() => _DetailScreenState();
}

class _DetailScreenState extends State<DetailScreen> {
  final _db = MovieBoxDatabase.instance;

  List<Season> _seasons = const [];
  final Map<int, List<Episode>> _episodes = {};
  bool _inMyList = false;
  WatchProgress? _progress;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final id = widget.title.id!;
    final inList = await _db.isInMyList(id);
    final progress = await _db.progressFor(id);
    var seasons = const <Season>[];
    if (widget.title.isSeries) {
      seasons = await _db.seasonsOf(id);
      for (final s in seasons) {
        _episodes[s.id!] = await _db.episodesOf(s.id!);
      }
    }
    if (!mounted) return;
    setState(() {
      _seasons = seasons;
      _inMyList = inList;
      _progress = progress;
      _loading = false;
    });
  }

  Future<void> _toggleMyList() async {
    await _db.toggleMyList(widget.title.id!);
    final now = await _db.isInMyList(widget.title.id!);
    if (mounted) setState(() => _inMyList = now);
  }

  Future<void> _play({Episode? episode, int resumeFrom = 0}) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlayerScreen(
          title: widget.title,
          episode: episode,
          resumeFrom: resumeFrom,
        ),
      ),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return BackShortcut(
      child: Scaffold(
        backgroundColor: GlassLiquidTheme.currentBackground,
        body: Container(
          decoration: BoxDecoration(gradient: GlassLiquidTheme.glassGradient),
          child: SafeArea(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : Stack(
                    children: [
                      ListView(
                        padding: const EdgeInsets.only(
                          bottom: GlassLiquidTheme.spacingXXLarge,
                        ),
                        children: [
                          HeroBanner(
                            title: widget.title,
                            autofocus: true,
                            height: 380,
                            onPlay: () => _play(
                              resumeFrom: _progress?.positionSeconds ?? 0,
                            ),
                            onDetails: _toggleMyList,
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: GlassLiquidTheme.spacingXLarge,
                            ),
                            child: Row(
                              children: [
                                FaIcon(
                                  _inMyList
                                      ? FontAwesomeIcons.solidBookmark
                                      : FontAwesomeIcons.bookmark,
                                  size: 13,
                                  color: GlassLiquidTheme.textTertiary,
                                ),
                                const SizedBox(
                                  width: GlassLiquidTheme.spacingSmall,
                                ),
                                Text(
                                  _inMyList
                                      ? 'In your list'
                                      : 'Not in your list',
                                  style: GoogleFonts.poppins(
                                    fontSize: 13,
                                    color: GlassLiquidTheme.textTertiary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          for (final season in _seasons) ...[
                            const SizedBox(
                              height: GlassLiquidTheme.spacingLarge,
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: GlassLiquidTheme.spacingXLarge,
                              ),
                              child: Text(
                                season.name.isEmpty
                                    ? 'Season ${season.number}'
                                    : season.name,
                                style: GoogleFonts.poppins(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w600,
                                  color: GlassLiquidTheme.textPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(
                              height: GlassLiquidTheme.spacingSmall,
                            ),
                            for (final ep
                                in _episodes[season.id!] ?? const <Episode>[])
                              _EpisodeRow(
                                episode: ep,
                                onPressed: () => _play(episode: ep),
                              ),
                          ],
                        ],
                      ),
                      // Over the hero rather than above it: the backdrop runs
                      // to the top of the screen and a header bar would cost
                      // it 60px on a layout meant to be read across a room.
                      const Positioned(
                        top: GlassLiquidTheme.spacingMedium,
                        left: GlassLiquidTheme.spacingMedium,
                        child: BackChip(),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class _EpisodeRow extends StatelessWidget {
  const _EpisodeRow({required this.episode, required this.onPressed});

  final Episode episode;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        GlassLiquidTheme.spacingXLarge,
        0,
        GlassLiquidTheme.spacingXLarge,
        GlassLiquidTheme.spacingSmall,
      ),
      child: FocusRing(
        onPressed: onPressed,
        semanticLabel: 'Episode ${episode.number}, ${episode.name}',
        borderRadius: GlassLiquidTheme.radiusMedium,
        scaleOnFocus: 1.01,
        child: Container(
          padding: const EdgeInsets.all(GlassLiquidTheme.spacingMedium),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusMedium),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 34,
                child: Text(
                  '${episode.number}',
                  style: GoogleFonts.poppins(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: GlassLiquidTheme.textTertiary,
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      episode.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: GlassLiquidTheme.textPrimary,
                      ),
                    ),
                    if (episode.synopsis.isNotEmpty)
                      Text(
                        episode.synopsis,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.poppins(
                          fontSize: 12,
                          color: GlassLiquidTheme.textTertiary,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: GlassLiquidTheme.spacingSmall),
              FaIcon(
                FontAwesomeIcons.play,
                size: 13,
                color: GlassLiquidTheme.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
