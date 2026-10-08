import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:theye_pos/theye_pos.dart';

import '../db/forex_terminal_database.dart';
import '../trading/desk.dart';
import 'account_screen.dart';
import 'journal_screen.dart';
import 'positions_screen.dart';
import 'risk_screen.dart';
import 'strategies_screen.dart';
import 'terminal_screen.dart';

class ForexHome extends StatelessWidget {
  const ForexHome({super.key});

  @override
  Widget build(BuildContext context) {
    final db = ForexDatabase.instance;

    return PosShell(
      subtitle: 'Forex Terminal',
      // The same keys the rest of the estate uses, so somebody who learns
      // F8-is-the-selling-screen at a counter finds it here too. Tally's
      // assignments are the muscle memory that already exists: F8 is where
      // the money is made, F12 configure, F7 the audit trail, Alt+F10 the
      // books. The rest count up from F2.
      sectionKeys: const {
        'Terminal': SingleActivator(LogicalKeyboardKey.f8),
        'Strategies': SingleActivator(LogicalKeyboardKey.f5),
        'Positions': SingleActivator(LogicalKeyboardKey.f9),
        'Journal': SingleActivator(LogicalKeyboardKey.f4),
        'Account': SingleActivator(LogicalKeyboardKey.f3),
        'Risk': SingleActivator(LogicalKeyboardKey.f6),
        'Books': SingleActivator(LogicalKeyboardKey.f10, alt: true),
        'Audit': SingleActivator(LogicalKeyboardKey.f7),
        'Settings': SingleActivator(LogicalKeyboardKey.f12),
      },
      // So signing out can close the shift, not just forget who it was.
      database: () => db.db,
      tabs: [
        (
          label: 'Terminal',
          icon: FontAwesomeIcons.chartLine,
          screen: const TerminalScreen(),
          managerOnly: false,
        ),
        // Not manager only: running a strategy is placing orders, which a
        // trader may do. The limits it runs inside are the manager's, under
        // Risk, and every order it sends is checked against them.
        (
          label: 'Strategies',
          icon: FontAwesomeIcons.robot,
          screen: const StrategiesScreen(),
          managerOnly: false,
        ),
        (
          label: 'Positions',
          icon: FontAwesomeIcons.layerGroup,
          screen: const PositionsScreen(),
          managerOnly: false,
        ),
        (
          label: 'Journal',
          icon: FontAwesomeIcons.bookBookmark,
          screen: const JournalScreen(),
          managerOnly: false,
        ),
        (
          label: 'Account',
          icon: FontAwesomeIcons.wallet,
          screen: const AccountScreen(),
          managerOnly: false,
        ),
        // Manager only, and that is the point: the limits are what stop a
        // trader from trading past them, so a trader must not be able to
        // raise their own.
        (
          label: 'Risk',
          icon: FontAwesomeIcons.shieldHalved,
          screen: const RiskScreen(),
          managerOnly: true,
        ),
        (
          label: 'Staff',
          icon: FontAwesomeIcons.users,
          screen: PosStaffScreen(
            database: () => db.db,
            productSalt: ForexDatabase.productSalt,
          ),
          managerOnly: true,
        ),
        (
          label: 'Books',
          icon: FontAwesomeIcons.bookOpen,
          screen: const PosBooksScreen(),
          managerOnly: true,
        ),
        (
          label: 'Settings',
          icon: FontAwesomeIcons.gear,
          screen: PosSettingsScreen(database: () => db.db),
          managerOnly: true,
        ),
        (
          label: 'Audit',
          icon: FontAwesomeIcons.clockRotateLeft,
          screen: PosAuditScreen(database: () => db.db),
          managerOnly: true,
        ),
      ],
      onLogout: () {
        // Put the socket down on the way out. A terminal left connected under
        // a signed-out session is an open line to somebody's money.
        if (TradingDesk.isConfigured) {
          TradingDesk.instance.disconnect().ignore();
        }
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => PosLoginScreen(
              database: () => db.db,
              productSalt: ForexDatabase.productSalt,
              subtitle: 'Forex Terminal',
              fallbackIcon: Icons.candlestick_chart_rounded,
              onSignedIn: (_) => const ForexHome(),
            ),
          ),
        );
      },
    );
  }
}
