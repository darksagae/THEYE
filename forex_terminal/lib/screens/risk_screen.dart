import 'package:flutter/material.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/forex_terminal_database.dart';
import '../trading/desk.dart';

/// The limits, and the switch that arms live trading.
///
/// Manager-only, and that is the whole point: a limit a trader can raise is
/// not a limit. Everything here is enforced in `TradingDesk.place`, not in
/// the order ticket, so a screen cannot get past it by not asking.
class RiskScreen extends StatefulWidget {
  const RiskScreen({super.key});

  @override
  State<RiskScreen> createState() => _RiskScreenState();
}

class _RiskScreenState extends State<RiskScreen> {
  final _size = TextEditingController();
  final _open = TextEditingController();
  final _cap = TextEditingController();

  RiskLimits _limits = const RiskLimits();
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _size.dispose();
    _open.dispose();
    _cap.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final l = await ForexDatabase.instance.limits();
    if (!mounted) return;
    setState(() {
      _limits = l;
      _size.text = '${l.maxPositionSize}';
      _open.text = '${l.maxOpenPositions}';
      _cap.text = '${l.dailyLossCap}';
      _loading = false;
    });
  }

  Future<void> _save(RiskLimits next) async {
    await ForexDatabase.instance.saveLimits(
      next,
      operator: Session.instance.username.isEmpty
          ? 'unknown'
          : Session.instance.username,
    );
    await _load();
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Limits saved.')));
    }
  }

  Future<void> _saveTyped() async {
    final size = double.tryParse(_size.text.trim());
    final open = int.tryParse(_open.text.trim());
    final cap = double.tryParse(_cap.text.trim());
    if (size == null || open == null || cap == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Every limit must be a number.')),
      );
      return;
    }
    await _save(
      _limits.copyWith(
        maxPositionSize: size,
        maxOpenPositions: open,
        dailyLossCap: cap,
      ),
    );
  }

  /// Arming live trading takes more than a toggle. The account id has to be
  /// typed back, because the mistake this is guarding against is somebody
  /// flipping a switch while thinking about something else.
  Future<void> _arm() async {
    final account = TradingDesk.isConfigured
        ? TradingDesk.instance.account
        : null;
    if (account == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Attach an account first.')));
      return;
    }
    final typed = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Arm live trading'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Orders will spend real money on ${account.accountId}. '
              'Type the account id to confirm.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: typed,
              autofocus: true,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(c, typed.text.trim() == account.accountId),
            style: FilledButton.styleFrom(
              backgroundColor: GlassLiquidTheme.accentRed,
            ),
            child: const Text('Arm'),
          ),
        ],
      ),
    );
    typed.dispose();
    if (ok ?? false) await _save(_limits.copyWith(liveArmed: true));
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    return GlassScreen(
      header: GlassHeader(
        icon: Icons.shield_rounded,
        title: 'Risk',
        pill: _limits.liveArmed ? 'LIVE ARMED' : 'Live disarmed',
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: GlassPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Limits',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: GlassLiquidTheme.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Checked before every order, by the desk rather than by '
                    'the ticket. An order that breaks one of these is '
                    'refused, and the refusal is written to the audit trail '
                    'with its reason.',
                    style: TextStyle(
                      fontSize: 12,
                      color: GlassLiquidTheme.textTertiary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  _field(
                    _size,
                    'Largest position',
                    'Any single order above '
                        'this is refused.',
                  ),
                  const SizedBox(height: 12),
                  _field(
                    _open,
                    'Most positions at once',
                    'A new order is '
                        'refused once this many are open.',
                  ),
                  const SizedBox(height: 12),
                  _field(
                    _cap,
                    'Day\'s loss cap',
                    'Trading stops for the day '
                        'once realised losses reach this. Live and practice '
                        'are counted apart.',
                  ),
                  const SizedBox(height: 18),
                  FilledButton.icon(
                    onPressed: _saveTyped,
                    icon: const Icon(Icons.save, size: 18),
                    label: const Text('Save limits'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: GlassLiquidTheme.spacingMedium),
          SizedBox(width: 360, child: _live()),
        ],
      ),
    );
  }

  Widget _live() => GlassPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Live trading',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: GlassLiquidTheme.textPrimary,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'A practice account trades whether or not this is armed. A live '
          'account will not send a single order until it is.',
          style: TextStyle(fontSize: 12, color: GlassLiquidTheme.textTertiary),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            color:
                (_limits.liveArmed
                        ? GlassLiquidTheme.accentRed
                        : GlassLiquidTheme.accentGreen)
                    .withValues(alpha: 0.13),
          ),
          child: Row(
            children: [
              Icon(
                _limits.liveArmed
                    ? Icons.warning_amber_rounded
                    : Icons.lock_outline,
                color: _limits.liveArmed
                    ? GlassLiquidTheme.accentRed
                    : GlassLiquidTheme.accentGreen,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _limits.liveArmed
                      ? 'Armed. Live orders will be sent.'
                      : 'Disarmed. Live orders are refused.',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: _limits.liveArmed
                        ? GlassLiquidTheme.accentRed
                        : GlassLiquidTheme.accentGreen,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (_limits.liveArmed)
          // Disarming is one click and needs no confirmation. Every guard
          // here is against arming by accident; making it hard to stop would
          // be guarding the wrong direction.
          OutlinedButton.icon(
            onPressed: () => _save(_limits.copyWith(liveArmed: false)),
            icon: const Icon(Icons.lock_outline, size: 18),
            label: const Text('Disarm'),
          )
        else
          FilledButton.icon(
            onPressed: _arm,
            icon: const Icon(Icons.lock_open, size: 18),
            label: const Text('Arm live trading'),
            style: FilledButton.styleFrom(
              backgroundColor: GlassLiquidTheme.accentRed,
            ),
          ),
      ],
    ),
  );

  Widget _field(TextEditingController c, String label, String helper) =>
      TextField(
        controller: c,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: label,
          helperText: helper,
          helperMaxLines: 3,
          border: const OutlineInputBorder(),
          isDense: true,
        ),
      );
}
