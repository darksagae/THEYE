import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:theye_pos/theye_pos.dart';

import '../db/secondary_manager_database.dart';
import 'attendance_screen.dart';
import 'curriculum_screen.dart';
import 'fee_desk_screen.dart';
import 'marks_screen.dart';
import 'results_screen.dart';
import 'staff_screen.dart';
import 'students_screen.dart';
import 'timetable_screen.dart';

/// Secondary Management's destinations.
///
/// Same pattern as every other THEYE product: adding a screen is one file plus
/// one entry here. The sidebar, role filtering and shell come from [PosShell].
class SecondaryHome extends StatelessWidget {
  const SecondaryHome({super.key});

  @override
  Widget build(BuildContext context) {
    final db = SecondaryDatabase.instance;

    return PosShell(
      subtitle: 'Secondary Management',
      tabs: [
        (
          label: 'Fee Desk',
          icon: FontAwesomeIcons.cashRegister,
          screen: const FeeDeskScreen(),
          managerOnly: false,
        ),
        (
          label: 'Students',
          icon: FontAwesomeIcons.userGraduate,
          screen: const StudentsScreen(),
          managerOnly: false,
        ),
        (
          label: 'Attendance',
          icon: FontAwesomeIcons.clipboardCheck,
          screen: const AttendanceScreen(),
          managerOnly: false,
        ),
        (
          label: 'Marks',
          icon: FontAwesomeIcons.penToSquare,
          screen: const MarksScreen(),
          managerOnly: false,
        ),
        (
          label: 'Results',
          icon: FontAwesomeIcons.fileLines,
          screen: const ResultsScreen(),
          managerOnly: false,
        ),
        (
          label: 'Timetable',
          icon: FontAwesomeIcons.tableCells,
          screen: const TimetableScreen(),
          managerOnly: false,
        ),
        (
          label: 'Teachers',
          icon: FontAwesomeIcons.chalkboardUser,
          screen: const TeachersScreen(),
          managerOnly: false,
        ),
        (
          label: 'Curriculum',
          icon: FontAwesomeIcons.bookOpen,
          screen: const CurriculumScreen(),
          managerOnly: true,
        ),
        (
          label: 'Staff',
          icon: FontAwesomeIcons.users,
          screen: PosStaffScreen(
            database: () => db.db,
            productSalt: SecondaryDatabase.productSalt,
          ),
          managerOnly: true,
        ),
        (
          label: 'Books',
          icon: FontAwesomeIcons.bookOpenReader,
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
        Session.instance.clear();
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => PosLoginScreen(
              database: () => db.db,
              productSalt: SecondaryDatabase.productSalt,
              subtitle: 'Secondary Management',
              onSignedIn: (_) => const SecondaryHome(),
            ),
          ),
        );
      },
    );
  }
}
