import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../config/produce_config.dart';
import 'login_screen.dart';

/// Produce System questionnaire — same shell as the other THEYE products,
/// plus the staffing question (many produce owners run everything alone)
/// and the editable worker pay rules.
class SetupWizardScreen extends StatefulWidget {
  const SetupWizardScreen({super.key});

  @override
  State<SetupWizardScreen> createState() => _SetupWizardScreenState();
}

class _SetupWizardScreenState extends State<SetupWizardScreen> {
  final _p = ProduceConfig.instance.profile;
  int _step = 0;
  final _identityKey = GlobalKey<FormState>();

  static const _steps = [
    'Welcome',
    'Company identity',
    'Logo',
    'Offline / Online',
    'Staffing',
    'Worker pay rules',
    'Control center',
    'Website',
    'Finish',
  ];

  bool _validate() {
    switch (_step) {
      case 1:
        return _identityKey.currentState?.validate() ?? false;
      case 7:
        if (_p.websiteEnabled && _p.websiteDomain.trim().isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('Enter the domain name you want, or answer No.')));
          return false;
        }
        return true;
      default:
        return true;
    }
  }

  Future<void> _next() async {
    if (!_validate()) return;
    if (_step < _steps.length - 1) {
      setState(() => _step++);
      await ProduceConfig.instance.save();
    }
  }

  Future<void> _finish() async {
    _p.setupComplete = true;
    await ProduceConfig.instance.save();
    if (!mounted) return;
    Navigator.of(context)
        .pushReplacement(MaterialPageRoute(builder: (_) => const LoginScreen()));
  }

  InputDecoration _dec(String l, {String? hint}) => InputDecoration(
      labelText: l, hintText: hint, border: const OutlineInputBorder());

  @override
  Widget build(BuildContext context) {
    final last = _step == _steps.length - 1;
    return Scaffold(
      backgroundColor: const Color(0xFF0E1116),
      body: Row(children: [
        Container(
          width: 220,
          color: const Color(0xFF141922),
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20),
                child: Text('THEYE Setup',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.bold))),
            const Padding(
                padding: EdgeInsets.fromLTRB(20, 4, 20, 16),
                child: Text('Produce System',
                    style: TextStyle(color: Colors.white54, fontSize: 12))),
            Expanded(
              child: ListView(children: [
                for (var i = 0; i < _steps.length; i++)
                  ListTile(
                    dense: true,
                    leading: Icon(
                        i < _step
                            ? Icons.check_circle
                            : (i == _step
                                ? Icons.radio_button_checked
                                : Icons.radio_button_off),
                        size: 18,
                        color: i < _step
                            ? Colors.greenAccent
                            : (i == _step
                                ? Colors.lightBlueAccent
                                : Colors.white24)),
                    title: Text(_steps[i],
                        style: TextStyle(
                            fontSize: 13,
                            color:
                                i == _step ? Colors.white : Colors.white54)),
                  ),
              ]),
            ),
          ]),
        ),
        Expanded(
          child: Column(children: [
            Expanded(child: _content()),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton(
                      onPressed:
                          _step == 0 ? null : () => setState(() => _step--),
                      child: const Text('Back')),
                  ElevatedButton(
                      onPressed: last ? _finish : _next,
                      child: Text(last ? 'Finish & launch' : 'Continue')),
                ],
              ),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _shell(String title, String subtitle, Widget child) =>
      SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Text(subtitle,
                style: const TextStyle(color: Colors.white60, fontSize: 13)),
            const SizedBox(height: 24),
            child,
          ]),
        ),
      );

  Widget _content() {
    switch (_step) {
      case 0:
        return _shell(
            'Welcome to your Produce System',
            'Powered by 7VoidLabs · software.7void.uk',
            const Text(
              'Record truck offloading and onloading exactly like your paper '
              'books: weights in blocks of 5 lines with balances, then the '
              'money summary for each seller and buyer.\n\n'
              'The default manager login is  manager / manager  — change it '
              'after first login.',
              style: TextStyle(color: Colors.white70, height: 1.5),
            ));
      case 1:
        return _shell(
            'Company identity',
            'Shown on screens and printed on every truck sheet.',
            Form(
              key: _identityKey,
              child: Column(children: [
                TextFormField(
                  initialValue: _p.companyName,
                  decoration: _dec('Company name',
                      hint: 'e.g. Kisenyi Produce Buyers Ltd'),
                  validator: ProduceConfig.validateCompanyName,
                  onChanged: (v) => _p.companyName = v.trim(),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  initialValue: _p.addressLine,
                  decoration: _dec('Address'),
                  onChanged: (v) => _p.addressLine = v.trim(),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  initialValue: _p.phone1,
                  decoration: _dec('Phone', hint: '+256 ...'),
                  validator: (v) =>
                      (v ?? '').trim().isEmpty ? 'Phone is required' : null,
                  onChanged: (v) => _p.phone1 = v.trim(),
                ),
              ]),
            ));
      case 2:
        return _shell(
            'Company logo',
            'Printed on truck sheets. ${ProduceConfig.logoSpec}',
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 160,
                height: 160,
                decoration: BoxDecoration(
                    color: Colors.white10,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.white24)),
                child: _p.logoPath.isNotEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(10),
                        child: Image.file(File(_p.logoPath),
                            fit: BoxFit.contain))
                    : const Icon(Icons.image_outlined,
                        color: Colors.white38, size: 44),
              ),
              const SizedBox(height: 14),
              ElevatedButton.icon(
                onPressed: () async {
                  final r = await FilePicker.platform.pickFiles(
                      type: FileType.custom,
                      allowedExtensions: ['png', 'jpg', 'jpeg']);
                  final path = r?.files.single.path;
                  if (path == null) return;
                  final saved = await ProduceConfig.instance.importLogo(path);
                  setState(() => _p.logoPath = saved);
                },
                icon: const Icon(Icons.upload),
                label:
                    Text(_p.logoPath.isEmpty ? 'Upload logo' : 'Replace logo'),
              ),
            ]));
      case 3:
        return _shell(
            'How will you run the system?',
            'Offline keeps data on this computer; online gives your company '
                'its own private cloud database.',
            Column(children: [
              for (final (m, t, b) in [
                (OperationMode.offlineOnly, 'Offline only',
                    'Everything stays on this computer.'),
                (OperationMode.onlineOnly, 'Online only',
                    'Your own private cloud database. Needs internet.'),
                (OperationMode.both, 'Offline + Online (recommended)',
                    'Works offline, syncs to your cloud database.'),
              ])
                _radio(m, _p.mode, t, b, (v) => setState(() => _p.mode = v)),
            ]));
      case 4:
        return _shell(
            'How is your business staffed?',
            'Many produce owners run everything alone — separation is only '
                'useful when you have several workers.',
            Column(children: [
              _radio(
                  StaffingMode.ownerOnly,
                  _p.staffing,
                  'Owner only (I am the manager)',
                  'One account with full access — no separate staff logins.',
                  (v) => setState(() => _p.staffing = v)),
              _radio(
                  StaffingMode.managerAndStaff,
                  _p.staffing,
                  'Manager + staff',
                  'Separate staff accounts for recording; manager account '
                      'controls everything.',
                  (v) => setState(() => _p.staffing = v)),
            ]));
      case 5:
        return _shell(
            'Worker pay rules',
            'Loaders are paid per bag by weight. Defaults match the common '
                'rule; adjust when rates change.',
            Column(children: [
              TextFormField(
                initialValue: _p.bagThresholdKg.toStringAsFixed(0),
                keyboardType: TextInputType.number,
                decoration: _dec('Weight threshold (kg)'),
                onChanged: (v) =>
                    _p.bagThresholdKg = double.tryParse(v) ?? 150,
              ),
              const SizedBox(height: 14),
              TextFormField(
                initialValue: _p.payBelowThreshold.toStringAsFixed(0),
                keyboardType: TextInputType.number,
                decoration:
                    _dec('Pay per bag BELOW threshold (${_p.currency})'),
                onChanged: (v) =>
                    _p.payBelowThreshold = double.tryParse(v) ?? 1000,
              ),
              const SizedBox(height: 14),
              TextFormField(
                initialValue: _p.payAtOrAboveThreshold.toStringAsFixed(0),
                keyboardType: TextInputType.number,
                decoration: _dec(
                    'Pay per bag AT/ABOVE threshold (${_p.currency})'),
                onChanged: (v) =>
                    _p.payAtOrAboveThreshold = double.tryParse(v) ?? 1500,
              ),
            ]));
      case 6:
        return _shell(
            'Control center',
            'Which app(s) will the owner use to monitor the business?',
            Column(children: [
              for (final (c, t, b) in [
                (ControlCenterChoice.phoneApp, 'Phone app',
                    'Monitor from your phone.'),
                (ControlCenterChoice.desktopApp, 'Desktop app',
                    'Control from a computer only.'),
                (ControlCenterChoice.both, 'Both', 'Full flexibility.'),
              ])
                _radio(c, _p.controlCenter, t, b,
                    (v) => setState(() => _p.controlCenter = v)),
            ]));
      case 7:
        return _shell(
            'Company website',
            'If yes, 7VoidLabs is notified to register your domain.',
            Column(children: [
              SwitchListTile(
                value: _p.websiteEnabled,
                title: const Text('I want a website',
                    style: TextStyle(color: Colors.white)),
                onChanged: (v) => setState(() => _p.websiteEnabled = v),
              ),
              if (_p.websiteEnabled)
                TextFormField(
                  initialValue: _p.websiteDomain,
                  decoration: _dec('Desired domain name'),
                  onChanged: (v) => _p.websiteDomain = v.trim(),
                ),
            ]));
      default:
        return _shell(
            'Review & finish',
            'Confirm and launch.',
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _row('Company', _p.companyName),
              _row('Mode', _p.mode.name),
              _row(
                  'Staffing',
                  _p.staffing == StaffingMode.ownerOnly
                      ? 'Owner only'
                      : 'Manager + staff'),
              _row('Pay rule',
                  '< ${_p.bagThresholdKg.toStringAsFixed(0)}kg = ${_p.payBelowThreshold.toStringAsFixed(0)}, ≥ = ${_p.payAtOrAboveThreshold.toStringAsFixed(0)}'),
              _row('Website',
                  _p.websiteEnabled ? _p.websiteDomain : 'No website'),
            ]));
    }
  }

  Widget _row(String k, String v) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(children: [
          SizedBox(
              width: 150,
              child: Text(k, style: const TextStyle(color: Colors.white54))),
          Expanded(
              child: Text(v.isEmpty ? '—' : v,
                  style: const TextStyle(color: Colors.white))),
        ]),
      );

  Widget _radio<T>(T value, T group, String title, String body,
      void Function(T) onChanged) {
    final sel = value == group;
    return Card(
      color: sel ? const Color(0xFF1E3A5F) : const Color(0xFF161C26),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(
              color: sel ? Colors.lightBlueAccent : Colors.white12)),
      child: ListTile(
        onTap: () => onChanged(value),
        leading: Icon(
            sel ? Icons.radio_button_checked : Icons.radio_button_off,
            color: sel ? Colors.lightBlueAccent : Colors.white38),
        title: Text(title, style: const TextStyle(color: Colors.white)),
        subtitle: Text(body, style: const TextStyle(color: Colors.white60)),
      ),
    );
  }
}
