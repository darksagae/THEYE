import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:theye_ui/theye_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(GlassLiquidTheme.resetToDefault);

  group('choosing a mode', () {
    test('defaults to following the machine', () {
      SharedPreferences.setMockInitialValues({});
      expect(ThemeProvider().mode, ThemeMode.system);
    });

    test('light and dark are fixed regardless of the machine', () async {
      SharedPreferences.setMockInitialValues({});
      final p = ThemeProvider();

      await p.setThemeMode(ThemeMode.light);
      expect(p.brightness, Brightness.light);
      expect(p.isDark, isFalse);

      await p.setThemeMode(ThemeMode.dark);
      expect(p.brightness, Brightness.dark);
      expect(p.isDark, isTrue);
    });

    test('the mode reaches the theme, not just the provider', () async {
      // The provider knowing its own mind is not the point; the point is that
      // every screen reading GlassLiquidTheme sees the same answer.
      SharedPreferences.setMockInitialValues({});
      final p = ThemeProvider();

      await p.setThemeMode(ThemeMode.light);
      expect(GlassLiquidTheme.brightness, Brightness.light);
      expect(GlassLiquidTheme.textPrimary, isNot(const Color(0xFFFFFFFF)));

      await p.setThemeMode(ThemeMode.dark);
      expect(GlassLiquidTheme.brightness, Brightness.dark);
      expect(GlassLiquidTheme.textPrimary, const Color(0xFFFFFFFF));
    });

    test('the page repaints, it does not keep the other mode\'s background',
        () async {
      SharedPreferences.setMockInitialValues({});
      final p = ThemeProvider();

      await p.setThemeMode(ThemeMode.dark);
      final dark = GlassLiquidTheme.currentBackground.computeLuminance();
      await p.setThemeMode(ThemeMode.light);
      final light = GlassLiquidTheme.currentBackground.computeLuminance();

      expect(light, greaterThan(dark));
      expect(light, greaterThan(0.7));
    });

    test('the mode is remembered', () async {
      SharedPreferences.setMockInitialValues({});
      await ThemeProvider().setThemeMode(ThemeMode.light);

      final restarted = ThemeProvider();
      await restarted.loadFromPrefs();
      expect(restarted.mode, ThemeMode.light);
    });
  });

  group('the two brightnesses keep their own colours', () {
    test('tuning one does not overwrite the other', () async {
      // A shared triple would mean flipping to light and nudging Depth
      // silently threw away the dark colours somebody had settled on, and they
      // would find out at the next sunrise.
      SharedPreferences.setMockInitialValues({});
      final p = ThemeProvider();

      await p.setThemeMode(ThemeMode.dark);
      p.setHue(10);
      final darkPrimary = p.primaryBackground;

      await p.setThemeMode(ThemeMode.light);
      p.setHue(200);
      final lightPrimary = p.primaryBackground;
      expect(lightPrimary, isNot(darkPrimary));

      await p.setThemeMode(ThemeMode.dark);
      expect(p.primaryBackground, darkPrimary);
    });

    test('depth still means depth in light, measured from white', () async {
      SharedPreferences.setMockInitialValues({});
      final p = ThemeProvider();
      await p.setThemeMode(ThemeMode.light);

      p.setIntensity(0.0);
      final shallow = p.primaryBackground.computeLuminance();
      p.setIntensity(1.0);
      final deep = p.primaryBackground.computeLuminance();

      // More depth means further from the page, which on a light page means
      // darker - the same gesture as dark mode, not its reverse.
      expect(deep, lessThan(shallow));
      expect(shallow, greaterThan(0.8));
    });

    test('a preset sets both sides at once', () async {
      SharedPreferences.setMockInitialValues({});
      final p = ThemeProvider();
      p.setTheme('ocean_view');

      await p.setThemeMode(ThemeMode.dark);
      expect(p.primaryBackground.computeLuminance(), lessThan(0.2));
      await p.setThemeMode(ThemeMode.light);
      expect(p.primaryBackground.computeLuminance(), greaterThan(0.7));
    });
  });

  group('an existing install does not lose its theme', () {
    test('reads the four tills\' unprefixed keys and writes them forward',
        () async {
      SharedPreferences.setMockInitialValues({
        'theme_key': 'ocean_view',
        'theme_hue': 190.0,
        'theme_intensity': 0.42,
        'theme_primary_argb': 0xFF2D3748,
        'theme_secondary_argb': 0xFF4A5568,
        'theme_accent_argb': 0xFF718096,
      });

      final p = ThemeProvider();
      await p.loadFromPrefs();

      expect(p.currentTheme, 'ocean_view');
      expect(p.hue, 190.0);
      expect(p.intensity, 0.42);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('theye_theme_primary_argb'), 0xFF2D3748);
      // Never deleted: the legacy keys are what makes a rollback survivable.
      expect(prefs.getInt('theme_primary_argb'), 0xFF2D3748);
    });

    test('reads car sales\' _v2 keys', () async {
      SharedPreferences.setMockInitialValues({
        'theye_theme_key_v2': 'modern_glass',
        'theye_theme_primary_argb_v2': 0xFF1C1C1C,
        'theye_theme_secondary_argb_v2': 0xFF2A2A2A,
        'theye_theme_accent_argb_v2': 0xFF3A3A3A,
      });

      final p = ThemeProvider();
      await p.loadFromPrefs();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('theye_theme_primary_argb'), 0xFF1C1C1C);
    });

    test('does not trample a theme already saved under the current keys',
        () async {
      SharedPreferences.setMockInitialValues({
        'theye_theme_primary_argb': 0xFF111111,
        'theye_theme_secondary_argb': 0xFF222222,
        'theye_theme_accent_argb': 0xFF333333,
        'theme_primary_argb': 0xFF999999,
      });

      final p = ThemeProvider();
      await p.loadFromPrefs();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('theye_theme_primary_argb'), 0xFF111111);
    });

    test('scans once, not on every launch', () async {
      SharedPreferences.setMockInitialValues({
        'theme_primary_argb': 0xFF2D3748,
        'theme_secondary_argb': 0xFF4A5568,
        'theme_accent_argb': 0xFF718096,
      });

      await (ThemeProvider()..loadFromPrefs()).loadFromPrefs();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('theye_theme_migrated_v1'), isTrue);
    });

    test('an install that predates light mode still gets a light page',
        () async {
      SharedPreferences.setMockInitialValues({
        'theye_theme_key': 'frosted_blue',
        'theye_theme_primary_argb': 0xFF2A2A2A,
        'theye_theme_secondary_argb': 0xFF3A3A3A,
        'theye_theme_accent_argb': 0xFF4A4A4A,
      });

      final p = ThemeProvider();
      await p.loadFromPrefs();
      await p.setThemeMode(ThemeMode.light);

      // Not left painted the default grey because no light colours were stored.
      expect(p.primaryBackground.computeLuminance(), greaterThan(0.7));
    });
  });
}
