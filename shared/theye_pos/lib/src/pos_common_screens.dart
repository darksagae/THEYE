import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:sqflite_common/sqlite_api.dart';
import 'package:theye_ui/theye_ui.dart';

import 'ledger.dart';
import 'pos_config.dart';
import 'pos_core_schema.dart';
import 'session.dart';

/// GlassDataTable takes widgets, not strings. This keeps the call sites in this
/// file readable rather than repeating Text(...) forty times.
Text _cell(String value) => Text(value);

/// The trial balance and profit & loss, straight off the journals.
///
/// Identical in every till product — the accounts are the same, the arithmetic
/// is the same — so it lives here rather than being rewritten per product.
class PosBooksScreen extends StatefulWidget {
  const PosBooksScreen({super.key});

  @override
  State<PosBooksScreen> createState() => _PosBooksScreenState();
}

class _PosBooksScreenState extends State<PosBooksScreen> {
  List<LedgerBalance> _balances = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final balances = await Ledger.trialBalance();
    if (!mounted) return;
    setState(() {
      _balances = balances;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final currency = PosConfig.instance.profile.currency;
    final money = NumberFormat.currency(symbol: '$currency ', decimalDigits: 0);

    var debits = 0.0, credits = 0.0;
    for (final b in _balances) {
      debits += b.debit;
      credits += b.credit;
    }

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.account_balance,
        title: 'Books',
        pill: _loading ? null : '${_balances.length} accounts',
        actions: [
          GlassActionButton(
            icon: Icons.refresh,
            label: 'Refresh',
            onPressed: _load,
          ),
        ],
      ),
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _balances.isEmpty
          ? const GlassEmptyState(
              icon: Icons.account_balance_outlined,
              title: 'Nothing posted yet',
              subtitle: 'The books fill themselves as you trade.',
            )
          : ListView(
              children: [
                GlassDataTable(
                  columns: const ['Code', 'Account', 'Debit', 'Credit'],
                  rows: [
                    for (final b in _balances)
                      [
                        _cell(b.code),
                        _cell(b.name),
                        _cell(b.debit == 0 ? '' : money.format(b.debit)),
                        _cell(b.credit == 0 ? '' : money.format(b.credit)),
                      ],
                  ],
                ),
                const SizedBox(height: GlassLiquidTheme.spacingMedium),
                GlassPanel(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Totals',
                        style: GoogleFonts.poppins(
                          fontWeight: FontWeight.w600,
                          color: GlassLiquidTheme.textPrimary,
                        ),
                      ),
                      Text(
                        '${money.format(debits)}   /   ${money.format(credits)}',
                        style: GoogleFonts.poppins(
                          color: (debits - credits).abs() < 0.01
                              ? GlassLiquidTheme.success
                              : GlassLiquidTheme.error,
                        ),
                      ),
                    ],
                  ),
                ),
                if ((debits - credits).abs() >= 0.01)
                  Padding(
                    padding: const EdgeInsets.only(
                      top: GlassLiquidTheme.spacingSmall,
                    ),
                    child: Text(
                      'Debits and credits disagree. Every posting is balanced '
                      'by construction, so this means the database has been '
                      'edited outside the app.',
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        color: GlassLiquidTheme.error,
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

/// Who did what, when. Append-only.
class PosAuditScreen extends StatefulWidget {
  const PosAuditScreen({super.key, required this.database});

  final Future<Database> Function() database;

  @override
  State<PosAuditScreen> createState() => _PosAuditScreenState();
}

class _PosAuditScreenState extends State<PosAuditScreen> {
  List<Map<String, Object?>> _rows = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final d = await widget.database();
    final rows = await d.query('audit_log', orderBy: 'at DESC', limit: 500);
    if (!mounted) return;
    setState(() {
      _rows = rows;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final when = DateFormat('dd MMM HH:mm');

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.receipt_long,
        title: 'Audit trail',
        pill: _loading ? null : '${_rows.length}',
        actions: [
          GlassActionButton(
            icon: Icons.refresh,
            label: 'Refresh',
            onPressed: _load,
          ),
        ],
      ),
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _rows.isEmpty
          ? const GlassEmptyState(
              icon: Icons.history,
              title: 'Nothing recorded yet',
            )
          : GlassDataTable(
              columns: const ['When', 'Who', 'Action', 'Details'],
              rows: [
                for (final r in _rows)
                  [
                    _cell(
                      when.format(
                        DateTime.tryParse((r['at'] ?? '') as String) ??
                            DateTime.now(),
                      ),
                    ),
                    _cell((r['operator'] ?? '') as String),
                    _cell((r['action'] ?? '') as String),
                    _cell((r['details'] ?? '') as String),
                  ],
              ],
            ),
    );
  }
}

/// Staff accounts. The manager can see credentials in the clear here, which is
/// deliberate: they are the person who has to hand a password to a new
/// cashier, and the alternative is passwords on a sticky note.
class PosStaffScreen extends StatefulWidget {
  const PosStaffScreen({
    super.key,
    required this.database,
    required this.productSalt,
  });

  final Future<Database> Function() database;
  final String productSalt;

  @override
  State<PosStaffScreen> createState() => _PosStaffScreenState();
}

class _PosStaffScreenState extends State<PosStaffScreen> {
  List<Map<String, Object?>> _rows = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final d = await widget.database();
    final rows = await d.query('staff', orderBy: 'username');
    if (!mounted) return;
    setState(() {
      _rows = rows;
      _loading = false;
    });
  }

  Future<void> _add() async {
    final username = TextEditingController();
    final password = TextEditingController();
    var role = 'staff';

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setInner) => GlassDialog(
          title: 'Add staff',
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GlassInputField(controller: username, labelText: 'Username'),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              GlassInputField(controller: password, labelText: 'Password'),
              const SizedBox(height: GlassLiquidTheme.spacingMedium),
              GlassSegmented<String>(
                selected: role,
                options: const [
                  ('staff', 'Staff', Icons.person),
                  ('manager', 'Manager', Icons.shield),
                ],
                onChanged: (v) => setInner(() => role = v),
              ),
            ],
          ),
          actions: [
            GlassDialogButton(
              label: 'Cancel',
              onPressed: () => Navigator.of(context).pop(false),
            ),
            GlassDialogButton(
              label: 'Add',
              primary: true,
              onPressed: () => Navigator.of(context).pop(true),
            ),
          ],
        ),
      ),
    );

    if (ok != true) return;
    if (username.text.trim().isEmpty || password.text.isEmpty) return;

    final d = await widget.database();
    await d.insert('staff', {
      'username': username.text.trim(),
      'password_hash': PosCoreSchema.hashPassword(
        widget.productSalt,
        password.text,
      ),
      'password_plain': password.text,
      'role': role,
      'commission_rate': 0,
      'active': 1,
      'created_at': DateTime.now().toIso8601String(),
    });
    await PosCoreSchema.audit(
      d,
      operator: Session.instance.username,
      action: 'add-staff',
      details: username.text.trim(),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return GlassScreen(
      header: GlassHeader(
        icon: Icons.people,
        title: 'Staff',
        pill: _loading ? null : '${_rows.length}',
        actions: [
          GlassActionButton(icon: Icons.add, label: 'Add', onPressed: _add),
        ],
      ),
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : GlassDataTable(
              columns: const ['Username', 'Role', 'Password', 'Active'],
              rows: [
                for (final r in _rows)
                  [
                    _cell((r['username'] ?? '') as String),
                    _cell((r['role'] ?? '') as String),
                    _cell((r['password_plain'] ?? '') as String),
                    _cell(((r['active'] ?? 0) as int) == 1 ? 'yes' : 'no'),
                  ],
              ],
            ),
    );
  }
}
