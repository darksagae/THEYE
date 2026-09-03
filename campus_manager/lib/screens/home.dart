import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:theye_pos/theye_pos.dart';

import '../db/campus_manager_database.dart';
import 'enrolment_screen.dart';
import 'fees_desk_screen.dart';
import 'programmes_screen.dart';
import 'regulations_screen.dart';
import 'results_screen.dart';
import 'students_screen.dart';
import 'transcripts_screen.dart';

/// Campus Management's destinations.
///
/// Same pattern as every other THEYE product: adding a screen is one file plus
/// one entry here. The sidebar, role filtering and shell come from [PosShell].
class CampusHome extends StatelessWidget {
  const CampusHome({super.key});

  @override
  Widget build(BuildContext context) {
    final db = CampusDatabase.instance;

    return PosShell(
      subtitle: 'Campus Management',
      // So signing out can close the shift, not just forget who it was.
      database: () => db.db,
      tabs: [
        (
          label: 'Fees Desk',
          icon: FontAwesomeIcons.cashRegister,
          screen: const FeesDeskScreen(),
          managerOnly: false,
        ),
        (
          label: 'Students',
          icon: FontAwesomeIcons.userGraduate,
          screen: const StudentsScreen(),
          managerOnly: false,
        ),
        (
          label: 'Enrolment',
          icon: FontAwesomeIcons.listCheck,
          screen: const EnrolmentScreen(),
          managerOnly: false,
        ),
        (
          label: 'Results',
          icon: FontAwesomeIcons.penToSquare,
          screen: const ResultsScreen(),
          managerOnly: false,
        ),
        (
          label: 'Transcripts',
          icon: FontAwesomeIcons.fileLines,
          screen: const TranscriptsScreen(),
          managerOnly: false,
        ),
        (
          label: 'Programmes',
          icon: FontAwesomeIcons.building,
          screen: const ProgrammesScreen(),
          managerOnly: true,
        ),
        (
          label: 'Regulations',
          icon: FontAwesomeIcons.scaleBalanced,
          screen: const RegulationsScreen(),
          managerOnly: true,
        ),
        (
          label: 'Staff',
          icon: FontAwesomeIcons.users,
          screen: PosStaffScreen(
            database: () => db.db,
            productSalt: CampusDatabase.productSalt,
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
              productSalt: CampusDatabase.productSalt,
              subtitle: 'Campus Management',
              onSignedIn: (_) => const CampusHome(),
            ),
          ),
        );
      },
    );
  }
}
