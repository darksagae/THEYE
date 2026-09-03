import 'dart:io' show Platform;

import 'package:bitsdojo_window/bitsdojo_window.dart';

import 'company_config.dart';

/// Native window / header-bar title from the company name entered in setup.
String desktopWindowTitle() {
  final name = CompanyConfig.instance.profile.companyName.trim();
  return name.isEmpty ? 'THEYE Car Sales System' : name;
}

void applyDesktopWindowTitle() {
  try {
    if (!(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) return;
    appWindow.title = desktopWindowTitle();
  } catch (_) {
    // Widget tests and platforms without a native window skip this.
  }
}
