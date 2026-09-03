import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:theye_pos/theye_pos.dart';

import '../db/school_manager_database.dart';
import 'attendance_screen.dart';
import 'dashboard_screen.dart';
import 'exams_screen.dart';
import 'fee_desk_screen.dart';
import 'institution_settings.dart';
import 'students_screen.dart';
import 'timetable_screen.dart';

/// School Management's destinations, in three sections.
///
/// The same arrangement Secondary Management uses, for the same reason: a flat
/// list makes somebody read all of it every time, and the Fee Desk sat between
/// Attendance and the Gradebook for no reason other than the order the screens
/// were written in.
///
///  * **Academic** — pupils, and everything about a lesson or an examination.
///  * **Finance** — the fee desk and the books it posts to.
///  * **Operations** — running the software rather than running the school.
///    All manager-only, so the whole section disappears for a class teacher.
///
/// The Dashboard sits above the first heading, unlabelled: it is not part of a
/// section, it is what you land on.
class SchoolHome extends StatelessWidget {
  const SchoolHome({super.key});

  @override
  Widget build(BuildContext context) {
    final db = SchoolDatabase.instance;

    return PosShell(
      subtitle: 'School Management',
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
              label: 'Pupils',
              icon: FontAwesomeIcons.userGraduate,
              screen: const StudentsScreen(),
              managerOnly: false,
            ),
            // The Gradebook was marks entry with a report-card button on every
            // row. Marks, ranking and the report-card batch are one job and
            // now live behind one tab.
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
              icon: FontAwesomeIcons.bookOpen,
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
                productSalt: SchoolDatabase.productSalt,
              ),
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
        ),
      ],
      onLogout: () {
        // The shell has already closed the shift and cleared the session.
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
