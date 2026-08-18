import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:theye_ui/theye_ui.dart';

import '../config/movie_box_config.dart';
import '../services/catalogue_import.dart';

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

  bool _scanning = false;
  String? _lastResult;

  @override
  void dispose() {
    _pathController.dispose();
    super.dispose();
  }

  Future<void> _rescan() async {
    setState(() {
      _scanning = true;
      _lastResult = null;
    });
    _config.profile.cataloguePath = _pathController.text.trim();
    await _config.save();
    final result = await CatalogueImport.run();
    if (!mounted) return;
    setState(() {
      _scanning = false;
      _lastResult = result.summary;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: GlassLiquidTheme.currentBackground,
      body: Container(
        decoration: BoxDecoration(gradient: GlassLiquidTheme.glassGradient),
        child: SafeArea(
          child: GlassScreen(
            header: const GlassHeader(
              icon: Icons.settings,
              title: 'Settings',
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
    );
  }

  Widget _sectionTitle(String text) => Text(
    text,
    style: GoogleFonts.poppins(
      fontSize: 17,
      fontWeight: FontWeight.w600,
      color: GlassLiquidTheme.textPrimary,
    ),
  );
}
