import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:theye_ui/theye_ui.dart';

import '../config/movie_box_config.dart';
import '../db/movie_box_database.dart';
import '../services/catalogue_import.dart';
import 'discover_screen.dart';
import '../widgets/back_shortcut.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _config = MovieBoxConfig.instance;
  late final _pathController = TextEditingController(
    text: _config.profile.cataloguePath,
  );
  late final _tmdbController = TextEditingController(
    text: _config.profile.tmdbApiKey,
  );
  late final _archiveController = TextEditingController(
    text: _config.profile.archiveQuery,
  );

  bool _scanning = false;
  bool _keyVisible = false;
  String? _lastResult;
  String? _cacheResult;
  String? _archiveResult;

  @override
  void dispose() {
    _pathController.dispose();
    _tmdbController.dispose();
    _archiveController.dispose();
    super.dispose();
  }

  Future<void> _rescan() async {
    setState(() {
      _scanning = true;
      _lastResult = null;
    });
    _config.profile.cataloguePath = _pathController.text.trim();
    _config.profile.tmdbApiKey = _tmdbController.text.trim();
    await _config.save();
    final result = await CatalogueImport.run();
    if (!mounted) return;
    setState(() {
      _scanning = false;
      _lastResult = result.summary;
    });
  }

  Future<void> _saveKey() async {
    _config.profile.tmdbApiKey = _tmdbController.text.trim();
    await _config.save();
    if (!mounted) return;
    setState(
      () => _cacheResult = _config.profile.tmdbApiKey.isEmpty
          ? 'Key cleared. Scans will use only the artwork on your disk.'
          : 'Key saved. Rescan your library to pull artwork in.',
    );
  }

  Future<void> _saveArchiveQuery() async {
    _config.profile.archiveQuery = _archiveController.text.trim();
    await _config.save();
    if (!mounted) return;
    setState(
      () => _archiveResult = _config.profile.archiveQuery.isEmpty
          ? 'Cleared. Discover shows public-domain films only.'
          : 'Saved. Your uploads appear on the Discover screen.',
    );
  }

  /// Forces the next scan to ask TMDB again.
  ///
  /// Worth a button because the cache holds misses as well as hits: an
  /// operator who typed their key in wrong, scanned, and then fixed it would
  /// otherwise keep getting the cached "no match" for every one of their
  /// files.
  Future<void> _clearCache() async {
    final removed = await MovieBoxDatabase.instance.clearTmdbCache();
    if (!mounted) return;
    setState(() => _cacheResult = 'Cleared $removed cached lookups.');
  }

  @override
  Widget build(BuildContext context) {
    return BackShortcut(
      child: Scaffold(
        backgroundColor: GlassLiquidTheme.currentBackground,
        body: Container(
          decoration: BoxDecoration(gradient: GlassLiquidTheme.glassGradient),
          child: SafeArea(
            child: GlassScreen(
              header: const GlassHeader(
                icon: Icons.settings,
                title: 'Settings',
                leading: BackChip(),
              ),
              child: ListView(
                children: [
                  GlassPanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _sectionTitle('Your branding'),
                        const SizedBox(height: GlassLiquidTheme.spacingSmall),
                        LogoPicker(
                          onImport: _config.importLogo,
                          loadBytes: _config.logoBytes,
                          initials: _config.profile.initials,
                          fallbackIcon: Icons.movie_rounded,
                          specText:
                              'PNG with a transparent background, square, '
                              '512x512 px minimum.',
                          onChanged: () => setState(() {}),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: GlassLiquidTheme.spacingMedium),
                  GlassPanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _sectionTitle('Catalogue'),
                        const SizedBox(height: GlassLiquidTheme.spacingSmall),
                        GlassInputField(
                          controller: _pathController,
                          labelText: 'Library location',
                          hintText: '/home/you/Videos',
                        ),
                        const SizedBox(height: GlassLiquidTheme.spacingMedium),
                        GlassButton(
                          onPressed: _scanning ? null : _rescan,
                          isLoading: _scanning,
                          child: const Text('Rescan library'),
                        ),
                        if (_lastResult != null) ...[
                          const SizedBox(height: GlassLiquidTheme.spacingSmall),
                          Text(
                            _lastResult!,
                            style: GoogleFonts.poppins(
                              fontSize: 13,
                              color: GlassLiquidTheme.textTertiary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: GlassLiquidTheme.spacingMedium),
                  GlassPanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _sectionTitle('Artwork and metadata (TMDB)'),
                        const SizedBox(height: 4),
                        _hint(
                          'Your own key from themoviedb.org, which is free. '
                          'With one, a scan fills in posters, ratings, years, '
                          'genres and synopses for files that would otherwise '
                          'show only a filename. Without one, everything else '
                          'works exactly the same \u2014 you just keep whatever '
                          'artwork is already beside your media.',
                        ),
                        const SizedBox(height: GlassLiquidTheme.spacingMedium),
                        GlassInputField(
                          controller: _tmdbController,
                          labelText: 'TMDB API key',
                          hintText: 'Leave empty to turn metadata lookup off',
                          obscureText: !_keyVisible,
                          suffixIcon: IconButton(
                            icon: Icon(
                              _keyVisible
                                  ? Icons.visibility_off_rounded
                                  : Icons.visibility_rounded,
                              size: 18,
                              color: GlassLiquidTheme.textTertiary,
                            ),
                            onPressed: () =>
                                setState(() => _keyVisible = !_keyVisible),
                          ),
                          onSubmitted: (_) => _saveKey(),
                        ),
                        const SizedBox(height: GlassLiquidTheme.spacingMedium),
                        Wrap(
                          spacing: GlassLiquidTheme.spacingMedium,
                          runSpacing: GlassLiquidTheme.spacingSmall,
                          children: [
                            GlassButton(
                              onPressed: _saveKey,
                              child: const Text('Save key'),
                            ),
                            GlassButton(
                              onPressed: _clearCache,
                              child: const Text('Clear cached lookups'),
                            ),
                            GlassButton(
                              onPressed: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => const DiscoverScreen(),
                                ),
                              ),
                              child: const Text('Discover films'),
                            ),
                          ],
                        ),
                        if (_cacheResult != null) ...[
                          const SizedBox(height: GlassLiquidTheme.spacingSmall),
                          _hint(_cacheResult!),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: GlassLiquidTheme.spacingMedium),
                  GlassPanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _sectionTitle('Your own uploads'),
                        _hint(
                          'If you have uploaded films to the Internet Archive '
                          'yourself, name them here and they get their own row '
                          'on Discover. Two forms work:\n\n'
                          '    subject:("yourtag")\n'
                          '    uploader:("you@example.com")\n\n'
                          'The tag is usually better: it keeps your email out '
                          'of the app, and lets you choose which uploads '
                          'belong in the catalogue.',
                        ),
                        const SizedBox(height: GlassLiquidTheme.spacingSmall),
                        _hint(
                          'The Archive is a public library, not private '
                          'storage. Anything you upload is world-readable and '
                          'effectively permanent, so upload only what you may '
                          'lawfully redistribute — your own films, or works '
                          'out of copyright.',
                        ),
                        const SizedBox(height: GlassLiquidTheme.spacingMedium),
                        TextField(
                          controller: _archiveController,
                          decoration: const InputDecoration(
                            labelText: 'Archive query',
                            hintText: 'subject:("yourtag")',
                          ),
                          onSubmitted: (_) => _saveArchiveQuery(),
                        ),
                        const SizedBox(height: GlassLiquidTheme.spacingMedium),
                        GlassButton(
                          onPressed: _saveArchiveQuery,
                          child: const Text('Save query'),
                        ),
                        if (_archiveResult != null) ...[
                          const SizedBox(height: GlassLiquidTheme.spacingSmall),
                          _hint(_archiveResult!),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: GlassLiquidTheme.spacingMedium),
                  GlassPanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _sectionTitle('Playback'),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          value: _config.profile.autoplayNextEpisode,
                          title: Text(
                            'Play the next episode automatically',
                            style: GoogleFonts.poppins(
                              fontSize: 14,
                              color: GlassLiquidTheme.textSecondary,
                            ),
                          ),
                          onChanged: (v) async {
                            setState(
                              () => _config.profile.autoplayNextEpisode = v,
                            );
                            await _config.save();
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _hint(String text) => Text(
    text,
    style: GoogleFonts.poppins(
      fontSize: 13,
      height: 1.4,
      color: GlassLiquidTheme.textTertiary,
    ),
  );

  Widget _sectionTitle(String text) => Text(
    text,
    style: GoogleFonts.poppins(
      fontSize: 17,
      fontWeight: FontWeight.w600,
      color: GlassLiquidTheme.textPrimary,
    ),
  );
}
