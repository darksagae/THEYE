import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/movie_box_database.dart';
import '../models/models.dart';

/// Playback, and the bookkeeping that makes Continue Watching work.
///
/// media_kit rather than video_player: video_player has no Linux
/// implementation and Linux is a required target here. media_kit uses libmpv on
/// desktop and the platform players on mobile, so one API covers all four.
class PlayerScreen extends StatefulWidget {
  const PlayerScreen({
    super.key,
    required this.title,
    this.episode,
    this.resumeFrom = 0,
  });

  final MediaTitle title;
  final Episode? episode;

  /// Seconds to seek to on open. 0 starts from the beginning.
  final int resumeFrom;

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  late final Player _player = Player();
  late final VideoController _controller = VideoController(_player);

  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration>? _durationSub;
  StreamSubscription<bool>? _completedSub;

  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;

  /// Progress is written at most this often while playing. Every position tick
  /// would be a database write several times a second for the whole runtime of
  /// a film, which is a lot of I/O to keep a number that only has to survive
  /// the app closing.
  static const _saveEvery = Duration(seconds: 5);
  DateTime _lastSave = DateTime.fromMillisecondsSinceEpoch(0);

  String? _error;

  String? get _source =>
      widget.episode?.sourcePath ??
      widget.episode?.sourceUri ??
      widget.title.sourcePath ??
      widget.title.sourceUri;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    final source = _source;
    if (source == null || source.isEmpty) {
      setState(() => _error = 'This title has no media source attached.');
      return;
    }

    _positionSub = _player.stream.position.listen((p) {
      _position = p;
      if (mounted) setState(() {});
      _maybeSave();
    });
    _durationSub = _player.stream.duration.listen((d) {
      _duration = d;
      if (mounted) setState(() {});
    });
    // Write the final position the moment playback ends, so a title watched to
    // the end leaves Continue Watching instead of lingering near 100%.
    _completedSub = _player.stream.completed.listen((done) {
      if (done) _save(force: true);
    });

    try {
      await _player.open(Media(source));
      if (widget.resumeFrom > 0) {
        await _player.seek(Duration(seconds: widget.resumeFrom));
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not play this file: $e');
    }
  }

  void _maybeSave() {
    if (DateTime.now().difference(_lastSave) < _saveEvery) return;
    _save();
  }

  Future<void> _save({bool force = false}) async {
    if (_duration.inSeconds <= 0) return; // duration not known yet
    if (!force && _position.inSeconds <= 0) return;
    _lastSave = DateTime.now();
    await MovieBoxDatabase.instance.saveProgress(
      WatchProgress(
        titleId: widget.title.id!,
        episodeId: widget.episode?.id,
        positionSeconds: _position.inSeconds,
        durationSeconds: _duration.inSeconds,
      ),
    );
  }

  @override
  void dispose() {
    // Leaving mid-film is the normal way to stop watching, so this is the save
    // that actually matters for resume. Fire-and-forget: dispose cannot await,
    // and the write is small.
    unawaited(_save(force: true));
    _positionSub?.cancel();
    _durationSub?.cancel();
    _completedSub?.cancel();
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: error != null
                  ? _PlaybackError(message: error)
                  : Video(
                      controller: _controller,
                      controls: AdaptiveVideoControls,
                    ),
            ),
            Positioned(
              top: GlassLiquidTheme.spacingMedium,
              left: GlassLiquidTheme.spacingMedium,
              child: BackButton(color: GlassLiquidTheme.textPrimary),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlaybackError extends StatelessWidget {
  const _PlaybackError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(GlassLiquidTheme.spacingXXLarge),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.error_outline,
              size: 48,
              color: GlassLiquidTheme.textTertiary,
            ),
            const SizedBox(height: GlassLiquidTheme.spacingMedium),
            Text(
              message,
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(
                fontSize: 15,
                color: GlassLiquidTheme.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
