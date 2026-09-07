import 'package:flutter/material.dart';

import 'cloud_api.dart';

/// What the tills are allowed to do.
///
/// This is the "total restriction of any feature" half: the owner switches
/// something off here, and every till turns it off on its next sync.
///
/// The screen is deliberately honest about two things the machinery cannot
/// promise, because a control panel that overstates its reach is worse than
/// none — the owner believes a thing is switched off and stops checking.
///
///  * **Saving is not the same as taking effect.** A till applies the map when
///    it next syncs, which for a shop that is offline for days is days.
///  * **This is not a security boundary.** The data sits in a SQLite file on
///    the counter, next to the person using it. This bounds what staff can
///    reach through the product, and nothing more.
class FeaturesScreen extends StatefulWidget {
  const FeaturesScreen({super.key, required this.api, required this.catalogue});

  final CloudApi api;

  /// The features this product actually has, as `id -> what it is called`.
  ///
  /// Supplied by the product rather than discovered, because a list built from
  /// whatever the portal happens to hold would show nothing at all until
  /// somebody had already switched something off — a screen that is empty
  /// exactly when it is first needed.
  final Map<String, String> catalogue;

  @override
  State<FeaturesScreen> createState() => _FeaturesScreenState();
}

class _FeaturesScreenState extends State<FeaturesScreen> {
  Map<String, bool> _switches = {};
  bool _loading = true;
  bool _saving = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final live = await widget.api.features();
      if (!mounted) return;
      setState(() {
        // Anything the portal has not mentioned is on, which is what the till
        // does too. The two have to agree or this screen lies about the state.
        _switches = {
          for (final id in widget.catalogue.keys) id: live[id] ?? true,
        };
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _message = '$e';
      });
    }
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      // Only the ones that are off are worth sending; the till treats an
      // absent name as on, so this keeps the stored map to what was actually
      // restricted rather than a row per feature for ever.
      await widget.api.setFeatures({
        for (final e in _switches.entries)
          if (!e.value) e.key: false,
      });
      if (!mounted) return;
      setState(() => _message =
          'Saved. Each till will apply this the next time it syncs — for a '
          'shop that is offline, that may be days.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _message = '$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    final off = _switches.values.where((v) => !v).length;

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  off == 0
                      ? 'Everything is switched on'
                      : '$off switched off',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                const Text(
                  'Switching something off hides it on every till for this '
                  'company. It bounds what staff can reach through the '
                  'product — it does not lock the records away, which sit on '
                  'the counter machine either way.',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        for (final entry in widget.catalogue.entries)
          Card(
            child: SwitchListTile(
              title: Text(entry.value),
              value: _switches[entry.key] ?? true,
              onChanged: _saving
                  ? null
                  : (on) => setState(() => _switches[entry.key] = on),
            ),
          ),
        const SizedBox(height: 16),
        Row(
          children: [
            FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'Saving…' : 'Save'),
            ),
            const SizedBox(width: 16),
            if (_message != null) Expanded(child: Text(_message!)),
          ],
        ),
      ],
    );
  }
}
