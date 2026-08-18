import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/property_manager_database.dart';

/// Late fees: the rule, and what it would charge before it charges anything.
///
/// The preview is the whole design. A charge the software invented and applied
/// on its own is the fastest way to lose a tenant's trust and an agent's, so
/// nothing is raised until someone has read the list and pressed the button.
/// Applying is idempotent through `UNIQUE(lease_id, period, kind)`, so a
/// nervous agent pressing it twice cannot double what anyone owes.
class LateFeesScreen extends StatefulWidget {
  const LateFeesScreen({super.key});

  @override
  State<LateFeesScreen> createState() => _LateFeesScreenState();
}

class _LateFeesScreenState extends State<LateFeesScreen> {
  final _db = PropertyDatabase.instance;

  List<Map<String, Object?>> _properties = const [];
  List<Map<String, Object?>> _rules = const [];
  List<PendingLateFee> _pending = const [];
  bool _loading = true;
  bool _applying = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final properties = await _db.properties();
    final rules = await _db.lateFeeRules();
    final pending = await _db.pendingLateFees();
    if (!mounted) return;
    setState(() {
      _properties = properties;
      _rules = rules;
      _pending = pending;
      _loading = false;
    });
  }

  Map<String, Object?>? _ruleFor(int? propertyId) {
    for (final r in _rules) {
      if (r['property_id'] == propertyId) return r;
    }
    return null;
  }

  Future<void> _editRule(int? propertyId, String label) async {
    final existing = _ruleFor(propertyId);
    final grace = TextEditingController(
      text: '${existing?['grace_days'] ?? 5}',
    );
    final fixed = TextEditingController(
      text: '${((existing?['fixed_amount'] ?? 0) as num).toDouble()}',
    );
    final percent = TextEditingController(
      text: '${((existing?['percent'] ?? 0) as num).toDouble()}',
    );
    var active = (existing?['active'] ?? 1) == 1;

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => GlassDialog(
          title: label,
          icon: Icons.gavel,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GlassInputField(
                controller: grace,
                labelText: 'Grace days after the period ends',
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              GlassInputField(
                controller: fixed,
                labelText: 'Fixed amount',
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              GlassInputField(
                controller: percent,
                labelText: 'Percent of the rent owed',
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              // Both can be set together, which is how most tenancy agreements
              // in fact read: a flat charge plus interest.
              Text(
                'A fee is the fixed amount plus the percentage. Set either to '
                'zero to use only the other.',
                style: GlassLiquidTheme.caption.copyWith(
                  color: GlassLiquidTheme.textTertiary,
                ),
              ),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: active,
                title: Text('Rule is active', style: GlassLiquidTheme.bodyMedium),
                onChanged: (v) => setDialogState(() => active = v),
              ),
            ],
          ),
          actions: [
            GlassDialogButton(
              label: 'Cancel',
              onPressed: () => Navigator.of(context).pop(false),
            ),
            GlassDialogButton(
              label: 'Save',
              primary: true,
              onPressed: () => Navigator.of(context).pop(true),
            ),
          ],
        ),
      ),
    );

    final values = (
      grace: int.tryParse(grace.text.trim()) ?? -1,
      fixed: double.tryParse(fixed.text.trim()) ?? -1,
      percent: double.tryParse(percent.text.trim()) ?? -1,
    );
    grace.dispose();
    fixed.dispose();
    percent.dispose();
    if (ok != true) return;

    try {
      await _db.setLateFeeRule(
        propertyId: propertyId,
        graceDays: values.grace,
        fixedAmount: values.fixed,
        percent: values.percent,
        active: active,
      );
      await _load();
    } on ArgumentError catch (e) {
      _say(e.message.toString());
    }
  }

  Future<void> _apply() async {
    setState(() => _applying = true);
    final added = await _db.applyLateFees(
      operator: Session.instance.username,
    );
    await _load();
    if (!mounted) return;
    setState(() => _applying = false);
    _say(added == 0 ? 'Nothing was due.' : 'Raised $added late fees.');
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final currency = PosConfig.instance.profile.currency;
    final money = NumberFormat.currency(symbol: '$currency ', decimalDigits: 0);
    final total = _pending.fold<double>(0, (sum, f) => sum + f.amount);

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.gavel,
        title: 'Late fees',
        pill: _loading
            ? null
            : '${_pending.length} due · ${money.format(total)}',
        actions: [
          GlassActionButton(
            icon: Icons.rule,
            label: 'House rule',
            onPressed: () => _editRule(null, 'House rule (all properties)'),
          ),
        ],
      ),
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              children: [
                _sectionTitle('Rules'),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                GlassDataTable(
                  columns: const [
                    'Applies to',
                    'Grace',
                    'Fixed',
                    'Percent',
                    'Active',
                    '',
                  ],
                  rows: [
                    _ruleRow(null, 'All properties (default)', money),
                    for (final property in _properties)
                      _ruleRow(
                        property['id'] as int,
                        (property['name'] ?? '') as String,
                        money,
                      ),
                  ],
                ),
                const SizedBox(height: GlassLiquidTheme.spacingLarge),
                _sectionTitle('Due to be charged'),
                const SizedBox(height: 4),
                Text(
                  'Nothing here has been charged yet. Read it, then apply.',
                  style: GlassLiquidTheme.caption.copyWith(
                    color: GlassLiquidTheme.textTertiary,
                  ),
                ),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                if (_pending.isEmpty)
                  const GlassEmptyState(
                    icon: Icons.check_circle_outline,
                    title: 'Nothing is overdue',
                    subtitle: 'Every period is either paid or still in grace.',
                  )
                else ...[
                  GlassDataTable(
                    columns: const [
                      'Property',
                      'Unit',
                      'Tenant',
                      'Period',
                      'Days late',
                      'Fee',
                    ],
                    rows: [
                      for (final fee in _pending)
                        [
                          Text(fee.property),
                          Text(fee.unit),
                          Text(fee.tenant),
                          Text(fee.period),
                          Text('${fee.daysLate}'),
                          Text(
                            money.format(fee.amount),
                            style: const TextStyle(
                              color: GlassLiquidTheme.accentOrange,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                    ],
                  ),
                  const SizedBox(height: GlassLiquidTheme.spacingMedium),
                  GlassButton(
                    onPressed: _applying ? null : _apply,
                    isLoading: _applying,
                    child: Text(
                      'Apply ${_pending.length} late fees '
                      '(${money.format(total)})',
                    ),
                  ),
                ],
              ],
            ),
    );
  }

  List<Widget> _ruleRow(int? propertyId, String label, NumberFormat money) {
    final rule = _ruleFor(propertyId);
    final inherits = rule == null && propertyId != null;
    return [
      Text(label),
      Text(rule == null ? '—' : '${rule['grace_days']} days'),
      Text(
        rule == null
            ? '—'
            : money.format(((rule['fixed_amount'] ?? 0) as num).toDouble()),
      ),
      Text(
        rule == null
            ? '—'
            : '${((rule['percent'] ?? 0) as num).toDouble()
                .toStringAsFixed(1)}%',
      ),
      GlassChip(
        // "Inherits" rather than "no": a building with no rule of its own is
        // not exempt, it follows the house default, and an agent reading this
        // table needs to know which.
        label: rule == null
            ? (inherits ? 'inherits' : 'not set')
            : (rule['active'] == 1 ? 'on' : 'off'),
        color: rule == null
            ? GlassLiquidTheme.textTertiary
            : (rule['active'] == 1
                  ? GlassLiquidTheme.success
                  : GlassLiquidTheme.textTertiary),
      ),
      GlassActionButton(
        icon: Icons.edit,
        label: rule == null ? 'Set' : 'Edit',
        onPressed: () => _editRule(propertyId, label),
      ),
    ];
  }

  Widget _sectionTitle(String text) =>
      Text(text, style: GlassLiquidTheme.heading3);
}
