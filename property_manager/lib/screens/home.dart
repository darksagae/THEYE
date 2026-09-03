import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:theye_pos/theye_pos.dart';

import '../db/property_manager_database.dart';
import 'maintenance_screen.dart';
import 'properties_screen.dart';
import 'late_fees_screen.dart';
import 'rent_desk_screen.dart';
import 'reports_screen.dart';

class PropertyHome extends StatelessWidget {
  const PropertyHome({super.key});

  @override
  Widget build(BuildContext context) {
    final db = PropertyDatabase.instance;

    return PosShell(
      subtitle: 'Property Management',
      // So signing out can close the shift, not just forget who it was.
      database: () => db.db,
      tabs: [
        (
          label: 'Rent Desk',
          icon: FontAwesomeIcons.cashRegister,
          screen: const RentDeskScreen(),
          managerOnly: false,
        ),
        (
          label: 'Properties',
          icon: FontAwesomeIcons.building,
          screen: const PropertiesScreen(),
          managerOnly: false,
        ),
        (
          label: 'Maintenance',
          icon: FontAwesomeIcons.screwdriverWrench,
          screen: const MaintenanceScreen(),
          managerOnly: false,
        ),
        (
          label: 'Late fees',
          icon: FontAwesomeIcons.gavel,
          screen: const LateFeesScreen(),
          managerOnly: true,
        ),
        (
          label: 'Reports',
          icon: FontAwesomeIcons.fileInvoiceDollar,
          screen: const ReportsScreen(),
          managerOnly: true,
        ),
        (
          label: 'Staff',
          icon: FontAwesomeIcons.users,
          screen: PosStaffScreen(
            database: () => db.db,
            productSalt: PropertyDatabase.productSalt,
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
              productSalt: PropertyDatabase.productSalt,
              subtitle: 'Property Management',
              onSignedIn: (_) => const PropertyHome(),
            ),
          ),
        );
      },
    );
  }
}
