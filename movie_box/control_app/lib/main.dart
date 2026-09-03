import 'package:flutter/material.dart';

import 'config/control_config.dart';
import 'screens/upload_screen.dart';

/// Movie Box Control.
///
/// The write half of Movie Box, and the only half that holds a credential.
/// Films are prepared here — converted to h.264 mp4 where they are not already
/// — and published to the operator's own Internet Archive account. The player
/// apps on Windows, Linux and the television then find them by searching a
/// public tag, which needs no key at all.
///
/// It is not like the other twelve control apps. Those read a cloud replica
/// through the THEYE portal; this one writes to archive.org, so it shares
/// their name and shape and almost none of their plumbing.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ControlConfig.instance.load();
  runApp(const MovieBoxControlApp());
}

class MovieBoxControlApp extends StatelessWidget {
  const MovieBoxControlApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Movie Box Control',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFE11D48),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const UploadScreen(),
    );
  }
}
