import 'package:flutter/material.dart';

import '../config/produce_config.dart';
import '../db/produce_database.dart';
import '../models/models.dart';
import 'history_screen.dart';
import 'login_screen.dart';
import 'settings_screen.dart';
import 'trucks_tab.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _index = 0;

  List<(String, IconData, Widget)> get _tabs => [
        ('Offloading', Icons.download, const TrucksTab(kind: 'offloading')),
        ('Onloading', Icons.upload, const TrucksTab(kind: 'onloading')),
        ('Trucks', Icons.local_shipping, const HistoryScreen()),
        ('Settings', Icons.settings, const SettingsScreen()),
      ];

  Future<void> _logout() async {
    await ProduceDatabase.instance.audit(Session.instance.username, 'logout');
    Session.instance.clear();
    if (!mounted) return;
    Navigator.of(context)
        .pushReplacement(MaterialPageRoute(builder: (_) => const LoginScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final tabs = _tabs;
    return Scaffold(
      body: Row(children: [
        NavigationRail(
          selectedIndex: _index,
          onDestinationSelected: (i) => setState(() => _index = i),
          extended: MediaQuery.of(context).size.width > 1000,
          minExtendedWidth: 180,
          leading: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(children: [
              const Icon(Icons.agriculture, size: 30),
              const SizedBox(height: 6),
              Text(ProduceConfig.instance.profile.companyName,
                  style: const TextStyle(
                      fontSize: 11, fontWeight: FontWeight.bold),
                  textAlign: TextAlign.center),
              Text(Session.instance.username,
                  style:
                      const TextStyle(fontSize: 10, color: Colors.white54)),
            ]),
          ),
          trailing: Expanded(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: IconButton(
                    tooltip: 'Log out',
                    icon: const Icon(Icons.logout),
                    onPressed: _logout),
              ),
            ),
          ),
          destinations: [
            for (final t in tabs)
              NavigationRailDestination(icon: Icon(t.$2), label: Text(t.$1)),
          ],
        ),
        const VerticalDivider(width: 1),
        Expanded(child: tabs[_index].$3),
      ]),
    );
  }
}
