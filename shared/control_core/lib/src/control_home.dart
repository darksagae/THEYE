import 'package:flutter/material.dart';

import 'app_branding.dart';
import 'cloud_api.dart';
import 'login_screen.dart';

/// One tab in a control app: what it is called, its icon, and the portal
/// resource behind it.
///
/// An empty [path] means the dashboard, which is the one tab that is not a
/// record list.
typedef ControlTab = (String label, IconData icon, String path);

/// One figure on the dashboard.
class ControlTile {
  const ControlTile(this.label, this.value, this.icon);
  final String label;
  final String value;
  final IconData icon;
}

/// The control app's shell: a navigation rail on a desktop window, a drawer on
/// a phone, and whatever the selected tab shows.
///
/// A product supplies two things — its tabs, and how to turn the portal's
/// summary into dashboard tiles. Everything else was identical in every
/// control app that existed, including the breakpoint at 800 that decides
/// between the two layouts. All four platforms these ship on are behind that
/// one number, so it lives in one place.
class ControlHome extends StatefulWidget {
  const ControlHome({
    super.key,
    required this.tabs,
    required this.tiles,
    required this.rebuild,
  });

  final List<ControlTab> tabs;

  /// Turns the portal's summary into the figures this product shows.
  ///
  /// It takes the whole map rather than fixed fields because the portal omits
  /// a metric whose table the company has not got: a school gets no low-stock
  /// key at all, and a produce yard gets no takings. Read with `?? 0` and let
  /// a product decide which absences are worth a tile.
  final List<ControlTile> Function(Map<String, dynamic> summary) tiles;

  /// How to rebuild this screen after signing out and back in.
  final WidgetBuilder rebuild;

  @override
  State<ControlHome> createState() => _ControlHomeState();
}

class _ControlHomeState extends State<ControlHome> {
  int _index = 0;


  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.of(context).size.width > 800;
    final body = _index == 0
        ? _DashboardTab(widget.tiles)
        : _ListTab(
            key: ValueKey(_index),
            title: widget.tabs[_index].$1,
            path: widget.tabs[_index].$3);

    if (wide) {
      // Desktop layout: navigation rail.
      return Scaffold(
        body: Row(children: [
          NavigationRail(
            selectedIndex: _index,
            onDestinationSelected: (i) => setState(() => _index = i),
            extended: MediaQuery.of(context).size.width > 1100,
            minExtendedWidth: 190,
            leading: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(children: [
                const Icon(Icons.monitor_heart, size: 28),
                const SizedBox(height: 6),
                Text(AppBranding.companyName,
                    style: const TextStyle(
                        fontSize: 11, fontWeight: FontWeight.bold),
                    textAlign: TextAlign.center),
              ]),
            ),
            trailing: Expanded(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: IconButton(
                      tooltip: 'Sign out',
                      icon: const Icon(Icons.logout),
                      onPressed: () => Navigator.of(context).pushReplacement(
                          MaterialPageRoute(
                              builder: (_) => LoginScreen(home: widget.rebuild)))),
                ),
              ),
            ),
            destinations: [
              for (final t in widget.tabs)
                NavigationRailDestination(
                    icon: Icon(t.$2), label: Text(t.$1)),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(child: body),
        ]),
      );
    }

    // Phone layout: drawer navigation.
    return Scaffold(
      appBar: AppBar(title: Text(widget.tabs[_index].$1)),
      drawer: Drawer(
        child: ListView(children: [
          DrawerHeader(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                Text(AppBranding.companyName,
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.bold)),
                const Text('Control Center',
                    style: TextStyle(color: Colors.white54, fontSize: 12)),
              ])),
          for (var i = 0; i < widget.tabs.length; i++)
            ListTile(
              leading: Icon(widget.tabs[i].$2),
              title: Text(widget.tabs[i].$1),
              selected: i == _index,
              onTap: () {
                setState(() => _index = i);
                Navigator.pop(context);
              },
            ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.logout),
            title: const Text('Sign out'),
            onTap: () => Navigator.of(context).pushReplacement(
                MaterialPageRoute(builder: (_) => LoginScreen(home: widget.rebuild))),
          ),
        ]),
      ),
      body: body,
    );
  }
}

class _DashboardTab extends StatefulWidget {
  const _DashboardTab(this.tiles);

  final List<ControlTile> Function(Map<String, dynamic>) tiles;

  @override
  State<_DashboardTab> createState() => _DashboardTabState();
}

class _DashboardTabState extends State<_DashboardTab> {
  Map<String, dynamic>? _summary;
  String? _error;

  Future<void> _load() async {
    setState(() {
      _error = null;
      _summary = null;
    });
    try {
      final s = await CloudApi.instance.summary();
      setState(() => _summary = s);
    } catch (e) {
      setState(() => _error = '$e');
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return _ErrorState(error: _error!, onRetry: _load);
    if (_summary == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final s = _summary!;
    Widget card(String label, String value, IconData icon) => Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 20),
                  const SizedBox(height: 8),
                  Text(value,
                      style: const TextStyle(
                          fontSize: 18, fontWeight: FontWeight.bold)),
                  Text(label,
                      style: const TextStyle(
                          fontSize: 12, color: Colors.white54)),
                ]),
          ),
        );
    final tiles = widget.tiles(s);
    if (tiles.isEmpty) {
      // A product whose dashboard has no figures — social_manager keeps no
      // journal, so the portal returns nothing for it. An empty grid is a
      // blank page that looks broken; saying why is the difference between
      // "nothing to show" and "something went wrong".
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(children: const [
          SizedBox(height: 80),
          Icon(Icons.dashboard_customize, size: 40, color: Colors.white24),
          SizedBox(height: 12),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 32),
            child: Text(
              'This product keeps no takings and no books, so there are no '
              'figures for a dashboard. The tabs are where its records are.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white54, fontSize: 13),
            ),
          ),
        ]),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: GridView.extent(
        padding: const EdgeInsets.all(16),
        maxCrossAxisExtent: 260,
        childAspectRatio: 1.9,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        children: [
          for (final t in tiles) card(t.label, t.value, t.icon),
        ],
      ),
    );
  }
}

/// Generic table tab: renders whatever rows the portal returns.
class _ListTab extends StatefulWidget {
  final String title;
  final String path;
  const _ListTab({super.key, required this.title, required this.path});

  @override
  State<_ListTab> createState() => _ListTabState();
}

class _ListTabState extends State<_ListTab> {
  List<Map<String, dynamic>>? _rows;
  String? _error;

  Future<void> _load() async {
    setState(() {
      _rows = null;
      _error = null;
    });
    try {
      final rows = await CloudApi.instance.list(widget.path);
      setState(() => _rows = rows);
    } catch (e) {
      setState(() => _error = '$e');
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return _ErrorState(error: _error!, onRetry: _load);
    if (_rows == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_rows!.isEmpty) {
      return const Center(
          child:
              Text('No records yet', style: TextStyle(color: Colors.white38)));
    }
    final cols = _rows!.first.keys.toList();
    return SingleChildScrollView(
      scrollDirection: Axis.vertical,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.all(12),
        child: DataTable(
          columns: [for (final c in cols) DataColumn(label: Text(c))],
          rows: [
            for (final r in _rows!)
              DataRow(cells: [
                for (final c in cols) DataCell(Text('${r[c] ?? ''}')),
              ]),
          ],
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  final String error;
  final VoidCallback onRetry;
  const _ErrorState({required this.error, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.cloud_off, size: 40, color: Colors.white38),
          const SizedBox(height: 12),
          Text(error,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white54, fontSize: 13)),
          const SizedBox(height: 12),
          OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry')),
        ]),
      ),
    );
  }
}
