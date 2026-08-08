import 'package:flutter/material.dart';

import 'config/app_branding.dart';
import 'screens/login_screen.dart';
import 'theme/leon_theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppBranding.load();
  runApp(const ControlCenterApp());
}

class ControlCenterApp extends StatelessWidget {
  const ControlCenterApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '${AppBranding.companyName} Control',
      debugShowCheckedModeBanner: false,
      theme: buildLeonTheme(),
      home: const LoginScreen(),
    );
  }
}
