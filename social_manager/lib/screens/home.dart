import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:theye_pos/theye_pos.dart';

import '../db/social_manager_database.dart';
import 'calendar_screen.dart';
import 'composer_screen.dart';
import 'connections_screen.dart';
import 'dashboard_screen.dart';
import 'media_screen.dart';
import 'queue_screen.dart';
import 'worker_screen.dart';

/// Social Manager's destinations, in three sections.
///
/// Same arrangement the school products use, for the same reason: a flat list
/// makes somebody read all of it every time.
///
///  * **Content** — the work: plan it, write it, hold the media, watch it go.
///  * **Accounts** — where it goes and whether that connection still works.
///  * **Operations** — running the software rather than the marketing. All
///    manager-only, so the section disappears for whoever does the posting.
///
/// No Books tab, unlike the tills. This product takes no money, and a ledger
/// screen showing four empty accounts would be a tab that exists because the
/// template has one.
class SocialHome extends StatelessWidget {
  const SocialHome({super.key});

  @override
  Widget build(BuildContext context) {
    final db = SocialDatabase.instance;

    return PosShell(
      subtitle: 'Social Manager',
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
          title: 'Content',
          tabs: [
            (
              label: 'Calendar',
              icon: FontAwesomeIcons.calendarDays,
              screen: const CalendarScreen(),
              managerOnly: false,
            ),
            (
              label: 'Composer',
              icon: FontAwesomeIcons.penToSquare,
              screen: const ComposerScreen(),
              managerOnly: false,
            ),
            (
              label: 'Media',
              icon: FontAwesomeIcons.images,
              screen: const MediaScreen(),
              managerOnly: false,
            ),
            (
              label: 'Queue',
              icon: FontAwesomeIcons.listCheck,
              screen: const QueueScreen(),
              managerOnly: false,
            ),
          ],
        ),
        (
          title: 'Accounts',
          tabs: [
            (
              label: 'Connections',
              icon: FontAwesomeIcons.link,
              screen: const ConnectionsScreen(),
              managerOnly: false,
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
                productSalt: SocialDatabase.productSalt,
              ),
              managerOnly: true,
            ),
            (
              label: 'Worker',
              icon: FontAwesomeIcons.cloudArrowUp,
              screen: const WorkerScreen(),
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
              productSalt: SocialDatabase.productSalt,
              subtitle: 'Social Manager',
              onSignedIn: (_) => const SocialHome(),
            ),
          ),
        );
      },
    );
  }
}
