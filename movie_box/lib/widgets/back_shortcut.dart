import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:theye_ui/theme.dart';

import 'focus_ring.dart';

/// Gives a pushed screen a way out, on all four platforms.
///
/// Movie Box's screens are pushed routes with no app bar — the ten-foot layout
/// has no room for one — and until this existed none of them could be left.
/// On Android TV that was survivable because the remote's Back button pops the
/// route through the platform. On Windows and Linux, where there is a mouse and
/// no system back, opening Settings was a dead end until the app was killed.
///
/// So both routes out are wired up here:
///
///  * **Escape**, and the browser/remote Back key, via [CallbackShortcuts].
///    Key events bubble up the focus tree, so the shortcut fires from whatever
///    card or field is focused below. On a screen where nothing is focusable
///    the wrapper takes focus itself — but only after the first frame, and
///    only if nothing else claimed it, so it never beats the hero banner's
///    Play button or a rail's first poster to it.
///  * **[BackChip]**, a visible control for the header, since a keyboard-only
///    escape hatch is not one a mouse user will find.
class BackShortcut extends StatelessWidget {
  const BackShortcut({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    void pop() => Navigator.of(context).maybePop();

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): pop,
        const SingleActivator(LogicalKeyboardKey.goBack): pop,
      },
      // A scope rather than a plain Focus, and this is the whole subtlety.
      //
      // CallbackShortcuts listens on an ancestor node that cannot itself take
      // focus, so it only ever sees keys that bubble up from something focused
      // below it — and Settings, for one, has nothing that autofocuses. A
      // scope fills that gap without causing a worse one: a FocusScope that
      // autofocuses holds focus only until a descendant claims it, so the hero
      // banner's Play button and a rail's first poster still win. A plain
      // `Focus(autofocus: true)` here does not — it is resolved before the
      // descendants' autofocus and simply keeps it, which leaves the first
      // arrow press on a television going nowhere.
      child: FocusScope(autofocus: true, child: child),
    );
  }
}

/// The visible half of [BackShortcut]. Built on [FocusRing] like every other
/// control here, so a remote can reach it and it shows the same focus state.
class BackChip extends StatelessWidget {
  const BackChip({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: FocusRing(
        onPressed: () => Navigator.of(context).maybePop(),
        semanticLabel: 'Back',
        borderRadius: 999,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(
            Icons.arrow_back_rounded,
            size: 20,
            color: GlassLiquidTheme.textPrimary,
          ),
        ),
      ),
    );
  }
}
