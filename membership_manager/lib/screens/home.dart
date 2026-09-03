import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:theye_pos/theye_pos.dart';

import '../db/membership_manager_database.dart';
import 'front_desk_screen.dart';
import 'members_screen.dart';
import 'renewals_screen.dart';
import 'retention_screen.dart';

class MembershipHome extends StatelessWidget {
  const MembershipHome({super.key});

  @override
  Widget build(BuildContext context) {
    final db = MembershipDatabase.instance;

    return PosShell(
      subtitle: 'Membership Management',
      // So signing out can close the shift, not just forget who it was.
      database: () => db.db,
      tabs: [
        (
          label: 'Front Desk',
          icon: FontAwesomeIcons.doorOpen,
          screen: const FrontDeskScreen(),
          managerOnly: false,
        ),
        (
          label: 'Members',
          icon: FontAwesomeIcons.idCard,
          screen: const MembersScreen(),
          managerOnly: false,
        ),
        (
          label: 'Renewals',
          icon: FontAwesomeIcons.bell,
          screen: const RenewalsScreen(),
          managerOnly: false,
        ),
        (
          label: 'Retention',
          icon: FontAwesomeIcons.heartPulse,
          screen: const RetentionScreen(),
          managerOnly: true,
        ),
        (
          label: 'Staff',
          icon: FontAwesomeIcons.users,
          screen: PosStaffScreen(
            database: () => db.db,
            productSalt: MembershipDatabase.productSalt,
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
        // The shell has already closed the shift and cleared the session.
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => PosLoginScreen(
              database: () => db.db,
              productSalt: MembershipDatabase.productSalt,
              subtitle: 'Membership Management',
              onSignedIn: (_) => const MembershipHome(),
            ),
          ),
        );
      },
    );
  }
}
