import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:printing/printing.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/restaurant_manager_database.dart';
import '../services/bill_builder.dart';

/// Take an order, send it to the kitchen, settle the bill.
/// How wide a pane gets when it has nothing in it but an empty state.
///
/// Enough for the icon and two or three words on a line, and not a pixel more:
/// the menu takes everything an empty neighbour gives up.
const double _kEmptyPaneWidth = 200;

/// A fixed width for the open-tickets list, rather than a share of the row.
///
/// The menu is the point of this screen: the current ticket keeps a
/// summary card, not a pane of its own, precisely so the menu can have that
/// width back. Giving the tickets list a fraction instead of a fixed size
/// would hand some of it straight back on a wide window.
const double _kTicketsPaneWidth = 300;

class OrderTerminalScreen extends StatefulWidget {
  const OrderTerminalScreen({super.key});

  @override
  State<OrderTerminalScreen> createState() => _OrderTerminalScreenState();
}

class _OrderTerminalScreenState extends State<OrderTerminalScreen> {
  final _db = RestaurantDatabase.instance;

  List<Map<String, Object?>> _orders = const [];
  List<Map<String, Object?>> _menu = const [];
  List<Map<String, Object?>> _departments = const [];
  List<Map<String, Object?>> _staying = const [];
  bool _allowMixed = false;

  /// The department of the ticket on screen, so the menu beside it shows what
  /// that department actually sells. A waiter on a bar ticket being offered
  /// the whole kitchen menu is how the wrong item gets tapped.
  int? _ticketDepartment;

  /// What this ticket may be served from.
  List<Map<String, Object?>> get _menuForTicket {
    if (_allowMixed || _ticketDepartment == null) return _menu;
    return _menu
        .where(
          (m) =>
              m['department_id'] == null ||
              m['department_id'] == _ticketDepartment,
        )
        .toList();
  }

  /// Whether this house has photographed anything at all.
  ///
  /// Decided from the whole menu rather than from the dishes on screen, so the
  /// picker does not change shape as the waiter filters between departments.
  /// A kitchen that has added no pictures keeps the dense list it has now: a
  /// grid of large blank squares showing initials is strictly worse than the
  /// text it replaced, and most houses will start with none.
  bool get _anyPictures => _menu.any(
    (m) => ((m['image_path'] ?? '') as String? ?? '').trim().isNotEmpty,
  );

  /// Menu-only. The open-tickets list steps aside so the dishes get the
  /// whole window.
  ///
  /// A waiter is choosing from a grid of photographs with a customer
  /// standing there, and that list is worth nothing during the choosing --
  /// it matters again once a ticket is being sent or paid for, which is why
  /// [_leaveFocus] runs at exactly those moments rather than making
  /// somebody remember to press the key again. The ticket itself no longer
  /// competes for this space either way: it keeps a summary card, not a
  /// pane, and opens onto [_ticketDetailScreen] instead.
  bool _focus = false;

  /// Whether the full ticket -- lines, split, merge, settle, print, charge
  /// to a room -- is on screen instead of the terminal.
  ///
  /// The ticket used to keep a pane of its own at all times, which is the
  /// width this screen most needed back for the menu. It now shows as a
  /// summary card beside the menu, and opens onto this in place of that
  /// pane rather than beside it -- reached by tapping the card, left by the
  /// back arrow or by settling the ticket in full.
  bool _ticketDetailOpen = false;

  /// How large a dish's tile is drawn on the picture grid. See
  /// [RestaurantDatabase.menuTileSize].
  String _tileSize = 'comfortable';

  List<Map<String, Object?>> _lines = const [];
  int? _orderId;
  String? _ticketNo;
  double _total = 0;
  double _paid = 0;
  String _method = 'cash';
  bool _loading = true;

  /// Line ids ticked for a split. Kept per ticket: switching tickets clears it,
  /// because carrying a selection across would let a waiter move a line off a
  /// bill they are no longer looking at.
  final Set<int> _selected = {};

  /// How often the terminal re-reads the open tickets.
  ///
  /// The waiter's half of the kitchen display: without it, a ticket the
  /// kitchen finished still reads "With kitchen" here until the waiter
  /// navigates away and back, so the food sits at the pass going cold while
  /// the person meant to collect it has no way of knowing. Slower than the
  /// kitchen's own refresh because collecting a plate is less urgent than
  /// cooking it, and this screen asks more of the database per pass.
  static const _refreshEvery = Duration(seconds: 5);

  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(_refreshEvery, (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final orders = await _db.openOrders();
    // Everything, including what has been 86'd. An item that has run out is
    // shown struck through rather than removed, so staff can see it exists and
    // is off rather than wonder where it went.
    final menu = await _db.menu(availableOnly: false);
    final departments = await _db.departments();
    final allowMixed = await _db.allowMixedTickets();
    // Only offered when somebody is actually in a room. A "Charge to room"
    // button on a house with no rooms is a button that can only disappoint.
    final staying = await _db.reservations();
    final tileSize = await _db.menuTileSize();
    if (!mounted) return;
    setState(() {
      _orders = orders;
      _menu = menu;
      _departments = departments;
      _staying = staying;
      _allowMixed = allowMixed;
      _tileSize = tileSize;
      _loading = false;
    });
    if (_orderId != null) await _select(_orderId!);
  }

  /// The grid's column width and row height for the current tile size.
  /// `comfortable` is what this grid always used, unchanged.
  (double, double) get _tileGeometry => switch (_tileSize) {
    'compact' => (140.0, 160.0),
    'large' => (240.0, 270.0),
    _ => (180.0, 200.0),
  };

  Future<void> _select(int orderId) async {
    final lines = await _db.linesOf(orderId);
    final total = await _db.orderTotal(orderId);
    final paid = await _db.amountPaid(orderId);
    final match = _orders.where((o) => o['id'] == orderId);
    if (!mounted) return;
    setState(() {
      if (_orderId != orderId) _selected.clear();
      _orderId = orderId;
      _ticketNo = match.isEmpty
          ? _ticketNo
          : match.first['ticket_no'] as String;
      _lines = lines;
      _total = total;
      _paid = paid;
      _ticketDepartment = match.isEmpty
          ? _ticketDepartment
          : match.first['department_id'] as int?;
    });
  }

  double get _outstanding => _total - _paid;

  /// Start a ticket, having first asked what kind of service it is.
  ///
  /// It used to open one without asking, so every ticket ever written was a
  /// dine-in: the column allowed takeaway and delivery from the first schema
  /// and nothing could set it. A house doing deliveries had no way to say so,
  /// and no way to record where any of them were going.
  Future<void> _newOrder() async {
    // Only asked when there is a real choice. A house running one department
    // should never be made to confirm which one it is, every single ticket.
    int? departmentId;
    if (_departments.length > 1) {
      departmentId = await showDialog<int>(
        context: context,
        builder: (context) => SimpleDialog(
          title: const Text('Which part of the house?'),
          children: [
            for (final d in _departments)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, d['id'] as int),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text((d['name'] ?? '') as String),
                ),
              ),
          ],
        ),
      );
      if (departmentId == null) return;
    } else if (_departments.length == 1) {
      departmentId = _departments.single['id'] as int;
    }
    if (!mounted) return;

    final kind = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('What kind of order?'),
        children: [
          for (final k in const ['dine_in', 'takeaway', 'delivery'])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, k),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(RestaurantDatabase.kindLabel(k)),
              ),
            ),
        ],
      ),
    );
    if (kind == null) return;

    final result = await _db.openOrder(
      kind: kind,
      departmentId: departmentId,
      operator: Session.instance.username,
    );
    await _load();
    await _select(result.orderId);
    if (mounted) setState(() => _ticketNo = result.ticketNo);

    // Asked straight away rather than at settlement. The address is what the
    // kitchen ticket needs, and a rider cannot be sent to an address nobody
    // wrote down while the customer was still on the telephone.
    if (kind == 'delivery' && mounted) await _editDelivery(result.orderId);
  }

  /// Signs this ticket to a guest's room instead of taking money now.
  ///
  /// The guest says "put it on room 4" and settles once, on the way out. The
  /// ticket stays the bar's or the kitchen's -- only who pays it moves.
  Future<void> _chargeToRoom() async {
    _leaveFocus();
    final id = _orderId;
    if (id == null) return;

    final chosen = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Charge to which room?'),
        children: [
          for (final s in _staying)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, s['id'] as int),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text('Room ${s['room_number']} · ${s['guest_name']}'),
              ),
            ),
        ],
      ),
    );
    if (chosen == null) return;

    try {
      await _db.chargeToRoom(orderId: id, reservationId: chosen);
      await _load();
      _toast('Signed to the room. It is settled at check-out.');
    } on ArgumentError catch (e) {
      _toast(e.message.toString());
    }
  }

  /// Where a delivery is going, who is taking it, and what it costs.
  Future<void> _editDelivery(int orderId) async {
    final order = _orders.where((o) => o['id'] == orderId).firstOrNull;
    final agents = await _db.deliveryAgents();
    if (!mounted) return;

    final address = TextEditingController(
      text: (order?['delivery_address'] ?? '') as String,
    );
    final phone = TextEditingController(
      text: (order?['customer_phone'] ?? '') as String,
    );
    final fee = TextEditingController(
      text: order == null || ((order['delivery_fee'] ?? 0) as num) == 0
          ? ''
          : '${((order['delivery_fee'] ?? 0) as num).toDouble().round()}',
    );
    int? agentId;

    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: const Text('Delivery'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: address,
                  minLines: 2,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Address',
                    hintText: 'Where the rider is going',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: phone,
                  decoration: const InputDecoration(
                    labelText: 'Customer phone',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: fee,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Delivery fee',
                    helperText: 'Added to the bill, kept out of food sales',
                  ),
                ),
                const SizedBox(height: 12),
                if (agents.isEmpty)
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'No delivery agents yet. You can add them under Menu → '
                      'Delivery agents, or leave this and set it when the '
                      'rider takes it.',
                    ),
                  )
                else
                  DropdownButtonFormField<int?>(
                    initialValue: agentId,
                    decoration: const InputDecoration(labelText: 'Agent'),
                    items: [
                      const DropdownMenuItem(child: Text('Not assigned yet')),
                      for (final a in agents)
                        DropdownMenuItem(
                          value: a['id'] as int,
                          child: Text((a['name'] ?? '') as String),
                        ),
                    ],
                    onChanged: (v) => setLocal(() => agentId = v),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Later'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    if (saved != true) return;
    try {
      await _db.setDelivery(
        orderId: orderId,
        agentId: agentId,
        fee: double.tryParse(fee.text.trim()) ?? 0,
        address: address.text,
        phone: phone.text,
      );
      await _load();
    } on ArgumentError catch (e) {
      _toast(e.message.toString());
    }
  }

  Future<void> _add(Map<String, Object?> item) async {
    final id = _orderId;
    if (id == null) {
      // It used to return in silence: the waiter taps a dish, the screen does
      // nothing, and there is no way to tell a broken till from an unstarted
      // ticket.
      _toast('Start a ticket first — New ticket.');
      return;
    }
    if (item['available'] == 0) {
      _toast('${item['name']} is 86\u2019d.');
      return;
    }
    try {
      await _db.addLine(orderId: id, menuItemId: item['id'] as int);
      await _load();
    } on ArgumentError catch (e) {
      _toast(e.message.toString());
    }
  }

  Future<void> _send() async {
    _leaveFocus();
    final id = _orderId;
    if (id == null) return;
    try {
      await _db.sendToKitchen(id);
      await _load();
      _toast('Sent to the kitchen');
    } on ArgumentError catch (e) {
      _toast(e.message.toString());
    }
  }

  /// Print what the table owes, in whichever of the twenty designs the house
  /// chose under Settings.
  ///
  /// Deliberately available before settling as well as after. The document a
  /// table is handed to check is the same document, and printing it only at
  /// the end means a diner querying a dish has nothing to point at.
  Future<void> _printBill() async {
    _leaveFocus();
    final id = _orderId;
    if (id == null) return;

    final orders = await _db.openOrders();
    final order = orders.where((o) => o['id'] == id).firstOrNull;
    if (order == null) return;

    final outstanding = await _db.amountOutstanding(id);
    final doc = await BillBuilder.bill(
      order: order,
      lines: await _db.linesOf(id),
      payments: await _db.paymentsOf(id),
      total: _total,
      outstanding: outstanding,
      operator: Session.instance.username,
    );
    final bytes = await BillBuilder.render(doc);
    await Printing.layoutPdf(onLayout: (_) async => Uint8List.fromList(bytes));
  }

  Future<void> _settle({double? amount}) async {
    _leaveFocus();
    final id = _orderId;
    if (id == null) return;
    try {
      final taken = await _db.settle(
        orderId: id,
        method: _method,
        operator: Session.instance.username,
        amount: amount,
      );
      final closed =
          await _db.amountOutstanding(id) <=
          RestaurantDatabase.settlementEpsilon;
      if (closed) {
        setState(() {
          _orderId = null;
          _lines = const [];
          _total = 0;
          _paid = 0;
          _selected.clear();
          // Nothing left to look at -- back to ordering, not an empty ticket.
          _ticketDetailOpen = false;
        });
        await _load();
        _toast('Settled $_ticketNo \u2014 $taken');
      } else {
        await _load();
        _toast('Took $taken');
      }
    } on ArgumentError catch (e) {
      _toast(e.message.toString());
    }
  }

  /// Moves the ticked lines onto a ticket of their own.
  Future<void> _split() async {
    final id = _orderId;
    if (id == null) return;
    try {
      final fresh = await _db.splitOrder(
        orderId: id,
        lineIds: _selected.toList(),
        operator: Session.instance.username,
      );
      _selected.clear();
      await _load();
      await _select(fresh.orderId);
      _toast('Split onto ${fresh.ticketNo}');
    } on ArgumentError catch (e) {
      _toast(e.message.toString());
    }
  }

  /// Two tables pushed together, or a party that arrived in shifts.
  Future<void> _merge() async {
    final id = _orderId;
    if (id == null) return;
    final others = _orders.where((o) => o['id'] != id).toList();
    if (others.isEmpty) {
      _toast('There is no other open ticket to merge.');
      return;
    }

    final chosen = await showDialog<int>(
      context: context,
      builder: (context) => GlassDialog(
        title: 'Merge into $_ticketNo',
        icon: Icons.merge_type,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final o in others)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: GlassDialogButton(
                  label:
                      '${o['ticket_no']}  \u00b7  '
                      '${((o['total'] ?? 0) as num).toDouble().toStringAsFixed(0)}',
                  onPressed: () => Navigator.of(context).pop(o['id'] as int),
                ),
              ),
          ],
        ),
        actions: [
          GlassDialogButton(
            label: 'Cancel',
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
    if (chosen == null) return;

    try {
      await _db.mergeOrders(
        intoOrderId: id,
        fromOrderId: chosen,
        operator: Session.instance.username,
      );
      await _load();
      _toast('Merged');
    } on ArgumentError catch (e) {
      _toast(e.message.toString());
    }
  }

  /// Splitting the bill by cover rather than by item.
  ///
  /// Shares are taken one at a time, which is how it happens at a table — the
  /// ticket closes when they add up, and the shares are recomputed from what
  /// is still outstanding so a change of mind halfway through still balances.
  Future<void> _splitEvenly() async {
    _leaveFocus();
    final id = _orderId;
    if (id == null) return;
    var ways = 2;

    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          final outstanding = _outstanding;
          final shares = RestaurantDatabase.evenShares(outstanding, ways);
          return GlassDialog(
            title: 'Split evenly',
            icon: Icons.groups,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${outstanding.toStringAsFixed(0)} outstanding',
                  style: GlassLiquidTheme.caption.copyWith(
                    color: GlassLiquidTheme.textTertiary,
                  ),
                ),
                const SizedBox(height: GlassLiquidTheme.spacingMedium),
                Wrap(
                  spacing: 8,
                  children: [
                    for (var n = 2; n <= 8; n++)
                      GlassDialogButton(
                        label: '$n',
                        primary: n == ways,
                        onPressed: () => setDialogState(() => ways = n),
                      ),
                  ],
                ),
                const SizedBox(height: GlassLiquidTheme.spacingMedium),
                Text(
                  // The rounding remainder lands on the last share on purpose,
                  // rather than in whatever rounding mode happened to apply.
                  shares.map((s) => s.toStringAsFixed(0)).join('  +  '),
                  style: GlassLiquidTheme.bodyMedium.copyWith(
                    color: GlassLiquidTheme.textPrimary,
                  ),
                ),
              ],
            ),
            actions: [
              GlassDialogButton(
                label: 'Close',
                onPressed: () => Navigator.of(context).pop(),
              ),
              GlassDialogButton(
                label: 'Take one share',
                primary: true,
                onPressed: () async {
                  await _settle(amount: shares.first);
                  if (!context.mounted) return;
                  if (_orderId != id) {
                    Navigator.of(context).pop(); // ticket closed
                  } else {
                    setDialogState(() {});
                  }
                },
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _totalRow(String label, String amount, {bool muted = false}) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Text(
        label,
        style: GoogleFonts.poppins(
          fontWeight: muted ? FontWeight.w400 : FontWeight.w600,
          fontSize: muted ? 13 : 14,
          color: muted
              ? GlassLiquidTheme.textTertiary
              : GlassLiquidTheme.textPrimary,
        ),
      ),
      Text(
        amount,
        style: GoogleFonts.poppins(
          fontWeight: muted ? FontWeight.w400 : FontWeight.w600,
          fontSize: muted ? 13 : 14,
          color: muted
              ? GlassLiquidTheme.textTertiary
              : GlassLiquidTheme.textPrimary,
        ),
      ),
    ],
  );

  /// Bring the ticket back. Called from every path that moves money or fires
  /// the order, because that is the moment the ticket is the thing worth
  /// looking at -- and asking a waiter mid-service to remember a key is asking
  /// them to send an order they cannot see.
  void _leaveFocus() {
    if (_focus && mounted) setState(() => _focus = false);
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final currency = PosConfig.instance.profile.currency;
    final money = NumberFormat.currency(symbol: '$currency ', decimalDigits: 0);

    if (_ticketDetailOpen && _orderId != null) {
      return _ticketDetailScreen(money);
    }

    return ScreenShortcuts(
      actions: [
        PosAction(
          activator: const SingleActivator(LogicalKeyboardKey.f11),
          label: _focus ? 'Show tickets' : 'Focus menu',
          onInvoke: () => setState(() => _focus = !_focus),
        ),
      ],
      child: GlassScreen(
        header: GlassHeader(
          icon: Icons.point_of_sale,
          title: 'Order Terminal',
          pill: _focus ? 'menu' : '${_orders.length} open',
          actions: [
            GlassActionButton(
              icon: _focus ? Icons.close_fullscreen : Icons.open_in_full,
              label: _focus ? 'Show tickets' : 'Focus menu',
              onPressed: () => setState(() => _focus = !_focus),
            ),
            GlassActionButton(
              icon: Icons.add,
              label: 'New ticket',
              onPressed: _newOrder,
            ),
          ],
        ),
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Open tickets
                  //
                  // A fixed width, not a share of the row: the menu is what
                  // this screen is for now that the current ticket keeps a
                  // summary card rather than a pane of its own, and a share
                  // would just hand some of that width straight back.
                  //
                  // In focus it is not drawn at all, empty or not.
                  if (_focus)
                    const SizedBox.shrink()
                  else if (_orders.isEmpty)
                    const SizedBox(
                      width: _kEmptyPaneWidth,
                      child: GlassEmptyState(
                        icon: Icons.receipt_outlined,
                        title: 'No open tickets',
                        subtitle: 'Start one with New ticket.',
                      ),
                    )
                  else
                    SizedBox(
                      width: _kTicketsPaneWidth,
                      child: ListView.builder(
                        itemCount: _orders.length,
                        itemBuilder: (context, i) {
                          final o = _orders[i];
                          return GlassListCard(
                            title: (o['ticket_no'] ?? '') as String,
                            subtitle:
                                '${o['table_label'] ?? RestaurantDatabase.kindLabel((o['kind'] ?? '') as String)} · '
                                '${money.format(((o['total'] ?? 0) as num).toDouble())}',
                            chips: [
                              GlassChip(
                                label: RestaurantDatabase.statusLabel(
                                  (o['status'] ?? '') as String,
                                ),
                                color: switch (o['status']) {
                                  // The one the waiter is being asked to act
                                  // on, so it is the one that shouts.
                                  'ready' => GlassLiquidTheme.success,
                                  'sent' => GlassLiquidTheme.accentBlue,
                                  'served' => GlassLiquidTheme.accentPurple,
                                  _ => GlassLiquidTheme.textTertiary,
                                },
                              ),
                              // Only on deliveries, and only to say the one
                              // thing that stops the order going out: that
                              // nobody has written down where it goes.
                              if (o['kind'] == 'delivery')
                                GlassChip(
                                  label:
                                      ((o['delivery_address'] ?? '') as String)
                                          .trim()
                                          .isEmpty
                                      ? 'No address'
                                      : (o['delivery_agent'] ?? 'Unassigned')
                                            as String,
                                  color:
                                      ((o['delivery_address'] ?? '') as String)
                                          .trim()
                                          .isEmpty
                                      ? GlassLiquidTheme.warning
                                      : GlassLiquidTheme.textTertiary,
                                ),
                            ],
                            onTap: () => _select(o['id'] as int),
                          );
                        },
                      ),
                    ),
                  if (!_focus)
                    const SizedBox(width: GlassLiquidTheme.spacingMedium),
                  // Menu -- the whole rest of the row now, since the current
                  // ticket keeps a card here rather than a pane of its own.
                  Expanded(
                    child: GlassPanel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Menu',
                            style: GoogleFonts.poppins(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: GlassLiquidTheme.textPrimary,
                            ),
                          ),
                          const SizedBox(height: GlassLiquidTheme.spacingSmall),
                          // The current ticket, reduced to what fits on one
                          // line. Tapping it is how the full ticket -- split,
                          // merge, settle, print, charge to a room -- is
                          // reached; see _ticketDetailScreen.
                          if (_orderId != null) ...[
                            _TicketSummaryCard(
                              ticketNo: _ticketNo ?? '',
                              itemCount: _lines.length,
                              total: money.format(_total),
                              outstanding: _paid > 0
                                  ? money.format(_outstanding)
                                  : null,
                              onTap: () =>
                                  setState(() => _ticketDetailOpen = true),
                            ),
                            const SizedBox(
                              height: GlassLiquidTheme.spacingSmall,
                            ),
                          ],
                          Expanded(
                            child: _menuForTicket.isEmpty
                                ? Text(
                                    'Add dishes on the Menu screen.',
                                    style: GoogleFonts.poppins(
                                      fontSize: 13,
                                      color: GlassLiquidTheme.textTertiary,
                                    ),
                                  )
                                : _anyPictures
                                // Picture-led, because a waiter with a
                                // customer waiting recognises a dish by
                                // sight long before they read its name.
                                ? GridView.builder(
                                    gridDelegate:
                                        SliverGridDelegateWithMaxCrossAxisExtent(
                                          maxCrossAxisExtent: _tileGeometry.$1,
                                          mainAxisExtent: _tileGeometry.$2,
                                          crossAxisSpacing: 10,
                                          mainAxisSpacing: 10,
                                        ),
                                    itemCount: _menuForTicket.length,
                                    itemBuilder: (context, i) {
                                      final m = _menuForTicket[i];
                                      final off = m['available'] == 0;
                                      return SaleTile(
                                        name: (m['name'] ?? '') as String,
                                        imagePath: m['image_path'] as String?,
                                        price: money.format(
                                          ((m['price'] ?? 0) as num).toDouble(),
                                        ),
                                        // '86' is what a kitchen calls a
                                        // dish it has run out of, and it is
                                        // what the list said before this.
                                        footnote: off
                                            ? '86 — off tonight'
                                            : null,
                                        footnoteColor: GlassLiquidTheme.warning,
                                        enabled: _orderId != null && !off,
                                        onTap: () => _add(m),
                                      );
                                    },
                                  )
                                : ListView.builder(
                                    itemCount: _menuForTicket.length,
                                    itemBuilder: (context, i) {
                                      final m = _menuForTicket[i];
                                      final off = m['available'] == 0;
                                      return ListTile(
                                        dense: true,
                                        enabled: _orderId != null && !off,
                                        title: Text(
                                          (m['name'] ?? '') as String,
                                          style: GoogleFonts.poppins(
                                            fontSize: 13,
                                            color: off
                                                ? GlassLiquidTheme.textTertiary
                                                : GlassLiquidTheme.textPrimary,
                                            decoration: off
                                                ? TextDecoration.lineThrough
                                                : null,
                                          ),
                                        ),
                                        trailing: Text(
                                          off
                                              ? '86'
                                              : money.format(
                                                  ((m['price'] ?? 0) as num)
                                                      .toDouble(),
                                                ),
                                          style: GoogleFonts.poppins(
                                            fontSize: 12,
                                            color:
                                                GlassLiquidTheme.textTertiary,
                                          ),
                                        ),
                                        onTap: () => _add(m),
                                      );
                                    },
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  /// The full ticket, in place of the terminal rather than beside it.
  ///
  /// Everything here used to sit in a pane the terminal kept open at all
  /// times, whether or not there was a ticket worth showing. It is reached
  /// from the summary card and left the same three ways a person actually
  /// leaves a ticket at a counter: the back arrow, the "Order more" button,
  /// or settling it in full, which closes this on its own -- see _settle.
  Widget _ticketDetailScreen(NumberFormat money) {
    return GlassScreen(
      header: GlassHeader(
        icon: Icons.receipt_long,
        title: _ticketNo ?? 'Ticket',
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Order more',
          onPressed: () => setState(() => _ticketDetailOpen = false),
        ),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: GlassPanel(
            child: Column(
              // Hugs the ticket rather than the screen. Stretched, a
              // two-line ticket left a hand's depth of empty panel below
              // Order more.
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Sized to the lines it has, not to the screen. Expanded
                // held a two-line ticket's buttons a third of a metre below
                // its items with nothing in between.
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final l in _lines)
                        _TicketLine(
                          // The line's own name, never the menu's: it was
                          // copied when the order was placed so a later
                          // menu edit cannot rewrite what was charged. Only
                          // the picture is read live.
                          name: (l['name'] ?? '') as String,
                          imagePath: l['image_path'] as String?,
                          label:
                              '${((l['quantity'] ?? 1) as num).toStringAsFixed(0)}× ${l['name']}',
                          amount: money.format(
                            ((l['unit_price'] ?? 0) as num).toDouble() *
                                ((l['quantity'] ?? 1) as num).toDouble(),
                          ),
                          selected: _selected.contains(l['id'] as int),
                          onTap: () => setState(() {
                            final id = l['id'] as int;
                            if (!_selected.remove(id)) {
                              _selected.add(id);
                            }
                          }),
                        ),
                    ],
                  ),
                ),
                const Divider(),
                _totalRow('Total', money.format(_total)),
                if (_paid > 0) ...[
                  _totalRow('Paid so far', money.format(_paid), muted: true),
                  _totalRow('Outstanding', money.format(_outstanding)),
                ],
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                Row(
                  children: [
                    Expanded(
                      child: GlassButton(
                        // Enabled only when some but not all lines are
                        // ticked: moving everything is a rename, not a split.
                        onPressed:
                            _selected.isEmpty ||
                                _selected.length == _lines.length
                            ? null
                            : _split,
                        child: Text(
                          _selected.isEmpty
                              ? 'Split off items'
                              : 'Split off ${_selected.length}',
                        ),
                      ),
                    ),
                    const SizedBox(width: GlassLiquidTheme.spacingSmall),
                    Expanded(
                      child: GlassButton(
                        onPressed: _merge,
                        child: const Text('Merge in'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                GlassButton(
                  backgroundColor: GlassLiquidTheme.accentBlue,
                  onPressed: _send,
                  child: const Text('Send to kitchen'),
                ),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                GlassSegmented<String>(
                  selected: _method,
                  options: const [
                    ('cash', 'Cash', Icons.payments),
                    ('mobile', 'Mobile', Icons.phone_android),
                    ('bank', 'Bank', Icons.account_balance),
                  ],
                  onChanged: (v) => setState(() => _method = v),
                ),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                Row(
                  children: [
                    Expanded(
                      child: GlassButton(
                        backgroundColor: GlassLiquidTheme.success,
                        onPressed: _settle,
                        child: Text(
                          _paid > 0 ? 'Settle the rest' : 'Settle bill',
                        ),
                      ),
                    ),
                    const SizedBox(width: GlassLiquidTheme.spacingSmall),
                    Expanded(
                      child: GlassButton(
                        onPressed: _splitEvenly,
                        child: const Text('Split evenly'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                GlassButton(
                  onPressed: _printBill,
                  child: const Text('Print bill'),
                ),
                if (_staying.isNotEmpty) ...[
                  const SizedBox(height: GlassLiquidTheme.spacingSmall),
                  GlassButton(
                    onPressed: _chargeToRoom,
                    child: const Text('Charge to a room'),
                  ),
                ],
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                GlassButton(
                  onPressed: () => setState(() => _ticketDetailOpen = false),
                  child: const Text('Order more'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One line on the ticket, tickable so it can be moved to a split bill.
class _TicketLine extends StatelessWidget {
  const _TicketLine({
    required this.name,
    required this.label,
    required this.amount,
    required this.selected,
    required this.onTap,
    this.imagePath,
  });

  /// The dish alone, for the thumbnail and its initials. [label] carries the
  /// quantity as well, which would give the wrong letters.
  final String name;
  final String? imagePath;

  final String label;
  final String amount;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusSmall),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        decoration: BoxDecoration(
          color: selected
              ? GlassLiquidTheme.accentBlue.withValues(alpha: 0.22)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusSmall),
        ),
        child: Row(
          children: [
            Icon(
              selected
                  ? Icons.check_box_rounded
                  : Icons.check_box_outline_blank_rounded,
              size: 16,
              color: selected
                  ? GlassLiquidTheme.accentBlue
                  : GlassLiquidTheme.textTertiary,
            ),
            const SizedBox(width: 8),
            // Small on purpose: the ticket is read for its money, and the
            // thumbnail is here to catch a wrong tap before the bill closes,
            // not to be browsed.
            PictureTile(name: name, path: imagePath, size: 26),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                style: GoogleFonts.poppins(
                  fontSize: 13,
                  color: GlassLiquidTheme.textSecondary,
                ),
              ),
            ),
            Text(
              amount,
              style: GoogleFonts.poppins(
                fontSize: 13,
                color: GlassLiquidTheme.textTertiary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The current ticket, reduced to what fits on one line: its number, how
/// many items, and what it comes to. Tapping it is how a waiter reaches the
/// full ticket -- split, merge, settle, print, charge to a room -- since it
/// no longer keeps a pane of its own the rest of the time; see
/// [_OrderTerminalScreenState._ticketDetailScreen].
class _TicketSummaryCard extends StatelessWidget {
  const _TicketSummaryCard({
    required this.ticketNo,
    required this.itemCount,
    required this.total,
    required this.outstanding,
    required this.onTap,
  });

  final String ticketNo;
  final int itemCount;
  final String total;

  /// What is still owing, already formatted, or null once the ticket is
  /// paid in full -- the same "nothing to add" rule [_totalRow] follows.
  final String? outstanding;

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusMedium),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          // Neutral fill. A blue wash across a full-width card read as a
          // navy band; the accent now lives on the icon and the edge, which
          // is enough to say "tap me" without colouring the whole strip.
          color: GlassLiquidTheme.surfaceChip,
          borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusMedium),
          border: Border.all(
            color: GlassLiquidTheme.accentBlue.withValues(alpha: 0.45),
          ),
        ),
        child: Row(
          children: [
            Icon(
              Icons.receipt_long,
              size: 18,
              color: GlassLiquidTheme.accentBlue,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    ticketNo,
                    style: GoogleFonts.poppins(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: GlassLiquidTheme.textPrimary,
                    ),
                  ),
                  Text(
                    '$itemCount item${itemCount == 1 ? '' : 's'}',
                    style: GoogleFonts.poppins(
                      fontSize: 11,
                      color: GlassLiquidTheme.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  total,
                  style: GoogleFonts.poppins(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: GlassLiquidTheme.textPrimary,
                  ),
                ),
                if (outstanding != null)
                  Text(
                    '$outstanding owing',
                    style: GoogleFonts.poppins(
                      fontSize: 11,
                      color: GlassLiquidTheme.warning,
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 8),
            Icon(
              Icons.chevron_right,
              size: 18,
              color: GlassLiquidTheme.textTertiary,
            ),
          ],
        ),
      ),
    );
  }
}
