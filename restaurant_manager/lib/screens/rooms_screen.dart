import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/restaurant_manager_database.dart';

/// Rooms, and who is in them.
///
/// Only reachable when the house has ticked Hotel or Lodge, because a
/// restaurant with a Rooms tab is a tab that can never do anything.
///
/// The screen leads with tonight rather than with a list of rooms: the
/// question at a front desk is almost always "what can I sell now", and
/// answering it should not require reading a grid and doing the arithmetic in
/// your head.
class RoomsScreen extends StatefulWidget {
  const RoomsScreen({super.key});

  @override
  State<RoomsScreen> createState() => _RoomsScreenState();
}

class _RoomsScreenState extends State<RoomsScreen> {
  final _db = RestaurantDatabase.instance;

  List<Map<String, Object?>> _departments = const [];
  List<Map<String, Object?>> _rooms = const [];
  List<Map<String, Object?>> _stays = const [];
  Set<int> _freeTonight = const {};
  bool _loading = true;

  static final _iso = DateFormat('yyyy-MM-dd');

  String get _tonight => _iso.format(DateTime.now());
  String get _tomorrow =>
      _iso.format(DateTime.now().add(const Duration(days: 1)));

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final letting = (await _db.departments())
        .where((d) =>
            RestaurantDatabase.lettingKinds.contains(d['kind'] as String))
        .toList();
    final rooms = await _db.rooms();
    final stays = await _db.reservations();
    final free = await _db.freeRooms(checkIn: _tonight, checkOut: _tomorrow);
    if (!mounted) return;
    setState(() {
      _departments = letting;
      _rooms = rooms;
      _stays = stays;
      _freeTonight = free.map((r) => r['id'] as int).toSet();
      _loading = false;
    });
  }

  void _say(String message) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(message)));

  Future<void> _addRoom() async {
    final number = TextEditingController();
    final rate = TextEditingController();
    final type = TextEditingController(text: 'standard');
    var departmentId = _departments.first['id'] as int;

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => GlassDialog(
        title: 'Add room',
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_departments.length > 1)
              StatefulBuilder(
                builder: (context, setLocal) => DropdownButtonFormField<int>(
                  initialValue: departmentId,
                  decoration: const InputDecoration(labelText: 'Where'),
                  items: [
                    for (final d in _departments)
                      DropdownMenuItem(
                        value: d['id'] as int,
                        child: Text((d['name'] ?? '') as String),
                      ),
                  ],
                  onChanged: (v) =>
                      setLocal(() => departmentId = v ?? departmentId),
                ),
              ),
            const SizedBox(height: GlassLiquidTheme.spacingSmall),
            GlassInputField(controller: number, labelText: 'Room number'),
            const SizedBox(height: GlassLiquidTheme.spacingSmall),
            GlassInputField(
              controller: rate,
              labelText: 'Rate per night',
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: GlassLiquidTheme.spacingSmall),
            GlassInputField(controller: type, labelText: 'Type'),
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
    );
    if (ok != true) return;

    try {
      await _db.addRoom(
        departmentId: departmentId,
        number: number.text,
        ratePerNight: double.tryParse(rate.text.trim()) ?? -1,
        roomType: type.text,
      );
      await _load();
    } on ArgumentError catch (e) {
      if (mounted) _say(e.message.toString());
    } catch (_) {
      if (mounted) _say('There is already a room ${number.text.trim()} there.');
    }
  }

  Future<void> _book(Map<String, Object?> room) async {
    final name = TextEditingController();
    final phone = TextEditingController();
    var checkIn = DateTime.now();
    var checkOut = DateTime.now().add(const Duration(days: 1));

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => GlassDialog(
          title: 'Book room ${room['number']}',
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GlassInputField(controller: name, labelText: 'Guest name'),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              GlassInputField(controller: phone, labelText: 'Phone'),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              ListTile(
                title: const Text('Arrives'),
                subtitle: Text(_iso.format(checkIn)),
                trailing: const Icon(Icons.event),
                onTap: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: checkIn,
                    firstDate: DateTime.now()
                        .subtract(const Duration(days: 365)),
                    lastDate:
                        DateTime.now().add(const Duration(days: 365 * 2)),
                  );
                  if (picked != null) {
                    setLocal(() {
                      checkIn = picked;
                      // Keeping check-out after check-in here rather than
                      // rejecting it later: an impossible pair of dates should
                      // not be enterable in the first place.
                      if (!checkOut.isAfter(checkIn)) {
                        checkOut = checkIn.add(const Duration(days: 1));
                      }
                    });
                  }
                },
              ),
              ListTile(
                title: const Text('Leaves'),
                subtitle: Text(
                  '${_iso.format(checkOut)}  ·  '
                  '${RestaurantDatabase.nightsBetween(
                    _iso.format(checkIn),
                    _iso.format(checkOut),
                  )} night(s)',
                ),
                trailing: const Icon(Icons.event),
                onTap: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: checkOut,
                    firstDate: checkIn.add(const Duration(days: 1)),
                    lastDate:
                        DateTime.now().add(const Duration(days: 365 * 2)),
                  );
                  if (picked != null) setLocal(() => checkOut = picked);
                },
              ),
            ],
          ),
          actions: [
            GlassDialogButton(
              label: 'Cancel',
              onPressed: () => Navigator.of(context).pop(false),
            ),
            GlassDialogButton(
              label: 'Book',
              primary: true,
              onPressed: () => Navigator.of(context).pop(true),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;

    try {
      await _db.reserve(
        roomId: room['id'] as int,
        guestName: name.text,
        guestPhone: phone.text,
        checkIn: _iso.format(checkIn),
        checkOut: _iso.format(checkOut),
      );
      await _load();
    } on ArgumentError catch (e) {
      // Says who already has the room and until when, so the clerk can offer
      // another night rather than only being told "no".
      if (mounted) _say(e.message.toString());
    }
  }

  /// The whole bill for a stay, and the way out of it.
  ///
  /// Everything the guest signed for in the bar or the restaurant is here
  /// beside the nights, because that is the one moment somebody has to see
  /// the whole number.
  Future<void> _folio(Map<String, Object?> stay) async {
    final id = stay['id'] as int;
    final charges = await _db.folioCharges(id);
    final total = await _db.folioTotal(id);
    final paid = await _db.folioPaid(id);
    if (!mounted) return;

    final money = NumberFormat.currency(
      symbol: '${PosConfig.instance.profile.currency} ',
      decimalDigits: 0,
    );
    final owed = total - paid;

    final action = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${stay['guest_name']} · Room ${stay['room_number']}'),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${stay['check_in']} to ${stay['check_out']} · '
                  '${RestaurantDatabase.nightsBetween('${stay['check_in']}', '${stay['check_out']}')} night(s)'),
              const Divider(),
              if (charges.isEmpty)
                const Text('Nothing signed to this room.')
              else
                for (final c in charges)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      '${c['department_name'] ?? 'House'} · '
                      '${c['ticket_no']}   '
                      '${money.format(((c['total'] ?? 0) as num).toDouble())}',
                    ),
                  ),
              const Divider(),
              Text('Total  ${money.format(total)}'),
              Text('Paid   ${money.format(paid)}'),
              Text(
                'Owing  ${money.format(owed)}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
          if (owed > 0)
            TextButton(
              onPressed: () => Navigator.pop(context, 'pay'),
              child: Text('Take ${money.format(owed)}'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'checkout'),
            child: const Text('Check out'),
          ),
        ],
      ),
    );

    if (action == 'pay') {
      await _db.payFolio(
        reservationId: id,
        amount: owed,
        method: 'cash',
        operator: Session.instance.username,
      );
      await _load();
      if (mounted) _say('Taken. The stay is settled.');
      return;
    }
    if (action == 'checkout') {
      try {
        await _db.checkOut(id);
        await _load();
        if (mounted) _say('Checked out.');
      } on ArgumentError catch (e) {
        // Names the figure, so the clerk can take it rather than guess.
        if (mounted) _say(e.message.toString());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final money = NumberFormat.currency(
      symbol: '${PosConfig.instance.profile.currency} ',
      decimalDigits: 0,
    );

    if (_loading) {
      return const GlassScreen(
        header: GlassHeader(icon: Icons.bed, title: 'Rooms'),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (_departments.isEmpty) {
      return const GlassScreen(
        header: GlassHeader(icon: Icons.bed, title: 'Rooms'),
        child: GlassEmptyState(
          icon: Icons.domain_disabled,
          title: 'No rooms to let',
          subtitle: 'Tick Hotel or Lodge under Departments first.',
        ),
      );
    }

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.bed,
        title: 'Rooms',
        pill: '${_freeTonight.length} free tonight',
        actions: [
          GlassActionButton(
            icon: Icons.add,
            label: 'Add room',
            onPressed: _addRoom,
          ),
        ],
      ),
      child: _rooms.isEmpty
          ? const GlassEmptyState(
              icon: Icons.bed_outlined,
              title: 'No rooms yet',
              subtitle: 'Add them with Add room.',
            )
          : ListView(
              children: [
                for (final room in _rooms)
                  GlassListCard(
                    title: '${room['department_name']} · '
                        'Room ${room['number']}',
                    subtitle:
                        '${room['room_type']} · sleeps ${room['sleeps']} · '
                        '${money.format(((room['rate_per_night'] ?? 0) as num).toDouble())} '
                        'a night',
                    chips: [
                      GlassChip(
                        label: _freeTonight.contains(room['id'])
                            ? 'Free tonight'
                            : 'Occupied',
                        color: _freeTonight.contains(room['id'])
                            ? GlassLiquidTheme.success
                            : GlassLiquidTheme.accentOrange,
                      ),
                    ],
                    onTap: () => _book(room),
                  ),
                const SizedBox(height: GlassLiquidTheme.spacingMedium),
                GlassCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Staying now and booked ahead',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: GlassLiquidTheme.spacingSmall),
                      if (_stays.isEmpty)
                        const Text('Nobody booked in.')
                      else
                        for (final s in _stays)
                          ListTile(
                            dense: true,
                            onTap: () => _folio(s),
                            title: Text('${s['guest_name']} · '
                                'Room ${s['room_number']}'),
                            subtitle: Text(
                              '${s['check_in']} to ${s['check_out']} · '
                              '${RestaurantDatabase.nightsBetween(
                                '${s['check_in']}',
                                '${s['check_out']}',
                              )} night(s) · '
                              '${money.format(RestaurantDatabase.nightsBetween('${s['check_in']}', '${s['check_out']}') * ((s['rate_per_night'] ?? 0) as num).toDouble())}',
                            ),
                            trailing: Text((s['status'] ?? '') as String),
                          ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
