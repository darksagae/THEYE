import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../theme/glass_liquid_theme.dart';

/// Minimise / maximise / close for the custom title bar.
///
/// `main()` starts the window with [TitleBarStyle.hidden], so the OS draws no
/// title bar and these are the only way to move or close the window. Install
/// [WindowChrome] as `MaterialApp`'s `builder` so they are present on every
/// screen — previously the buttons were built inline by the login screen, so
/// they vanished the moment you signed in.
class WindowButtons extends StatelessWidget {
  const WindowButtons({super.key});

  @override
  Widget build(BuildContext context) {
    Widget button(
      IconData icon,
      String label,
      Future<void> Function() action, {
      bool danger = false,
    }) {
      // Deliberately no Tooltip: WindowChrome is installed as MaterialApp's
      // builder, so it sits above the Navigator and there is no Overlay for a
      // tooltip to render into. Semantics carries the label instead.
      return Semantics(
        label: label,
        button: true,
        child: SizedBox(
          width: 38,
          height: 28,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () => action(),
              hoverColor: danger
                  ? Colors.red.withOpacity(0.85)
                  : Colors.white.withOpacity(0.12),
              splashColor:
                  danger ? Colors.red : Colors.white.withOpacity(0.18),
              child: Icon(icon, size: 16, color: GlassLiquidTheme.textTertiary),
            ),
          ),
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        button(Icons.remove, 'Minimise', windowManager.minimize),
        button(Icons.crop_square, 'Maximise', toggleMaximize),
        button(Icons.close, 'Close', windowManager.close, danger: true),
      ],
    );
  }
}

Future<void> toggleMaximize() async {
  if (await windowManager.isMaximized()) {
    await windowManager.unmaximize();
  } else {
    await windowManager.maximize();
  }
}

/// Wraps the whole app in a draggable title bar carrying [WindowButtons].
///
/// Pass as `MaterialApp(builder: (context, child) => WindowChrome(child: child))`.
/// On non-desktop platforms it returns the child untouched.
class WindowChrome extends StatelessWidget {
  const WindowChrome({super.key, required this.child});

  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final content = child ?? const SizedBox.shrink();
    if (!(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      return content;
    }

    return Column(
      children: [
        Container(
          height: 32,
          color: GlassLiquidTheme.glassPrimary,
          child: Row(
            children: [
              // The bar drags the window; double-click maximises, as a real
              // title bar would.
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onDoubleTap: toggleMaximize,
                  child: const DragToMoveArea(child: SizedBox.expand()),
                ),
              ),
              const WindowButtons(),
            ],
          ),
        ),
        Expanded(child: content),
      ],
    );
  }
}
