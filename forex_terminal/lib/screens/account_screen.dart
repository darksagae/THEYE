import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:theye_ui/theye_ui.dart';

import '../brokers/broker.dart';
import '../trading/desk.dart';
import '../trading/vault.dart';

/// Which broker account is attached, and how to attach one.
class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key});

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  final _appId = TextEditingController();
  final _token = TextEditingController();
  final _accountId = TextEditingController();
  bool _usePat = true;
  bool _demo = true;
  final _money = NumberFormat('#,##0.00');
  final _vault = BrokerVault();

  bool _busy = false;
  String? _trouble;

  @override
  void initState() {
    super.initState();
    _vault.read().then((saved) {
      if (saved != null && mounted) {
        setState(() {
          _appId.text = saved.appId;
          _usePat = saved.usePat;
          _demo = saved.demo;
          _accountId.text = saved.accountId ?? '';
        });
      }
    });
  }

  @override
  void dispose() {
    _appId.dispose();
    _token.dispose();
    _accountId.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    setState(() {
      _busy = true;
      _trouble = null;
    });
    final credentials = BrokerCredentials(
      appId: _appId.text.trim(),
      token: _token.text.trim(),
      usePat: _usePat,
      demo: _demo,
      accountId: _accountId.text.trim().isEmpty ? null : _accountId.text.trim(),
    );
    try {
      await TradingDesk.instance.disconnect();
      await TradingDesk.instance.connect(credentials);
      try {
        await _vault.save(credentials);
      } catch (_) {
        _trouble =
            'Connected for this session. The system keyring is unavailable, '
            'so credentials were not saved. Reconnect after restarting.';
      }
      // Cleared as soon as it is banked. A token left in a text field is a
      // token on the screen behind whoever walks past.
      _token.clear();
    } on BrokerException catch (e) {
      _trouble = e.toString();
    } catch (_) {
      _trouble =
          'Connection failed. Check your account details and try again. No order was sent.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _forget() async {
    await TradingDesk.instance.disconnect();
    await _vault.forget();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final account = TradingDesk.isConfigured
        ? TradingDesk.instance.account
        : null;

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.account_balance_wallet_rounded,
        title: 'Account',
        pill: account == null ? 'Not attached' : account.accountId,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: _state(account)),
          const SizedBox(width: GlassLiquidTheme.spacingMedium),
          SizedBox(width: 380, child: _attach()),
        ],
      ),
    );
  }

  Widget _state(AccountSnapshot? a) => GlassPanel(
    child: a == null
        ? const GlassEmptyState(
            icon: Icons.link_off,
            title: 'No broker account attached',
            subtitle:
                'Charts still work from cached and public prices. '
                'Attach an account to trade.',
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // The one thing on this screen that must be unmissable.
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  color:
                      (a.isDemo
                              ? GlassLiquidTheme.accentGreen
                              : GlassLiquidTheme.accentRed)
                          .withValues(alpha: 0.14),
                ),
                child: Row(
                  children: [
                    Icon(
                      a.isDemo ? Icons.science : Icons.warning_amber_rounded,
                      color: a.isDemo
                          ? GlassLiquidTheme.accentGreen
                          : GlassLiquidTheme.accentRed,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        a.isDemo
                            ? 'Practice account. Nothing here reaches a '
                                  'market.'
                            : 'LIVE ACCOUNT. Orders spend real money.',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: a.isDemo
                              ? GlassLiquidTheme.accentGreen
                              : GlassLiquidTheme.accentRed,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              _row('Broker', TradingDesk.instance.broker.name),
              _row('Account', a.accountId),
              _row('Currency', a.currency),
              _row('Balance', _money.format(a.balance)),
              if (a.equity != null) _row('Equity', _money.format(a.equity)),
              if (a.margin != null) _row('Margin', _money.format(a.margin)),
              const Spacer(),
              OutlinedButton.icon(
                onPressed: _forget,
                icon: const Icon(Icons.logout, size: 18),
                label: const Text('Detach this account'),
              ),
            ],
          ),
  );

  Widget _attach() => GlassPanel(
    child: SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Attach an account',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: GlassLiquidTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Use Current API (PAT) for tokens created on home.deriv.com. Register a PAT application in the developer portal. Start with demo funds.',
            style: TextStyle(
              fontSize: 12,
              color: GlassLiquidTheme.textTertiary,
            ),
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField<bool>(
            initialValue: _usePat,
            decoration: const InputDecoration(labelText: 'Connection method'),
            items: const [
              DropdownMenuItem(value: true, child: Text('Current API (PAT)')),
              DropdownMenuItem(value: false, child: Text('Legacy API token')),
            ],
            onChanged: _busy ? null : (v) => setState(() => _usePat = v!),
          ),
          if (_usePat) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<bool>(
              initialValue: _demo,
              decoration: const InputDecoration(
                labelText: 'Trading account mode',
              ),
              items: const [
                DropdownMenuItem(
                  value: true,
                  child: Text('Demo — virtual funds'),
                ),
                DropdownMenuItem(
                  value: false,
                  child: Text('Real — real money'),
                ),
              ],
              onChanged: _busy ? null : (v) => setState(() => _demo = v!),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _accountId,
              enabled: !_busy,
              decoration: const InputDecoration(
                labelText: 'Options trading account ID (optional)',
                helperText: 'Required when more than one account matches.',
                helperMaxLines: 2,
              ),
            ),
          ],
          const SizedBox(height: 14),
          TextField(
            controller: _appId,
            decoration: const InputDecoration(
              labelText: 'Application id',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _token,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'API token',
              border: OutlineInputBorder(),
              isDense: true,
              helperText:
                  'Kept in this machine\'s keychain, never in the '
                  'database and never synced.',
              helperMaxLines: 3,
            ),
          ),
          if (_trouble != null) ...[
            const SizedBox(height: 10),
            Text(
              _trouble!,
              style: TextStyle(fontSize: 12, color: GlassLiquidTheme.accentRed),
            ),
          ],
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: _busy ? null : _connect,
            icon: _busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.link, size: 18),
            label: Text(_busy ? 'Connecting…' : 'Connect'),
          ),
        ],
      ),
    ),
  );

  Widget _row(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 13, color: GlassLiquidTheme.textTertiary),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 13,
            color: GlassLiquidTheme.textPrimary,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    ),
  );
}
