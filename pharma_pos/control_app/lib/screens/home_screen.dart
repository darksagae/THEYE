import 'package:flutter/material.dart';

import 'package:control_core/control_core.dart';

import '../theme/leon_theme.dart';
import 'books_screen.dart';
import 'control_settings_screen.dart';
import 'home_tab_screen.dart';
import 'records_screen.dart';

/// Control-center shell: a floating pill bottom nav over an IndexedStack, in
/// the Leon look. Four sections — the live Home overview, the POS Records, the
/// Books, and Settings.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _index = 0;

  void _logout() {
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => LoginScreen(home: (_) => const HomeScreen())),
      (_) => false,
    );
  }

  static const _nav = [
    (Icons.insights_rounded, 'Home'),
    (Icons.table_rows_rounded, 'Records'),
    (Icons.account_balance_rounded, 'Books'),
    (Icons.tune_rounded, 'Settings'),
  ];

  @override
  Widget build(BuildContext context) {
    final screens = [
      const HomeTabScreen(),
      const RecordsScreen(),
      const BooksScreen(),
      ControlSettingsScreen(onLogout: _logout),
    ];
    return Scaffold(
      body: IndexedStack(index: _index, children: screens),
      bottomNavigationBar: _floatingNav(),
    );
  }

  Widget _floatingNav() {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Container(
          height: 68,
          decoration: BoxDecoration(
            color: LeonColors.accentDark,
            borderRadius: BorderRadius.circular(36),
            boxShadow: [
              BoxShadow(
                color: LeonColors.accentDark.withValues(alpha: 0.35),
                blurRadius: 28,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: List.generate(_nav.length, (i) {
              final selected = _index == i;
              return GestureDetector(
                onTap: () => setState(() => _index = i),
                behavior: HitTestBehavior.opaque,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: selected
                        ? Colors.white.withValues(alpha: 0.12)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(_nav[i].$1,
                          size: 22,
                          color: selected
                              ? Colors.white
                              : Colors.white.withValues(alpha: 0.4)),
                      if (selected) ...[
                        const SizedBox(height: 3),
                        Text(_nav[i].$2,
                            style: LeonTypography.mono(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: Colors.white)),
                      ],
                    ],
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }
}
