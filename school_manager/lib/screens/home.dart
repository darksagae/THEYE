import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:theye_pos/theye_pos.dart';

import '../db/school_manager_database.dart';
import 'attendance_screen.dart';
import 'fee_desk_screen.dart';
import 'gradebook_screen.dart';
import 'institution_settings.dart';
import 'students_screen.dart';
import 'timetable_screen.dart';

/// School Management's destinations.
///
/// Same pattern as every other THEYE product: adding a screen is one file plus
/// one entry here. The sidebar, role filtering and shell come from
/// [PosShell] — this list is the only product-specific part.
class SchoolHome extends StatelessWidget {
  const SchoolHome({super.key});

  @override
  Widget build(BuildContext context) {
    final db = SchoolDatabase.instance;

    return PosShell(
      subtitle: 'School Management',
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
          label: 'Gradebook',
          icon: FontAwesomeIcons.graduationCap,
          screen: const GradebookScreen(),
          managerOnly: false,
        ),
        (
          label: 'Timetable',
          icon: FontAwesomeIcons.tableCells,
          screen: const TimetableScreen(),
          managerOnly: false,
        ),
        (
          label: 'Staff',
          icon: FontAwesomeIcons.users,
          screen: PosStaffScreen(
            database: () => db.db,
            productSalt: SchoolDatabase.productSalt,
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
          screen: PosSettingsScreen(
            database: () => db.db,
            extraSections: const [InstitutionSettings()],
          ),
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
              productSalt: SchoolDatabase.productSalt,
              subtitle: 'School Management',
              onSignedIn: (_) => const SchoolHome(),
            ),
          ),
        );
      },
    );
  }
}
