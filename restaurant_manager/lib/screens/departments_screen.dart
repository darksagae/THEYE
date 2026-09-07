import 'package:flutter/material.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/restaurant_manager_database.dart';

/// Which parts of the business this house actually runs.
///
/// The question exists because these trades arrive in every combination. A bar
/// with lodges and no kitchen is as ordinary as a hotel with all three, and a
/// restaurant on its own is ordinary too. So the product has no mode to pick
/// between -- the owner ticks what they have, and the rest of the app follows.
///
/// Separation is the default. A bar whose stock and takings are muddled with
/// the kitchen's cannot tell which half is losing money, and nobody notices
/// until they try to work out why the month was bad. The house that genuinely
/// runs one counter for everything can say so, in one switch, rather than
/// being told it is doing it wrong.
class DepartmentsScreen extends StatefulWidget {
  const DepartmentsScreen({super.key});

  @override
  State<DepartmentsScreen> createState() => _DepartmentsScreenState();
}

class _DepartmentsScreenState extends State<DepartmentsScreen> {
  final _db = RestaurantDatabase.instance;

  final Set<String> _chosen = {};
  bool _mixed = false;
  bool _loading = true;
  String? _saved;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final active = await _db.departments();
    final mixed = await _db.allowMixedTickets();
    final answered = await _db.departmentsChosen();
    if (!mounted) return;
    setState(() {
      _chosen
        ..clear()
        // A house that has never answered starts on Restaurant, because that
        // is what this product was before it grew the other three and what
        // every existing install is actually running.
        ..addAll(answered
            ? active.map((d) => d['kind'] as String)
            : const ['restaurant']);
      _mixed = mixed;
      _loading = false;
    });
  }

  Future<void> _save() async {
    try {
      await _db.chooseDepartments(_chosen.toList());
      await _db.setAllowMixedTickets(_mixed);
      if (!mounted) return;
      setState(() => _saved = 'Saved.');
    } on ArgumentError catch (e) {
      if (!mounted) return;
      setState(() => _saved = e.message.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    return GlassScreen(
      header: const GlassHeader(
        icon: Icons.domain,
        title: 'Departments',
      ),
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              children: [
                const GlassCard(
                  child: Text(
                    'Tick everything this business runs. A bar with lodges, a '
                    'hotel with a restaurant, or just one of them — whatever '
                    'you have.',
                  ),
                ),
                const SizedBox(height: GlassLiquidTheme.spacingMedium),
                for (final entry
                    in RestaurantDatabase.departmentKinds.entries)
                  GlassCard(
                    child: SwitchListTile(
                      title: Text(entry.value),
                      subtitle: Text(_blurb(entry.key)),
                      value: _chosen.contains(entry.key),
                      onChanged: (on) => setState(() {
                        if (on) {
                          _chosen.add(entry.key);
                        } else {
                          _chosen.remove(entry.key);
                        }
                      }),
                    ),
                  ),
                const SizedBox(height: GlassLiquidTheme.spacingMedium),
                GlassCard(
                  child: SwitchListTile(
                    title: const Text('Allow one ticket to mix departments'),
                    subtitle: const Text(
                      'Off, a bar drink cannot be added to a restaurant '
                      'ticket, so each department’s takings stand on their '
                      'own. On, one bill can carry everything — useful if you '
                      'run a single counter.',
                    ),
                    value: _mixed,
                    onChanged: (on) => setState(() => _mixed = on),
                  ),
                ),
                const SizedBox(height: GlassLiquidTheme.spacingMedium),
                Row(
                  children: [
                    GlassActionButton(
                      icon: Icons.save,
                      label: 'Save',
                      onPressed: _save,
                    ),
                    const SizedBox(width: GlassLiquidTheme.spacingMedium),
                    if (_saved != null) Expanded(child: Text(_saved!)),
                  ],
                ),
                const SizedBox(height: GlassLiquidTheme.spacingMedium),
                // Said plainly, because the alternative is an owner unticking
                // a department, seeing it disappear, and assuming the money it
                // took went with it.
                const GlassCard(
                  child: Text(
                    'Unticking a department hides it. Nothing it has already '
                    'sold is deleted, and its old tickets stay in the books.',
                  ),
                ),
              ],
            ),
    );
  }

  static String _blurb(String kind) => switch (kind) {
        'hotel' => 'Rooms let by the night, with a front desk.',
        'lodge' => 'Rooms let by the night. Kept apart from Hotel so a house '
            'running both can tell their takings apart.',
        'bar' => 'Drinks, with its own stock and its own takings.',
        'restaurant' => 'Food, with a kitchen and tables.',
        _ => '',
      };
}
