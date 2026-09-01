import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/property_manager_database.dart';
import '../services/owner_statement_pdf.dart';

/// The two documents a managing agent actually needs.
///
/// The rent desk answers "who owes what right now". These answer the two
/// questions that come from outside the office: the rent roll is what an agent
/// is asked for when someone wants to know the state of a building, and the
/// owner statement is what they hand the landlord every month. Research put
/// both at the top of the gap list for a reason — rent and repairs can be kept
/// in a notebook, but a statement per owner per month is the job.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  final _db = PropertyDatabase.instance;

  List<Map<String, Object?>> _roll = const [];
  List<Map<String, Object?>> _properties = const [];
  int? _propertyId;
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  OwnerStatement? _statement;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final roll = await _db.rentRoll();
    final properties = await _db.properties();
    _propertyId ??= properties.isEmpty ? null : properties.first['id'] as int;
    if (!mounted) return;
    setState(() {
      _roll = roll;
      _properties = properties;
      _loading = false;
    });
    await _buildStatement();
  }

  Future<void> _buildStatement() async {
    final id = _propertyId;
    if (id == null) return;
    final from = DateTime(_month.year, _month.month);
    // Last microsecond of the month, so a payment taken at 23:59 on the last
    // day is inside the period rather than in next month's statement.
    final to = DateTime(_month.year, _month.month + 1).subtract(
      const Duration(microseconds: 1),
    );
    final statement = await _db.ownerStatement(
      propertyId: id,
      from: from,
      to: to,
    );
    if (!mounted) return;
    setState(() => _statement = statement);
  }

  Future<void> _savePdf() async {
    final statement = _statement;
    if (statement == null) return;
    final path = await OwnerStatementPdf.save(statement);
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Saved to $path')));
  }

  Future<void> _editOwner() async {
    final id = _propertyId;
    if (id == null) return;
    final property = _properties.firstWhere((p) => p['id'] == id);
    final owner = TextEditingController(
      text: (property['owner_name'] ?? '') as String,
    );
    final fee = TextEditingController(
      text: ((property['management_fee_percent'] ?? 0) as num).toString(),
    );

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => GlassDialog(
        title: 'Owner and fee',
        icon: Icons.person_outline,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GlassInputField(controller: owner, labelText: 'Owner name'),
            const SizedBox(height: GlassLiquidTheme.spacingSmall),
            GlassInputField(
              controller: fee,
              labelText: 'Management fee %',
              keyboardType: TextInputType.number,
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
    );
    final name = owner.text;
    final percent = double.tryParse(fee.text.trim()) ?? -1;
    owner.dispose();
    fee.dispose();
    if (ok != true) return;

    try {
      await _db.setPropertyOwner(
        propertyId: id,
        ownerName: name,
        managementFeePercent: percent,
      );
      await _load();
    } on ArgumentError catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message.toString())));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final currency = PosConfig.instance.profile.currency;
    final money = NumberFormat.currency(symbol: '$currency ', decimalDigits: 0);
    final arrears = _roll.fold<double>(
      0,
      (sum, r) =>
          sum +
          (((r['charged'] ?? 0) as num).toDouble() -
              ((r['paid'] ?? 0) as num).toDouble()),
    );

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.summarize,
        title: 'Reports',
        pill: _loading ? null : '${money.format(arrears)} in arrears',
      ),
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              children: [
                _sectionTitle('Rent roll'),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                GlassDataTable(
                  // Seven columns, and the last one is what the report is for
                  // — the header above it counts the arrears. At the default
                  // 56 the table runs past the right edge and Arrears has to
                  // be scrolled to, which is exactly the case GlassDataTable's
                  // columnSpacing exists for.
                  columnSpacing: 28,
                  columns: const [
                    'Property',
                    'Unit',
                    'Tenant',
                    'Rent',
                    'Charged',
                    'Paid',
                    'Arrears',
                  ],
                  rows: [
                    for (final row in _roll) _rollRow(row, money),
                  ],
                ),
                const SizedBox(height: GlassLiquidTheme.spacingLarge),
                _sectionTitle('Owner statement'),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                _statementControls(),
                const SizedBox(height: GlassLiquidTheme.spacingMedium),
                if (_statement != null) _statementPanel(_statement!, money),
              ],
            ),
    );
  }

  List<Widget> _rollRow(Map<String, Object?> row, NumberFormat money) {
    final tenant = (row['tenant'] ?? '') as String;
    final charged = ((row['charged'] ?? 0) as num).toDouble();
    final paid = ((row['paid'] ?? 0) as num).toDouble();
    final owed = charged - paid;
    return [
      Text((row['property'] ?? '') as String),
      Text((row['unit'] ?? '') as String),
      // A vacant unit is on the roll on purpose: what is empty is half the
      // reason to look at it.
      Text(
        tenant.isEmpty ? 'Vacant' : tenant,
        style: TextStyle(
          color: tenant.isEmpty
              ? GlassLiquidTheme.textTertiary
              : GlassLiquidTheme.textPrimary,
          fontStyle: tenant.isEmpty ? FontStyle.italic : null,
        ),
      ),
      Text(
        money.format(
          ((row['lease_rent'] ?? row['listed_rent'] ?? 0) as num).toDouble(),
        ),
      ),
      Text(money.format(charged)),
      Text(money.format(paid)),
      Text(
        money.format(owed),
        style: TextStyle(
          color: owed > 0
              ? GlassLiquidTheme.accentOrange
              : GlassLiquidTheme.textSecondary,
          fontWeight: owed > 0 ? FontWeight.w600 : FontWeight.w400,
        ),
      ),
    ];
  }

  Widget _statementControls() => GlassPanel(
    child: Wrap(
      spacing: GlassLiquidTheme.spacingSmall,
      runSpacing: GlassLiquidTheme.spacingSmall,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final property in _properties)
          GlassActionButton(
            icon: property['id'] == _propertyId
                ? Icons.radio_button_checked
                : Icons.radio_button_unchecked,
            label: (property['name'] ?? '') as String,
            onPressed: () {
              setState(() => _propertyId = property['id'] as int);
              _buildStatement();
            },
          ),
        GlassActionButton(
          icon: Icons.chevron_left,
          label: 'Previous month',
          onPressed: () {
            setState(
              () => _month = DateTime(_month.year, _month.month - 1),
            );
            _buildStatement();
          },
        ),
        Text(
          DateFormat('MMMM yyyy').format(_month),
          style: GlassLiquidTheme.bodyLarge,
        ),
        GlassActionButton(
          icon: Icons.chevron_right,
          label: 'Next month',
          onPressed: () {
            final next = DateTime(_month.year, _month.month + 1);
            // Never past the current month: a statement for a month that has
            // not happened is always a mis-click.
            final now = DateTime.now();
            if (next.isAfter(DateTime(now.year, now.month))) return;
            setState(() => _month = next);
            _buildStatement();
          },
        ),
        GlassActionButton(
          icon: Icons.person_outline,
          label: 'Owner and fee',
          onPressed: _editOwner,
        ),
        GlassActionButton(
          icon: Icons.picture_as_pdf,
          label: 'Save PDF',
          onPressed: _savePdf,
        ),
      ],
    ),
  );

  Widget _statementPanel(OwnerStatement s, NumberFormat money) => GlassPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          s.ownerName.isEmpty
              ? s.propertyName
              : '${s.propertyName} · ${s.ownerName}',
          style: GlassLiquidTheme.heading3,
        ),
        const SizedBox(height: GlassLiquidTheme.spacingMedium),
        for (final line in s.lines)
          _line(
            '${line.unit}  ${line.tenant.isEmpty ? "(vacant)" : line.tenant}',
            money.format(line.collected),
            muted: true,
          ),
        const Divider(),
        _line('Rent collected', money.format(s.rentCollected)),
        _line('Maintenance', '- ${money.format(s.maintenance)}', muted: true),
        _line(
          'Management fee (${s.managementFeePercent.toStringAsFixed(1)}%)',
          '- ${money.format(s.managementFee)}',
          muted: true,
        ),
        const Divider(),
        _line('Net due to owner', money.format(s.netToOwner), strong: true),
      ],
    ),
  );

  Widget _line(
    String label,
    String amount, {
    bool muted = false,
    bool strong = false,
  }) {
    final style = GlassLiquidTheme.bodyMedium.copyWith(
      color: muted
          ? GlassLiquidTheme.textTertiary
          : GlassLiquidTheme.textPrimary,
      fontWeight: strong ? FontWeight.w700 : FontWeight.w400,
      fontSize: strong ? 15 : 13,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [Text(label, style: style), Text(amount, style: style)],
      ),
    );
  }

  Widget _sectionTitle(String text) =>
      Text(text, style: GlassLiquidTheme.heading3);
}
