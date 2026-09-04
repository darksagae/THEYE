import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:theye_pos/theye_pos.dart';

import '../db/restaurant_manager_database.dart';
import 'departments_screen.dart';
import 'kitchen_screen.dart';
import 'menu_screen.dart';
import 'order_terminal_screen.dart';
import 'rooms_screen.dart';

/// The features this product's control app can switch off.
///
/// Named here rather than discovered, because a list built from whatever the
/// portal happens to hold would be empty until somebody had already restricted
/// something -- a screen that is blank exactly when it is first needed.
const restaurantFeatures = <String, String>{
  'rooms': 'Rooms and reservations',
  'kitchen': 'Kitchen display',
  'books': 'Books',
  'audit': 'Audit trail',
};

class RestaurantHome extends StatelessWidget {
  const RestaurantHome({super.key});

  @override
  Widget build(BuildContext context) {
    final db = RestaurantDatabase.instance;
    final features = Features.instance;

    return PosShell(
      subtitle: 'Restaurant Management',
      // So signing out can close the shift, not just forget who it was.
      database: () => db.db,
      tabs: [
        (
          label: 'Order Terminal',
          icon: FontAwesomeIcons.cashRegister,
          screen: const OrderTerminalScreen(),
          managerOnly: false,
        ),
        if (features.isOn('kitchen'))
          (
            label: 'Kitchen',
            icon: FontAwesomeIcons.fire,
            screen: const KitchenScreen(),
            managerOnly: false,
          ),
        if (features.isOn('rooms'))
          (
            label: 'Rooms',
            icon: FontAwesomeIcons.bed,
            screen: const RoomsScreen(),
            managerOnly: false,
          ),
        (
          label: 'Menu',
          icon: FontAwesomeIcons.utensils,
          screen: const MenuScreen(),
          managerOnly: false,
        ),
        (
          label: 'Staff',
          icon: FontAwesomeIcons.users,
          screen: PosStaffScreen(
            database: () => db.db,
            productSalt: RestaurantDatabase.productSalt,
          ),
          managerOnly: true,
        ),
        if (features.isOn('books'))
          (
            label: 'Books',
            icon: FontAwesomeIcons.bookOpen,
            screen: const PosBooksScreen(),
            managerOnly: true,
          ),
        (
          label: 'Departments',
          icon: FontAwesomeIcons.building,
          screen: const DepartmentsScreen(),
          managerOnly: true,
        ),
        (
          label: 'Settings',
          icon: FontAwesomeIcons.gear,
          screen: PosSettingsScreen(database: () => db.db),
          managerOnly: true,
        ),
        if (features.isOn('audit'))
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
              productSalt: RestaurantDatabase.productSalt,
              subtitle: 'Restaurant Management',
              onSignedIn: (_) => const RestaurantHome(),
            ),
          ),
        );
      },
    );
  }
}
