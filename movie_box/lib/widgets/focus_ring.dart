import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:theye_ui/theye_ui.dart';

/// Makes one thing focusable, visibly focused, and activatable from a remote.
///
/// This is the single most important widget in the app and the one with no
/// precedent anywhere else in this repo, because every other THEYE product is
/// driven by a mouse or a touchscreen on a counter.
///
/// A television has neither. The viewer holds a remote with four arrows and an
/// OK button, sitting three metres away. That imposes three requirements that
/// desktop UI never has to think about:
///
///  1. **Something must always be focused**, or the first arrow press goes
///     nowhere and the app looks dead. Hence [autofocus] on each screen's
///     natural entry point.
///  2. **Focus must be obvious across a room.** A 1px outline that reads fine
///     on a laptop is invisible on a TV, so focus here is a 3px accent border,
///     a scale-up and a glow — three redundant signals, which also keeps it
///     legible to a colour-blind viewer.
///  3. **A focused item off-screen must scroll into view**, or arrowing along a
///     rail walks focus into empty space and the viewer loses the cursor.
///
/// [FocusableActionDetector] handles the remote's OK button for free: Android
/// TV's DPAD_CENTER, Enter and Space all arrive as [ActivateIntent].
class FocusRing extends StatefulWidget {
  const FocusRing({
    super.key,
    required this.child,
    this.onPressed,
    this.autofocus = false,
    this.focusNode,
    this.borderRadius = 12,
    this.scaleOnFocus = 1.06,
    this.semanticLabel,
  });

  final Widget child;
  final VoidCallback? onPressed;
  final bool autofocus;
  final FocusNode? focusNode;
  final double borderRadius;

  /// Slight, on purpose. Cards enlarging dramatically shove their neighbours
  /// around and make a rail feel unstable while arrowing along it.
  final double scaleOnFocus;

  final String? semanticLabel;

  @override
  State<FocusRing> createState() => _FocusRingState();
}

class _FocusRingState extends State<FocusRing> {
  bool _focused = false;

  void _onFocusChange(bool focused) {
    if (focused == _focused) return;
    setState(() => _focused = focused);

    if (focused) {
      // Bring the newly focused card into view. Deferred to after this frame:
      // called during the focus change the render object may not have been
      // laid out yet, and ensureVisible on an unlaid-out box does nothing.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = context;
        if (!ctx.mounted) return;
        Scrollable.ensureVisible(
          ctx,
          alignment: 0.5,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = GlassLiquidTheme.accentBlue;

    return FocusableActionDetector(
      autofocus: widget.autofocus,
      focusNode: widget.focusNode,
      onFocusChange: _onFocusChange,
      mouseCursor: widget.onPressed == null
          ? MouseCursor.defer
          : SystemMouseCursors.click,
      shortcuts: const {
        // Space is not bound to ActivateIntent by default outside buttons, and
        // some TV remotes send it.
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
      },
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onPressed?.call();
            return null;
          },
        ),
      },
      child: Semantics(
        label: widget.semanticLabel,
        button: widget.onPressed != null,
        child: GestureDetector(
          onTap: widget.onPressed,
          child: AnimatedScale(
            scale: _focused ? widget.scaleOnFocus : 1.0,
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOut,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(widget.borderRadius),
                border: Border.all(
                  color: _focused ? accent : Colors.transparent,
                  width: 3,
                ),
                boxShadow: _focused
                    ? [
                        BoxShadow(
                          color: accent.withValues(alpha: 0.45),
                          blurRadius: 18,
                          spreadRadius: 1,
                        ),
                      ]
                    : null,
              ),
              child: ClipRRect(
                // Inset by the border so the child does not bleed over it.
                borderRadius: BorderRadius.circular(widget.borderRadius - 3),
                child: widget.child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
