import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:theye_pos/theye_pos.dart';

import '../db/secondary_manager_database.dart';
import 'attendance_screen.dart';
import 'curriculum_screen.dart';
import 'dashboard_screen.dart';
import 'exams_screen.dart';
import 'fee_desk_screen.dart';
import 'staff_screen.dart';
import 'students_screen.dart';
import 'timetable_screen.dart';

/// Secondary Management's destinations, in three sections.
///
/// A till with six screens is a list. A school has a dozen, and a flat list of
/// twelve makes somebody read all twelve every time — the Fee Desk and the
/// ledger sat between Attendance and Marks for no reason other than the order
/// they were written in.
///
///  * **Academic** — students, teachers, and everything about a lesson or an
///    examination. Students and Teachers are adjacent because they are asked
///    about together.
///  * **Finance** — the fee desk and the books it posts to.
///  * **Operations** — running the software rather than running the school:
///    accounts, settings, the audit trail. All manager-only, so the whole
///    section disappears for a class teacher.
///
/// The Dashboard sits above the first heading, unlabelled: it is not part of
/// any section, it is the thing you land on.
class SecondaryHome extends StatelessWidget {
  const SecondaryHome({super.key});

  @override
  Widget build(BuildContext context) {
    final db = SecondaryDatabase.instance;

    return PosShell(
      subtitle: 'Secondary Management',
      // So signing out can close the shift, not just forget who it was.
      database: () => db.db,
      groups: [
        (
          title: '',
          tabs: [
            (
              label: 'Dashboard',
              icon: FontAwesomeIcons.gaugeHigh,
              screen: const DashboardScreen(),
              managerOnly: false,
            ),
          ],
        ),
        (
          title: 'Academic',
          tabs: [
            (
              label: 'Students',
              icon: FontAwesomeIcons.userGraduate,
              screen: const StudentsScreen(),
              managerOnly: false,
            ),
            (
              label: 'Teachers',
              icon: FontAwesomeIcons.chalkboardUser,
              screen: const TeachersScreen(),
              managerOnly: false,
            ),
            // Marks and Results were two tabs and are one job. Both live in
            // here now, alongside the class ranking, under one class and one
            // term chosen once.
            (
              label: 'Exams',
              icon: FontAwesomeIcons.penToSquare,
              screen: const ExamsScreen(),
              managerOnly: false,
            ),
            (
              label: 'Attendance',
              icon: FontAwesomeIcons.clipboardCheck,
              screen: const AttendanceScreen(),
              managerOnly: false,
            ),
            (
              label: 'Timetable',
              icon: FontAwesomeIcons.tableCells,
              screen: const TimetableScreen(),
              managerOnly: false,
            ),
            (
              label: 'Curriculum',
              icon: FontAwesomeIcons.bookOpen,
              screen: const CurriculumScreen(),
              managerOnly: true,
            ),
          ],
        ),
        (
          title: 'Finance',
          tabs: [
            (
              label: 'Fee Desk',
              icon: FontAwesomeIcons.cashRegister,
              screen: const FeeDeskScreen(),
              managerOnly: false,
            ),
            (
              label: 'Books',
              icon: FontAwesomeIcons.bookOpenReader,
              screen: const PosBooksScreen(),
              managerOnly: true,
            ),
          ],
        ),
        (
          title: 'Operations',
          tabs: [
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
        ),
      ],
      onLogout: () {
        // The shell has already closed the shift and cleared the session.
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
