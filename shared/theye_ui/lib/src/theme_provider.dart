import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'glass_liquid_theme.dart';

class ThemeProvider extends ChangeNotifier with WidgetsBindingObserver {
  Color _primaryBackground = const Color(0xFF1A1A1A); // modern_glass default
  Color _secondaryBackground = const Color(0xFF2A2A2A); // modern_glass default
  Color _accentBackground = const Color(0xFF3A3A3A); // modern_glass default

  /// The dark and light background triples, kept apart.
  ///
  /// One shared triple would mean that flipping to light and nudging the Depth
  /// slider silently overwrote the dark colours the operator had chosen, and
  /// they would find out on the next sunrise.
  List<Color> _darkTriple = const [
    Color(0xFF1A1A1A),
    Color(0xFF2A2A2A),
    Color(0xFF3A3A3A),
  ];
  List<Color> _lightTriple = const [
    Color(0xFFF7F7F8),
    Color(0xFFEDEDEE),
    Color(0xFFE1E1E3),
  ];

  /// Light, dark, or follow the machine. Defaults to following.
  ThemeMode _mode = ThemeMode.system;

  /// What the OS currently says, refreshed whenever it changes.
  Brightness _platformBrightness =
      PlatformDispatcher.instance.platformBrightness;
  
  // Dynamic controls (Hue and Intensity)
  // Hue in degrees [0, 360], Intensity [0.0, 1.0]
  double _hue = 220.0;
  double _intensity = 0.6;
  
  // Predefined theme sets inspired by glass liquid UI images
  static const Map<String, Map<String, Color>> _themes = {
    'smart_home': {
      'primary': Color(0xFF1A1A2E),      // Deep navy from smart home UI
      'secondary': Color(0xFF16213E),    // Slightly lighter navy
      'accent': Color(0xFF4A5568),       // Neutral gray accent
    },
    'e_commerce': {
      'primary': Color(0xFF2C2C54),      // Rich purple-gray from furniture UI
      'secondary': Color(0xFF40407A),    // Medium purple
      'accent': Color(0xFF706FD3),       // Light purple accent
    },
    'living_room': {
      'primary': Color(0xFF1E1E2E),      // Warm dark gray from living room UI
      'secondary': Color(0xFF2D2D44),    // Medium warm gray
      'accent': Color(0xFF4A4A6A),       // Soft purple-gray
    },
    'ocean_view': {
      'primary': Color(0xFF2D3748),      // Deep charcoal
      'secondary': Color(0xFF4A5568),    // Medium charcoal
      'accent': Color(0xFF718096),       // Light charcoal
    },
    'modern_glass': {
      'primary': Color(0xFF1A1A1A),      // Pure dark with glass effect
      'secondary': Color(0xFF2A2A2A),    // Slightly lighter
      'accent': Color(0xFF3A3A3A),       // Medium gray
    },
    'frosted_blue': {
      'primary': Color(0xFF2A2A2A),      // Deep frosted gray
      'secondary': Color(0xFF3A3A3A),    // Medium frosted gray
      'accent': Color(0xFF4A4A4A),       // Light frosted gray
    },
  };
  
  /// The same six presets, answered for a light page.
  ///
  /// Six more entries rather than twelve separate presets, so `availableThemes`,
  /// `currentTheme` and every swatch call site are untouched: a preset picks
  /// the character, the brightness picks which end of the scale it is drawn at.
  static const Map<String, Map<String, Color>> _lightThemes = {
    'smart_home': {
      'primary': Color(0xFFF4F6FB),
      'secondary': Color(0xFFE9EDF6),
      'accent': Color(0xFFDCE3F0),
    },
    'e_commerce': {
      'primary': Color(0xFFF6F4FB),
      'secondary': Color(0xFFEDE9F7),
      'accent': Color(0xFFE0DAF1),
    },
    'living_room': {
      'primary': Color(0xFFF6F5F9),
      'secondary': Color(0xFFECEAF2),
      'accent': Color(0xFFDFDCE9),
    },
    'ocean_view': {
      'primary': Color(0xFFF2F5F7),
      'secondary': Color(0xFFE6EBEF),
      'accent': Color(0xFFD8E0E6),
    },
    'modern_glass': {
      'primary': Color(0xFFF7F7F8),
      'secondary': Color(0xFFEDEDEE),
      'accent': Color(0xFFE1E1E3),
    },
    'frosted_blue': {
      'primary': Color(0xFFF1F4F8),
      'secondary': Color(0xFFE4E9F0),
      'accent': Color(0xFFD5DDE8),
    },
  };

  String _currentTheme = 'modern_glass';
  static const String _prefsThemeKey = 'theye_theme_key';
  static const String _prefsModeKey = 'theye_theme_mode';
  static const String _prefsLightPrimaryKey = 'theye_theme_light_primary_argb';
  static const String _prefsLightSecondaryKey =
      'theye_theme_light_secondary_argb';
  static const String _prefsLightAccentKey = 'theye_theme_light_accent_argb';

  /// Set once a legacy key namespace has been read and written forward, so the
  /// scan runs at most once per install.
  static const String _prefsMigratedKey = 'theye_theme_migrated_v1';
  static const String _prefsHueKey = 'theye_theme_hue';
  static const String _prefsIntensityKey = 'theye_theme_intensity';
  static const String _prefsPrimaryArgbKey = 'theye_theme_primary_argb';
  static const String _prefsSecondaryArgbKey = 'theye_theme_secondary_argb';
  static const String _prefsAccentArgbKey = 'theye_theme_accent_argb';

  ThemeProvider() {
    WidgetsBinding.instance.addObserver(this);
    _apply();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// The OS theme changed under us. Only matters while following it.
  @override
  void didChangePlatformBrightness() {
    _platformBrightness = PlatformDispatcher.instance.platformBrightness;
    if (_mode == ThemeMode.system) _apply();
  }

  Color get primaryBackground => _primaryBackground;
  Color get secondaryBackground => _secondaryBackground;
  Color get accentBackground => _accentBackground;
  String get currentTheme => _currentTheme;
  double get hue => _hue;
  double get intensity => _intensity;

  ThemeMode get mode => _mode;

  /// The brightness actually in force, with `system` already resolved.
  ///
  /// Everything reads this rather than deciding for itself. In particular
  /// `MaterialApp` must be handed `themeMode` derived from this and never
  /// `ThemeMode.system` directly: Flutter would then resolve the platform
  /// brightness independently, and any disagreement shows up as Material
  /// widgets in one brightness and glass panels in the other.
  Brightness get brightness => switch (_mode) {
        ThemeMode.light => Brightness.light,
        ThemeMode.dark => Brightness.dark,
        ThemeMode.system => _platformBrightness,
      };

  bool get isDark => brightness == Brightness.dark;

  Future<void> setThemeMode(ThemeMode next) async {
    if (next == _mode) return;
    _mode = next;
    _apply();
    await _persistThemeState();
  }

  /// Push the current brightness and its triple into the theme, then rebuild.
  void _apply() {
    GlassLiquidTheme.applyBrightness(brightness);
    final triple = isDark ? _darkTriple : _lightTriple;
    _primaryBackground = triple[0];
    _secondaryBackground = triple[1];
    _accentBackground = triple[2];
    GlassLiquidTheme.updateBackgroundColors(
      primary: _primaryBackground,
      secondary: _secondaryBackground,
      accent: _accentBackground,
    );
    notifyListeners();
  }
  
  LinearGradient get backgroundGradient => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      _primaryBackground,
      _secondaryBackground,
      _accentBackground,
    ],
  );
  
  void updateBackgroundColors({
    Color? primary,
    Color? secondary,
    Color? accent,
  }) {
    bool changed = false;
    
    if (primary != null && primary != _primaryBackground) {
      _primaryBackground = primary;
      changed = true;
    }
    if (secondary != null && secondary != _secondaryBackground) {
      _secondaryBackground = secondary;
      changed = true;
    }
    if (accent != null && accent != _accentBackground) {
      _accentBackground = accent;
      changed = true;
    }
    
    if (changed) {
      _currentTheme = 'custom';
      // Update the global theme
      GlassLiquidTheme.updateBackgroundColors(
        primary: _primaryBackground,
        secondary: _secondaryBackground,
        accent: _accentBackground,
      );
      notifyListeners();
      _persistThemeState();
    }
  }
  
  void setTheme(String themeName) {
    if (!_themes.containsKey(themeName)) return;
    _currentTheme = themeName;

    // Both sides at once, so flipping brightness later finds the preset
    // already applied rather than falling back to whatever was there before.
    final dark = _themes[themeName]!;
    _darkTriple = [dark['primary']!, dark['secondary']!, dark['accent']!];
    final light = _lightThemes[themeName] ?? _lightThemes['modern_glass']!;
    _lightTriple = [light['primary']!, light['secondary']!, light['accent']!];

    // Hue and intensity are derived from the dark triple whichever brightness
    // is showing. Deriving them from a light page instead would read a
    // luminance near white and snap the Depth slider to its top, which looks
    // to the operator like the slider moving on its own.
    _hue = HSLColor.fromColor(_darkTriple[0]).hue;
    _intensity = _estimateIntensityFromColors(
      _darkTriple[0],
      _darkTriple[1],
      _darkTriple[2],
    );

    _apply();
    _persistThemeState();
  }

  /// Persists preset name, hue, intensity, and the three background colors so startup matches last user choice.
  Future<void> _persistThemeState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsThemeKey, _currentTheme);
      await prefs.setDouble(_prefsHueKey, _hue);
      await prefs.setDouble(_prefsIntensityKey, _intensity);
      await prefs.setString(_prefsModeKey, _mode.name);
      await prefs.setInt(_prefsPrimaryArgbKey, _darkTriple[0].toARGB32());
      await prefs.setInt(_prefsSecondaryArgbKey, _darkTriple[1].toARGB32());
      await prefs.setInt(_prefsAccentArgbKey, _darkTriple[2].toARGB32());
      await prefs.setInt(_prefsLightPrimaryKey, _lightTriple[0].toARGB32());
      await prefs.setInt(_prefsLightSecondaryKey, _lightTriple[1].toARGB32());
      await prefs.setInt(_prefsLightAccentKey, _lightTriple[2].toARGB32());
    } catch (_) {
      // Ignore persistence errors; theme still works in-memory
    }
  }

  Future<void> loadFromPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await _migrateLegacyKeys(prefs);

      final mode = prefs.getString(_prefsModeKey);
      if (mode != null) {
        _mode = ThemeMode.values.firstWhere(
          (m) => m.name == mode,
          orElse: () => ThemeMode.system,
        );
      }

      _hue = prefs.getDouble(_prefsHueKey) ?? _hue;
      _intensity = prefs.getDouble(_prefsIntensityKey) ?? _intensity;
      final name = prefs.getString(_prefsThemeKey);
      if (name != null && name.isNotEmpty) _currentTheme = name;

      final p = prefs.getInt(_prefsPrimaryArgbKey);
      final sec = prefs.getInt(_prefsSecondaryArgbKey);
      final a = prefs.getInt(_prefsAccentArgbKey);
      if (p != null && sec != null && a != null) {
        _darkTriple = [Color(p), Color(sec), Color(a)];
      } else if (name != null && _themes.containsKey(name)) {
        // Legacy: only the named preset was saved.
        final t = _themes[name]!;
        _darkTriple = [t['primary']!, t['secondary']!, t['accent']!];
      }

      final lp = prefs.getInt(_prefsLightPrimaryKey);
      final ls = prefs.getInt(_prefsLightSecondaryKey);
      final la = prefs.getInt(_prefsLightAccentKey);
      if (lp != null && ls != null && la != null) {
        _lightTriple = [Color(lp), Color(ls), Color(la)];
      } else {
        // No light colours stored yet - this install predates light mode. Take
        // the light counterpart of whichever preset is in use rather than
        // leaving the light page painted the default grey.
        final t = _lightThemes[_currentTheme] ?? _lightThemes['modern_glass']!;
        _lightTriple = [t['primary']!, t['secondary']!, t['accent']!];
      }

      _apply();
    } catch (_) {
      // If prefs are unavailable, keep default theme
    }
  }

  /// Read a theme saved under an older key namespace and write it forward.
  ///
  /// Three namespaces exist in the wild: this package's `theye_theme_*`, the
  /// four original tills' unprefixed `theme_*`, and car sales' `_v2` suffixed
  /// variant. An operator who has spent time getting the colours right should
  /// not lose them because the code that stores them moved packages.
  ///
  /// The legacy keys are read, never deleted. They cost nothing and they are
  /// the only thing that makes a rollback survivable.
  Future<void> _migrateLegacyKeys(SharedPreferences prefs) async {
    if (prefs.getBool(_prefsMigratedKey) ?? false) return;
    if (prefs.getInt(_prefsPrimaryArgbKey) != null) {
      await prefs.setBool(_prefsMigratedKey, true);
      return;
    }

    const namespaces = [
      // car sales
      ('theye_theme_key_v2', 'theye_theme_hue_v2', 'theye_theme_intensity_v2',
          'theye_theme_primary_argb_v2', 'theye_theme_secondary_argb_v2',
          'theye_theme_accent_argb_v2'),
      // the four original tills
      ('theme_key', 'theme_hue', 'theme_intensity', 'theme_primary_argb',
          'theme_secondary_argb', 'theme_accent_argb'),
    ];

    for (final (kKey, kHue, kInt, kP, kS, kA) in namespaces) {
      final p = prefs.getInt(kP);
      final sec = prefs.getInt(kS);
      final a = prefs.getInt(kA);
      final name = prefs.getString(kKey);
      if (p == null && sec == null && a == null && name == null) continue;

      if (p != null) await prefs.setInt(_prefsPrimaryArgbKey, p);
      if (sec != null) await prefs.setInt(_prefsSecondaryArgbKey, sec);
      if (a != null) await prefs.setInt(_prefsAccentArgbKey, a);
      final hue = prefs.getDouble(kHue);
      if (hue != null) await prefs.setDouble(_prefsHueKey, hue);
      final intensity = prefs.getDouble(kInt);
      if (intensity != null) {
        await prefs.setDouble(_prefsIntensityKey, intensity);
      }
      if (name != null) await prefs.setString(_prefsThemeKey, name);
      break;
    }

    await prefs.setBool(_prefsMigratedKey, true);
  }
  
  List<String> get availableThemes => _themes.keys.toList();
  
  void resetToDefault() {
    setTheme('smart_home');
  }

  // ===== Hue/Intensity API =====
  void setHue(double newHue) {
    if (newHue == _hue) return;
    _hue = newHue.clamp(0.0, 360.0);
    _currentTheme = 'custom';
    _applyHueIntensity();
  }
  
  void setIntensity(double newIntensity) {
    if (newIntensity == _intensity) return;
    _intensity = newIntensity.clamp(0.0, 1.0);
    _currentTheme = 'custom';
    _applyHueIntensity();
  }

  void _applyHueIntensity() {
    // Only the brightness on screen is regenerated. The other side keeps
    // whatever the operator last chose for it.
    final colors = _generateColorsFromHueIntensity(_hue, _intensity, brightness);
    if (isDark) {
      _darkTriple = colors;
    } else {
      _lightTriple = colors;
    }
    _apply();
    _persistThemeState();
  }

  List<Color> _generateColorsFromHueIntensity(
    double hue,
    double intensity,
    Brightness brightness,
  ) {
    // Dark: unchanged, band for band. Light: the same gesture measured
    // downward from white instead of upward from black, so Depth still means
    // "more depth" rather than reversing on the operator. Saturation drops
    // because a saturated pastel page behind translucent panels is unusable.
    final double saturation = brightness == Brightness.dark ? 0.60 : 0.30;
    final double l1, l2, l3;
    if (brightness == Brightness.dark) {
      l1 = (0.10 + 0.30 * intensity).clamp(0.0, 0.9);
      l2 = (0.18 + 0.30 * intensity).clamp(0.0, 0.9);
      l3 = (0.26 + 0.30 * intensity).clamp(0.0, 0.9);
    } else {
      l1 = (0.97 - 0.10 * intensity).clamp(0.1, 1.0);
      l2 = (0.93 - 0.10 * intensity).clamp(0.1, 1.0);
      l3 = (0.88 - 0.10 * intensity).clamp(0.1, 1.0);
    }
    final primary = HSLColor.fromAHSL(1.0, hue, saturation, l1).toColor();
    final secondary = HSLColor.fromAHSL(1.0, hue, saturation, l2).toColor();
    final accent = HSLColor.fromAHSL(1.0, hue, saturation, l3).toColor();
    return [primary, secondary, accent];
  }

  double _estimateIntensityFromColors(Color a, Color b, Color c) {
    // Rough estimate based on perceived luminance average. The channels are
    // already 0..1 doubles on Color's current API, so there is no /255 here —
    // the weights sum to 1 and the result lands in the same range as before.
    double lum(Color x) => 0.299 * x.r + 0.587 * x.g + 0.114 * x.b;
    final avg = (lum(a) + lum(b) + lum(c)) / 3.0;
    // Map luminance roughly back to intensity range
    return avg.clamp(0.0, 1.0);
  }
}
