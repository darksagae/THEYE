import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The keyboard layer, modelled on Tally's.
///
/// Tally is worth copying here because it is the same job: an operator doing
/// hundreds of repetitive money entries a day, who should never have to reach
/// for the mouse. Five rules carry over, in order of importance:
///
///  1. A function key means the same thing on every screen. F-keys pick a
///     section the way Tally's voucher keys pick a voucher type, and where
///     Tally already has a meaning we keep it: F5 is money out (Payment ->
///     Expenses), F6 is money in (Receipt -> Loans & Credit), F8 is Sales
///     (-> POS Terminal), F9 is Purchase (-> Inventory), F12 is Configure
///     (-> Settings), F1 is Help.
///  2. Alt+<letter> acts on what is on screen right now, using a mnemonic
///     letter — Alt+C create, Alt+D delete, Alt+E export, Alt+X cancel.
///     Ctrl+<letter> is global and works from anywhere.
///  3. Esc always steps back one level and never destroys anything.
///  4. Alt+G is Go To: type a few letters of any section from anywhere.
///  5. Every key that is live right now is printed in the button bar down the
///     right edge. Nothing is hidden in a menu, so the shortcut list is learnt
///     by using the app rather than by reading a manual — this is the part of
///     Tally that actually makes the shortcuts stick.
///
/// Rule 5 is why keys live in this file as data rather than as scattered
/// `CallbackShortcuts` maps: one [PosAction] both binds the key and draws the
/// button bar row, so the two can never drift apart.

/// A key binding plus the label the button bar prints next to it.
///
/// A null [onInvoke] means "this key exists on this screen but is not
/// available right now" — Tally greys those out rather than hiding them, so
/// the bar does not jump around as state changes.
@immutable
class PosAction {
  final SingleActivator activator;
  final String label;
  final FutureOr<void> Function()? onInvoke;

  const PosAction({
    required this.activator,
    required this.label,
    this.onInvoke,
  });

  bool get enabled => onInvoke != null;

  String get keyLabel => describeActivator(activator);
}

enum ShortcutRunResult { started, disabled, busy }

/// Executes shortcut callbacks once at a time.
///
/// Key-repeat events are filtered by the shell, while this gate covers a
/// second press arriving before an asynchronous operation (notably checkout)
/// has completed.
class ShortcutRunner {
  final Set<SingleActivator> _running = {};

  ShortcutRunResult run(
    PosAction action, {
    void Function(Object? error, StackTrace stackTrace)? onError,
  }) {
    final callback = action.onInvoke;
    if (callback == null) return ShortcutRunResult.disabled;
    if (!_running.add(action.activator)) return ShortcutRunResult.busy;

    Future<void>.sync(callback)
        .onError((error, stackTrace) {
          onError?.call(error, stackTrace);
        })
        .whenComplete(() => _running.remove(action.activator));
    return ShortcutRunResult.started;
  }

  bool isRunning(SingleActivator activator) => _running.contains(activator);
}

/// One navigable section of the app: a sidebar entry, a function key, and the
/// words the Go To palette will match against.
@immutable
class PosSection {
  final String title;
  final IconData icon;
  final Widget screen;
  final SingleActivator activator;

  /// Extra words Go To should match — the operator thinks "bill" or "till",
  /// not "POS Terminal".
  final List<String> aliases;

  const PosSection({
    required this.title,
    required this.icon,
    required this.screen,
    required this.activator,
    this.aliases = const [],
  });

  String get keyLabel => describeActivator(activator);

  /// Loose substring match over the title, the aliases and the key name, so
  /// "f8", "sale" and "till" all reach the POS Terminal.
  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    if (title.toLowerCase().contains(q)) return true;
    if (keyLabel.toLowerCase().replaceAll('+', '').contains(q)) return true;
    return aliases.any((a) => a.contains(q));
  }
}

/// Keys whose own `keyLabel` is too long or too odd to print on a button bar.
/// Not const: `LogicalKeyboardKey` overrides `==`, so it cannot key a const map.
final Map<LogicalKeyboardKey, String> _namedKeys = {
  LogicalKeyboardKey.escape: 'Esc',
  LogicalKeyboardKey.enter: 'Enter',
  LogicalKeyboardKey.numpadEnter: 'Enter',
  LogicalKeyboardKey.delete: 'Del',
  LogicalKeyboardKey.backspace: 'Bksp',
  LogicalKeyboardKey.arrowUp: 'Up',
  LogicalKeyboardKey.arrowDown: 'Down',
  LogicalKeyboardKey.arrowLeft: 'Left',
  LogicalKeyboardKey.arrowRight: 'Right',
  LogicalKeyboardKey.tab: 'Tab',
  LogicalKeyboardKey.space: 'Space',
};

/// 'F8', 'Alt+G', 'Ctrl+Shift+P' — the form Tally prints on its button bar.
String describeActivator(SingleActivator a) => [
  if (a.control) 'Ctrl',
  if (a.alt) 'Alt',
  if (a.shift) 'Shift',
  _namedKeys[a.trigger] ?? a.trigger.keyLabel,
].join('+');

/// Where the screen currently on show publishes its contextual keys, so the
/// home screen can both bind them and print them in the button bar.
///
/// A singleton to match [Session] and [PosConfig] elsewhere in this app, and
/// because exactly one screen is visible at a time.
class ShortcutBus extends ChangeNotifier {
  ShortcutBus._();
  static final ShortcutBus instance = ShortcutBus._();

  Object? _owner;
  List<PosAction> _actions = const [];
  bool _notifyQueued = false;

  List<PosAction> get actions => _actions;

  PosAction? actionFor(SingleActivator activator) {
    for (final action in _actions) {
      if (action.activator == activator) return action;
    }
    return null;
  }

  /// Screens call this through [ScreenShortcuts] on every rebuild, so the
  /// callbacks always close over fresh state. Only a change in the *shape* of
  /// the list — which keys, which labels, which are enabled — redraws the bar.
  void publish(Object owner, List<PosAction> actions) {
    final changed = _owner != owner || !_sameShape(_actions, actions);
    _owner = owner;
    _actions = actions;
    if (changed) _notifySoon();
  }

  /// Run whatever is bound to [activator] *right now*.
  ///
  /// The shell binds the key set once and dispatches through here rather than
  /// holding on to the callbacks: a screen republishes fresh closures on every
  /// rebuild, and only a change in shape redraws the shell, so a snapshotted
  /// callback could be several rebuilds out of date by the time it is pressed.
  void invoke(SingleActivator activator) {
    actionFor(activator)?.onInvoke?.call();
  }

  void withdraw(Object owner) {
    if (_owner != owner) return;
    _owner = null;
    _actions = const [];
    _notifySoon();
  }

  /// Publishing happens inside build and dispose, so the notification has to
  /// wait for the frame to finish or listeners would setState mid-build.
  void _notifySoon() {
    if (_notifyQueued) return;
    _notifyQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _notifyQueued = false;
      notifyListeners();
    });
  }

  static bool _sameShape(List<PosAction> a, List<PosAction> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].label != b[i].label ||
          a[i].enabled != b[i].enabled ||
          a[i].keyLabel != b[i].keyLabel) {
        return false;
      }
    }
    return true;
  }
}

/// Wrap a screen's body in this to declare its Alt-keys. The home screen binds
/// them and lists them in the button bar for as long as the screen is on show.
///
///     ScreenShortcuts(
///       actions: [
///         PosAction(activator: kNewItem, label: 'Create', onInvoke: _add),
///       ],
///       child: GlassScreen(...),
///     )
class ScreenShortcuts extends StatefulWidget {
  final List<PosAction> actions;
  final Widget child;

  const ScreenShortcuts({
    super.key,
    required this.actions,
    required this.child,
  });

  @override
  State<ScreenShortcuts> createState() => _ScreenShortcutsState();
}

class _ScreenShortcutsState extends State<ScreenShortcuts> {
  @override
  void dispose() {
    ShortcutBus.instance.withdraw(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ShortcutBus.instance.publish(this, widget.actions);
    return widget.child;
  }
}

// ---------------------------------------------------------------------------
// The fixed keys. Sections own their own F-key; these are the ones a screen or
// the shell reuses, kept here so no two screens spell the same idea
// differently. Alt+<letter> is mnemonic and screen-local; Ctrl+<letter> is
// global; Tally's own letter is used wherever Tally has one.
// ---------------------------------------------------------------------------

/// Help — Tally's F1.
const kHelpKey = SingleActivator(LogicalKeyboardKey.f1);

/// Go To: jump to any section from anywhere — Tally's Alt+G.
const kGoToKey = SingleActivator(LogicalKeyboardKey.keyG, alt: true);

/// Back one level, never destructive — Tally's Esc.
const kBackKey = SingleActivator(LogicalKeyboardKey.escape);

/// Quit the current context; here, end the shift — Tally's Ctrl+Q.
const kQuitKey = SingleActivator(LogicalKeyboardKey.keyQ, control: true);

/// Accept and save the whole entry without tabbing to the end — Tally's Ctrl+A.
/// On the terminal this is "complete the sale".
const kAcceptKey = SingleActivator(LogicalKeyboardKey.keyA, control: true);

/// Create a new master (product, expense, loan) — Tally's Alt+C.
const kCreateKey = SingleActivator(LogicalKeyboardKey.keyC, alt: true);

/// Delete the highlighted row — Tally's Alt+D.
const kDeleteKey = SingleActivator(LogicalKeyboardKey.keyD, alt: true);

/// Export the report on show — Tally's Alt+E.
const kExportKey = SingleActivator(LogicalKeyboardKey.keyE, alt: true);

/// Print / reprint — TallyPrime's Ctrl+P.
const kPrintKey = SingleActivator(LogicalKeyboardKey.keyP, control: true);

/// Abandon the entry in progress — Tally's Alt+X (cancel voucher).
const kCancelKey = SingleActivator(LogicalKeyboardKey.keyX, alt: true);

/// Jump the cursor into the search box. Tally filters with Alt+F12; Ctrl+F is
/// what everyone else's muscle memory expects, so both are bound.
const kFindKey = SingleActivator(LogicalKeyboardKey.keyF, control: true);
const kFindAltKey = SingleActivator(LogicalKeyboardKey.f12, alt: true);

/// Reload the current report — Tally's Ctrl+R on a report.
const kRefreshKey = SingleActivator(LogicalKeyboardKey.keyR, control: true);

/// Change the date / period a report covers — Tally's F2.
const kPeriodKey = SingleActivator(LogicalKeyboardKey.f2);

/// Show or hide the button bar itself, for narrow screens.
const kToggleBarKey = SingleActivator(LogicalKeyboardKey.keyB, control: true);
