import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';
import '../screens/root_gate.dart';
import '../screens/home_screen.dart';
import '../services/auth_service.dart';
import '../services/session_timeout_service.dart';
import 'company_logo.dart';

class DesktopFrame extends StatelessWidget {
  final Widget child;
  final String? title;

  const DesktopFrame({super.key, required this.child, this.title});

  @override
  Widget build(BuildContext context) {
    // Check if running on desktop platform (Windows, Linux, or macOS)
    final isDesktop = Platform.isWindows || Platform.isLinux || Platform.isMacOS;
    
    if (!isDesktop) {
      return child;
    }

    final ColorScheme colors = Theme.of(context).colorScheme;
    final Color bg = colors.surface;
    final Color border = colors.outlineVariant.withOpacity(0.4);
    final TextStyle titleStyle = Theme.of(context)
        .textTheme
        .titleSmall!
        .copyWith(color: colors.onSurface, fontWeight: FontWeight.w600);

    // On macOS, buttons are typically on the left, on Windows/Linux they're on the right
    final isMacOS = Platform.isMacOS;

    return Container(
      decoration: BoxDecoration(border: Border.all(color: border, width: 1)),
      child: Column(
        children: [
          Container(
            color: bg,
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                // macOS puts window buttons on the left.
                if (isMacOS) const WindowButtons(),
                // The logo sits outside [DragToMoveArea] so its tap registers —
                // a drag area swallows clicks.
                Padding(
                  padding: EdgeInsets.only(left: isMacOS ? 4.0 : 8.0),
                  child: _TitleBarLogo(
                    title: title,
                    titleStyle: titleStyle,
                    colorScheme: colors,
                  ),
                ),
                // The rest of the bar drags the window, and double-click
                // maximises, which is what people expect of a title bar.
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onDoubleTap: _toggleMaximize,
                    child: const DragToMoveArea(child: SizedBox.expand()),
                  ),
                ),
                if (!isMacOS) const WindowButtons(),
              ],
            ),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }
}

Future<void> _toggleMaximize() async {
  if (await windowManager.isMaximized()) {
    await windowManager.unmaximize();
  } else {
    await windowManager.maximize();
  }
}

/// Company logo in the custom title bar: goes to Dashboard (home tab) when
/// logged in. Falls back to the company name when no logo has been uploaded.
class _TitleBarLogo extends StatelessWidget {
  final String? title;
  final TextStyle titleStyle;
  final ColorScheme colorScheme;

  const _TitleBarLogo({
    required this.title,
    required this.titleStyle,
    required this.colorScheme,
  });

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () async {
            final user = await AuthService().getCurrentUser();
            // Title bar sits outside the Navigator subtree; use MaterialApp's key.
            final nav = SessionTimeoutService.navigatorKey.currentState;
            if (nav == null) return;
            if (user != null && user.isNotEmpty) {
              nav.pushAndRemoveUntil<void>(
                MaterialPageRoute<void>(
                  builder: (_) => const HomeScreen(),
                ),
                (route) => false,
              );
            } else {
              nav.pushAndRemoveUntil<void>(
                MaterialPageRoute<void>(
                  builder: (_) => const RootGate(),
                ),
                (route) => false,
              );
            }
          },
          borderRadius: BorderRadius.circular(6),
          hoverColor: colorScheme.onSurface.withOpacity(0.08),
          splashColor: colorScheme.onSurface.withOpacity(0.12),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            // A Row lays non-flex children out with unbounded width, so a very
            // wide logo (or a long company name) would overflow the bar. Cap it.
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 240),
              child: CompanyLogo(
                height: 24,
                placeholder: title != null
                    ? Text(title!, style: titleStyle, overflow: TextOverflow.ellipsis)
                    : const SizedBox.shrink(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Minimise / maximise / close, styled to match the POS and produce products:
/// small tertiary-tint glyphs rather than the chunky stock window buttons.
///
/// Deliberately no [Tooltip]: [DesktopFrame] is installed as `MaterialApp`'s
/// builder, so it sits *above* the Navigator and there is no [Overlay] for a
/// tooltip to render into — one would throw on every frame. [Semantics] gives
/// screen readers the label instead.
class WindowButtons extends StatelessWidget {
  const WindowButtons({super.key});

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final Color icon = colors.onSurface.withOpacity(0.7);

    Widget button(
      IconData glyph,
      String label,
      Future<void> Function() action, {
      bool danger = false,
    }) {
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
                  : colors.onSurface.withOpacity(0.08),
              splashColor: danger
                  ? Colors.red
                  : colors.onSurface.withOpacity(0.12),
              child: Icon(glyph, size: 16, color: icon),
            ),
          ),
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        button(Icons.remove, 'Minimise', windowManager.minimize),
        button(Icons.crop_square, 'Maximise', _toggleMaximize),
        button(Icons.close, 'Close', windowManager.close, danger: true),
      ],
    );
  }
}


