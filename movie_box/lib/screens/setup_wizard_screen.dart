import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:theye_ui/theye_ui.dart';

import '../config/movie_box_config.dart';
import '../services/catalogue_import.dart';
import 'app_shell.dart';

/// First run. Four steps, against the POS products' fifteen.
///
/// Same shape as `setup_wizard_screen.dart` in every other product — an
/// `int _step`, parallel switches for validation and body, save on each
/// advance, `setupComplete = true` at the end — but most of what those ask
/// about does not exist here. No tax registration, no receipt footer, no
/// financial-year genesis, no barcode devices: Movie Box takes no payments and
/// keeps no books.
class SetupWizardScreen extends StatefulWidget {
  const SetupWizardScreen({super.key});

  @override
  State<SetupWizardScreen> createState() => _SetupWizardScreenState();
}

class _SetupWizardScreenState extends State<SetupWizardScreen> {
  static const _stepWelcome = 0;
  static const _stepIdentity = 1;
  static const _stepLogo = 2;
  static const _stepCatalogue = 3;
  static const _stepPlayback = 4;

  static const _steps = [
    'Welcome',
    'Your name',
    'Logo',
    'Catalogue',
    'Playback',
  ];

  final _config = MovieBoxConfig.instance;
  final _nameController = TextEditingController();
  final _pathController = TextEditingController();

  int _step = 0;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _nameController.dispose();
    _pathController.dispose();
    super.dispose();
  }

  String? _validate() {
    switch (_step) {
      case _stepIdentity:
        return MovieBoxProfile.validateName(_nameController.text);
      case _stepCatalogue:
        if (_pathController.text.trim().isEmpty) {
          return 'Point Movie Box at your library first';
        }
        return null;
      default:
        return null;
    }
  }

  Future<void> _next() async {
    final invalid = _validate();
    if (invalid != null) {
      setState(() => _error = invalid);
      return;
    }
    setState(() {
      _error = null;
      _busy = true;
    });

    final profile = _config.profile;
    if (_step == _stepIdentity) {
      profile.operatorName = _nameController.text.trim();
    }
    if (_step == _stepCatalogue) {
      profile.cataloguePath = _pathController.text.trim();
    }
    await _config.save();

    if (_step == _steps.length - 1) {
      await _finish();
      return;
    }
    if (mounted) {
      setState(() {
        _step++;
        _busy = false;
      });
    }
  }

  Future<void> _finish() async {
    _config.profile.setupComplete = true;
    await _config.save();
    // Best-effort first scan. A failure here is not fatal — the operator can
    // retry from Settings — so it must not block finishing setup.
    await CatalogueImport.run();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(builder: (_) => const AppShell()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: GlassLiquidTheme.currentBackground,
      body: Container(
        decoration: BoxDecoration(gradient: GlassLiquidTheme.glassGradient),
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(GlassLiquidTheme.spacingXLarge),
                child: GlassCard(
                  padding: const EdgeInsets.all(GlassLiquidTheme.spacingXLarge),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Step ${_step + 1} of ${_steps.length} · ${_steps[_step]}',
                        style: GoogleFonts.poppins(
                          fontSize: 12,
                          letterSpacing: 1.2,
                          color: GlassLiquidTheme.textTertiary,
                        ),
                      ),
                      const SizedBox(height: GlassLiquidTheme.spacingMedium),
                      ..._body(),
                      if (_error != null) ...[
                        const SizedBox(height: GlassLiquidTheme.spacingMedium),
                        Text(
                          _error!,
                          style: GoogleFonts.poppins(
                            fontSize: 13,
                            color: GlassLiquidTheme.error,
                          ),
                        ),
                      ],
                      const SizedBox(height: GlassLiquidTheme.spacingXLarge),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          if (_step > 0)
                            TextButton(
                              onPressed: _busy
                                  ? null
                                  : () => setState(() => _step--),
                              child: const Text('Back'),
                            ),
                          const SizedBox(width: GlassLiquidTheme.spacingSmall),
                          GlassButton(
                            onPressed: _busy ? null : _next,
                            child: Text(
                              _step == _steps.length - 1 ? 'Finish' : 'Next',
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _body() {
    switch (_step) {
      case _stepWelcome:
        return [
          _heading('Set up Movie Box'),
          _para(
            'Four questions, then Movie Box will index your library. '
            'Nothing is shipped with this app — the catalogue, the artwork and '
            'the branding are all yours.',
          ),
        ];

      case _stepIdentity:
        return [
          _heading('What should this be called?'),
          _para(
            'Shown in the navigation bar. Your logo can be added later in '
            'Settings; until then viewers see your initials.',
          ),
          const SizedBox(height: GlassLiquidTheme.spacingMedium),
          GlassInputField(
            controller: _nameController,
            hintText: 'e.g. Kampala Film Club',
            labelText: 'Name',
          ),
        ];

      case _stepLogo:
        return [
          _heading('Your logo'),
          _para(
            'Optional, and changeable later in Settings. Until one is set, the '
            'navigation bar shows your initials — never anyone else\'s mark.',
          ),
          const SizedBox(height: GlassLiquidTheme.spacingMedium),
          LogoPicker(
            onImport: _config.importLogo,
            loadBytes: _config.logoBytes,
            initials: _config.profile.initials,
            fallbackIcon: Icons.movie_rounded,
            specText:
                'PNG with a transparent background, square, 512x512 px minimum.',
            onChanged: () => setState(() {}),
          ),
        ];

      case _stepCatalogue:
        return [
          _heading('Where is your library?'),
          _para(
            'A folder to scan, or a JSON manifest you maintain. Either way it '
            'stays yours — Movie Box only reads what you point it at.',
          ),
          const SizedBox(height: GlassLiquidTheme.spacingMedium),
          GlassSegmented<CatalogueSource>(
            selected: _config.profile.catalogueSource,
            options: const [
              (CatalogueSource.folderScan, 'Scan a folder', Icons.folder_open),
              (CatalogueSource.manifest, 'JSON manifest', Icons.data_object),
            ],
            onChanged: (v) =>
                setState(() => _config.profile.catalogueSource = v),
          ),
          const SizedBox(height: GlassLiquidTheme.spacingMedium),
          GlassInputField(
            controller: _pathController,
            hintText:
                _config.profile.catalogueSource == CatalogueSource.folderScan
                ? '/home/you/Videos'
                : '/home/you/catalogue.json',
            labelText: 'Location',
          ),
        ];

      case _stepPlayback:
      default:
        return [
          _heading('Playback'),
          _para(
            'A title past this point counts as finished and drops off Continue '
            'Watching, instead of sitting there at 99% forever.',
          ),
          const SizedBox(height: GlassLiquidTheme.spacingMedium),
          Row(
            children: [
              Expanded(
                child: Slider(
                  min: 80,
                  max: 100,
                  divisions: 20,
                  value: _config.profile.resumeThresholdPercent.toDouble(),
                  label: '${_config.profile.resumeThresholdPercent}%',
                  onChanged: (v) => setState(
                    () => _config.profile.resumeThresholdPercent = v.round(),
                  ),
                ),
              ),
              Text(
                '${_config.profile.resumeThresholdPercent}%',
                style: GoogleFonts.poppins(
                  color: GlassLiquidTheme.textSecondary,
                ),
              ),
            ],
          ),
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
            onChanged: (v) =>
                setState(() => _config.profile.autoplayNextEpisode = v),
          ),
        ];
    }
  }

  Widget _heading(String text) => Text(
    text,
    style: GoogleFonts.poppins(
      fontSize: 24,
      fontWeight: FontWeight.w600,
      color: GlassLiquidTheme.textPrimary,
    ),
  );

  Widget _para(String text) => Padding(
    padding: const EdgeInsets.only(top: GlassLiquidTheme.spacingSmall),
    child: Text(
      text,
      style: GoogleFonts.poppins(
        fontSize: 14,
        height: 1.5,
        color: GlassLiquidTheme.textTertiary,
      ),
    ),
  );
}
