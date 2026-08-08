import 'dart:async';

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../config/pos_config.dart';
import '../db/pos_database.dart';
import '../models/models.dart';
import '../services/cloud_sync.dart';
import '../services/ledger.dart';
import '../services/receipt_service.dart';
import '../theme/glass_liquid_theme.dart';
import '../widgets/glass_ui.dart';
import '../widgets/receipt_preview.dart';
import '../widgets/send_receipt_sheet.dart';

/// Active checkout: search or scan products, take cash / mobile / loan.
/// Change due is auto-calculated so workers never give back wrong change.
class PosTerminalScreen extends StatefulWidget {
  const PosTerminalScreen({super.key});

  @override
  State<PosTerminalScreen> createState() => _PosTerminalScreenState();
}

class _PosTerminalScreenState extends State<PosTerminalScreen> {
  final _money = NumberFormat('#,##0');
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  List<Product> _results = [];
  final List<CartItem> _cart = [];

  String _channel = 'cash';
  // How a card / mobile-money payment was actually taken. Cash and loan sales
  // ignore this; card and mobile record it so QR and contactless takings are
  // distinguishable on the receipt and in the books.
  String _payMethod = 'Contactless';
  // Checkout discount — a value in currency, or a percentage of the subtotal
  // when [_discountPct] is on. Capped so the sale can never fall below the
  // combined limit price of the goods (the pharmacy's floor).
  final _discount = TextEditingController(text: '0');
  bool _discountPct = false;
  // Split payment — settle one sale with more than one tender. When on, the
  // channel button is ignored and these three amounts must add up to the total.
  bool _split = false;
  final _splitCash = TextEditingController(text: '0');
  final _splitCard = TextEditingController(text: '0');
  final _splitMobile = TextEditingController(text: '0');
  final _cashReceived = TextEditingController();
  // Loan fields — customer name and 10-digit contact are compulsory.
  final _loanCustomer = TextEditingController();
  final _loanContact = TextEditingController();
  final _loanCashNow = TextEditingController(text: '0');
  DateTime? _pledgedDate;
  bool _busy = false;

  // The last receipt printed on this terminal, kept so the worker can pull it
  // back up after the dialog is closed. Older ones live in the Sales Ledger.
  Uint8List? _lastReceipt;
  String? _lastReceiptNo;

  /// Cart value before any discount.
  double get _subtotal => _cart.fold(0.0, (a, c) => a + c.total);

  /// The lowest the sale may be discounted to — every line at its limit price.
  double get _limitFloor =>
      _cart.fold(0.0, (a, c) => a + c.qty * c.product.limitPrice);

  /// The discount actually applied, in currency, after capping at the floor.
  double get _discountValue {
    final raw = double.tryParse(_discount.text.replaceAll(',', '')) ?? 0;
    if (raw <= 0) return 0;
    final v = _discountPct ? _subtotal * (raw / 100) : raw;
    final maxAllowed = (_subtotal - _limitFloor).clamp(0.0, _subtotal);
    return v.clamp(0.0, maxAllowed);
  }

  /// What the customer actually owes.
  double get _total => _subtotal - _discountValue;

  double _amt(TextEditingController c) =>
      double.tryParse(c.text.replaceAll(',', '')) ?? 0;

  double get _splitAllocated =>
      _amt(_splitCash) + _amt(_splitCard) + _amt(_splitMobile);

  double get _splitRemaining => _total - _splitAllocated;

  /// The non-zero tender legs of a split payment, snapped so they sum to the
  /// total exactly — otherwise sub-unit rounding (e.g. from a % discount) would
  /// leave the books unbalanced.
  List<({String channel, double amount})> get _splitTenders {
    final legs = <({String channel, double amount})>[
      for (final t in [
        ('cash', _amt(_splitCash)),
        ('card', _amt(_splitCard)),
        ('mobile', _amt(_splitMobile)),
      ])
        if (t.$2 > 0) (channel: t.$1, amount: t.$2),
    ];
    if (legs.isEmpty) return legs;
    final sum = legs.fold<double>(0, (a, l) => a + l.amount);
    final residual = _total - sum;
    if (residual.abs() > 0.0001) {
      final last = legs.removeLast();
      legs.add((channel: last.channel, amount: last.amount + residual));
    }
    return legs;
  }

  double get _changeDue {
    final received =
        double.tryParse(_cashReceived.text.replaceAll(',', '')) ?? 0;
    final change = received - _total;
    return change > 0 ? change : 0;
  }

  double get _loanBalance {
    final paid = double.tryParse(_loanCashNow.text.replaceAll(',', '')) ?? 0;
    final bal = _total - paid;
    return bal > 0 ? bal : 0;
  }

  /// Tender methods offered for the selected channel — card is tapped, dipped
  /// or keyed; mobile money is a QR scan or a push prompt.
  List<String> get _methodOptions => _channel == 'card'
      ? const ['Contactless', 'Chip', 'Manual']
      : const ['QR code', 'Push', 'Manual'];

  /// Keep [_payMethod] valid whenever the channel changes.
  void _selectChannel(String channel) {
    setState(() {
      _channel = channel;
      if (channel == 'loan') _split = false; // credit sales can't be split
      if (channel == 'card' || channel == 'mobile') {
        _payMethod = _methodOptions.first;
      }
    });
  }

  Future<void> _query(String text) async {
    final d = await PosDatabase.instance.db;
    final t = text.trim();
    List<Map<String, dynamic>> rows;
    if (t.isEmpty) {
      rows = await d.query(
        'products',
        where: 'active = 1',
        orderBy: 'name',
        limit: 30,
      );
    } else {
      // A barcode scanner types the code + Enter into the same box, so exact
      // barcode hits are checked first, then name search.
      rows = await d.query(
        'products',
        where: 'active = 1 AND barcode = ?',
        whereArgs: [t],
      );
      if (rows.isNotEmpty && PosConfig.instance.profile.barcodeScanner) {
        _addToCart(Product.fromRow(rows.first));
        _search.clear();
        _searchFocus.requestFocus();
        await _query('');
        return;
      }
      rows = await d.query(
        'products',
        where: 'active = 1 AND (name LIKE ? OR category LIKE ? OR tag LIKE ?)',
        whereArgs: ['%$t%', '%$t%', '%$t%'],
        orderBy: 'name',
        limit: 30,
      );
    }
    // Sales ledger: a product only appears for the staff allowed to sell it.
    setState(
      () => _results = rows
          .map(Product.fromRow)
          .where((p) => p.sellableBy(Session.instance))
          .toList(),
    );
  }

  void _addToCart(Product p) {
    // Pharmacy rule: expired medicines can never be sold.
    if (p.expired) {
      _toast('${p.name} is EXPIRED and cannot be sold');
      return;
    }
    if (!p.sellableBy(Session.instance)) {
      _toast('You are not on the sales ledger for ${p.name}');
      return;
    }
    if (p.stockCount <= 0) {
      _toast('${p.name} is out of stock');
      return;
    }
    setState(() {
      final existing = _cart.where((c) => c.product.id == p.id);
      if (existing.isNotEmpty) {
        if (existing.first.qty + 1 > p.stockCount) {
          _toast('Only ${_money.format(p.stockCount)} in stock');
          return;
        }
        existing.first.qty += 1;
      } else {
        _cart.add(CartItem(p, 1));
      }
    });
  }

  Future<void> _checkout() async {
    if (_cart.isEmpty) return _toast('Cart is empty');
    if (_split && _channel != 'loan') {
      if (_total <= 0) return _toast('Nothing to pay');
      if (_splitRemaining.abs() >= 1) {
        return _toast('Split payments must add up to the total');
      }
    } else if (_channel != 'loan') {
      // Only physical cash needs a "received" amount and change. Card and
      // mobile money settle at the exact total, so there is nothing to check.
      if (_channel == 'cash') {
        final received =
            double.tryParse(_cashReceived.text.replaceAll(',', '')) ?? 0;
        if (received < _total) {
          return _toast('Cash received is less than the total');
        }
      }
    } else {
      if (_loanCustomer.text.trim().isEmpty) {
        return _toast('Customer name is required for a loan sale');
      }
      final contactError = validateContact(_loanContact.text);
      if (contactError != null) return _toast(contactError);
      if (_pledgedDate == null) {
        return _toast('Select the pledged repayment date');
      }
    }

    setState(() => _busy = true);
    try {
      final d = await PosDatabase.instance.db;
      final s = Session.instance;
      final receiptNo = await PosDatabase.instance.nextReceiptNo();
      final now = DateTime.now();
      final saleChannel = (_split && _channel != 'loan') ? 'split' : _channel;
      // What actually landed in the till/settlement account for this sale.
      final received = switch (saleChannel) {
        'loan' => double.tryParse(_loanCashNow.text.replaceAll(',', '')) ?? 0,
        'cash' => double.tryParse(_cashReceived.text.replaceAll(',', '')) ?? 0,
        _ => _total, // card / mobile / split settle at the exact total
      };
      final changeDue = saleChannel == 'cash' ? _changeDue : 0.0;
      final payMethod = (saleChannel == 'card' || saleChannel == 'mobile')
          ? _payMethod
          : '';

      final saleId = await d.insert('sales', {
        'receipt_no': receiptNo,
        'at': now.toIso8601String(),
        'operator': s.username,
        'channel': saleChannel,
        'total': _total,
        'cash_received': received,
        'change_due': changeDue,
        'pay_method': payMethod,
        'discount': _discountValue,
        // Operator's commission on this sale, frozen at their current rate.
        'commission': _total * (s.commissionRate / 100),
      });
      if (saleChannel == 'split') {
        for (final t in _splitTenders) {
          await d.insert('sale_payments', {
            'sale_id': saleId,
            'channel': t.channel,
            'method': '',
            'amount': t.amount,
          });
        }
      }
      for (final c in _cart) {
        await d.insert('sale_items', {
          'sale_id': saleId,
          'product_id': c.product.id,
          'name': c.product.name,
          'qty': c.qty,
          'unit_price': c.product.retailPrice,
          'total': c.total,
          // Kept on the sale so a reprint shows the batch actually sold.
          'batch_no': c.product.batchNo,
          'expiry_date': c.product.expiryDate?.toIso8601String(),
        });
        await d.rawUpdate(
          'UPDATE products SET stock_count = stock_count - ? WHERE id = ?',
          [c.qty, c.product.id],
        );
        await d.insert('stock_moves', {
          'product_id': c.product.id,
          'flow': 'out',
          'volume': c.qty,
          'unit_cost': c.product.retailPrice,
          'operator': s.username,
          'reason': 'sale $receiptNo',
          'at': now.toIso8601String(),
        });
      }
      if (saleChannel == 'loan') {
        await d.insert('loans', {
          'sale_id': saleId,
          'customer_name': _loanCustomer.text.trim(),
          'contact': _loanContact.text.trim(),
          'cash_paid': received,
          'balance': _loanBalance,
          'pledged_date': _pledgedDate!.toIso8601String(),
          'status': _loanBalance <= 0 ? 'cleared' : 'open',
          'at': now.toIso8601String(),
        });
      }
      await PosDatabase.instance.audit(
        s.username,
        'sale',
        '$receiptNo $saleChannel total=$_total',
      );

      // The invisible backend: one completed sale posts itself to the books —
      // cash/receivable in, revenue and VAT out, goods off inventory into COGS.
      final costOfGoods = _cart.fold(
        0.0,
        (a, c) => a + c.qty * c.product.buyingCost,
      );
      await Ledger.postSale(
        receiptNo: receiptNo,
        channel: saleChannel,
        total: _total,
        costOfGoods: costOfGoods,
        operator: s.username,
        cashNow: saleChannel == 'loan' ? received : 0,
        tenders: saleChannel == 'split' ? _splitTenders : null,
        at: now,
      );

      final bytes = await ReceiptService.build(
        receiptNo: receiptNo,
        at: now,
        operator: s.username,
        channel: saleChannel,
        payMethod: payMethod,
        items: List.of(_cart),
        subtotal: _subtotal,
        discount: _discountValue,
        total: _total,
        cashReceived: received,
        changeDue: changeDue,
        splitLines: saleChannel == 'split' ? _splitTenders : const [],
        loanCustomer: saleChannel == 'loan' ? _loanCustomer.text.trim() : null,
        loanBalance: _loanBalance,
      );
      // The sale is banked either way — the receipt is now something the
      // worker looks at first and prints when they choose to.
      _lastReceipt = bytes;
      _lastReceiptNo = receiptNo;
      if (mounted) {
        await showReceiptPreview(context, bytes: bytes, receiptNo: receiptNo);
      }

      // Summary captured now, before the cart is cleared, for an SMS receipt.
      final profile = PosConfig.instance.profile;
      final smsSummary =
          '${profile.companyName}: Receipt $receiptNo, ${profile.currency} ${_money.format(_total)}. Thank you.';

      setState(() {
        _cart.clear();
        _cashReceived.clear();
        _discount.text = '0';
        _discountPct = false;
        _split = false;
        _splitCash.text = '0';
        _splitCard.text = '0';
        _splitMobile.text = '0';
        _loanCustomer.clear();
        _loanContact.clear();
        _loanCashNow.text = '0';
        _pledgedDate = null;
        _channel = 'cash';
      });
      _toast('Sale $receiptNo completed');
      // Mirror the new sale up to Neon in the background (no-op when offline).
      unawaited(CloudSync.instance.pushQuietly());
      await _query(_search.text);
      // Offer to send the receipt to the customer (they can just cancel).
      if (mounted) {
        await showSendReceiptSheet(
          context,
          receiptNo: receiptNo,
          buildPdf: () async => bytes,
          smsText: smsSummary,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  /// A right-aligned money line (Subtotal / Discount / TOTAL).
  Widget _sumRow(
    String label,
    double amount, {
    bool bold = false,
    Color? color,
  }) {
    final cur = PosConfig.instance.profile.currency;
    return _SummaryRow(
      label: label,
      value: '$cur ${_money.format(amount)}',
      emphasise: bold,
      valueColor: color,
    );
  }

  /// The "split across methods" switch.
  Widget _splitToggle() => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Row(
      children: [
        const Icon(Icons.call_split, size: 16, color: Colors.white70),
        const SizedBox(width: 8),
        const Expanded(
          child: Text(
            'Split across methods',
            style: TextStyle(color: Colors.white70, fontSize: 13),
          ),
        ),
        Switch(value: _split, onChanged: (v) => setState(() => _split = v)),
      ],
    ),
  );

  /// Cash / card / mobile amount fields plus the running remainder.
  Widget _splitEditor() {
    final cur = PosConfig.instance.profile.currency;
    final settled = _splitRemaining.abs() < 1;
    return Column(
      children: [
        _splitField('Cash', _splitCash),
        const SizedBox(height: 8),
        _splitField('Card', _splitCard),
        const SizedBox(height: 8),
        _splitField('Mobile', _splitMobile),
        const SizedBox(height: 10),
        _SummaryRow(
          label: settled ? 'Fully settled' : 'Remaining',
          value: '$cur ${_money.format(_splitRemaining)}',
          emphasise: true,
          valueColor: settled ? Colors.greenAccent : Colors.orangeAccent,
        ),
      ],
    );
  }

  Widget _splitField(String label, TextEditingController c) => TextField(
    controller: c,
    keyboardType: TextInputType.number,
    onChanged: (_) => setState(() {}),
    decoration: InputDecoration(
      labelText: label,
      isDense: true,
      border: const OutlineInputBorder(),
    ),
  );

  @override
  void initState() {
    super.initState();
    _query('');
  }

  @override
  Widget build(BuildContext context) {
    final scanner = PosConfig.instance.profile.barcodeScanner;
    return GlassScreen(
      header: GlassHeader(
        icon: Icons.point_of_sale,
        title: 'POS Terminal',
        pill: '${_results.length} medicines',
        actions: [
          if (_lastReceipt != null)
            GlassActionButton(
              icon: FontAwesomeIcons.receipt,
              label: 'Last receipt · $_lastReceiptNo',
              onPressed: () => showReceiptPreview(
                context,
                bytes: _lastReceipt!,
                receiptNo: _lastReceiptNo!,
              ),
            ),
        ],
      ),
      search: GlassSearchBar(
        controller: _search,
        focusNode: _searchFocus,
        autofocus: true,
        hintText: scanner
            ? 'Scan barcode or search medicine...'
            : 'Search medicine...',
        onChanged: _query,
        onSubmitted: _query,
      ),
      child: Row(
        children: [
          // Product picker
          Expanded(
            flex: 3,
            child: _results.isEmpty
                ? const GlassEmptyState(
                    icon: FontAwesomeIcons.boxesStacked,
                    title: 'No medicines found',
                    subtitle:
                        'Try a different search, or add stock in Inventory',
                  )
                : GridView.builder(
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 210,
                          mainAxisExtent: 100,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12,
                        ),
                    itemCount: _results.length,
                    itemBuilder: (_, i) {
                      final p = _results[i];
                      return _ProductTile(
                        product: p,
                        money: _money,
                        currency: PosConfig.instance.profile.currency,
                        onTap: () => _addToCart(p),
                      );
                    },
                  ),
          ),
          const SizedBox(width: 16),
          // Active checkout
          SizedBox(
            width: 420,
            child: GlassPanel(
              padding: const EdgeInsets.all(20),
              // The till runs on short screens, and the staff shell gives this
              // card less height than the manager's does. Rather than clip the
              // total and the complete-sale button — the two things that must
              // never be off screen — the whole card scrolls, and the money
              // summary stays pinned to the bottom for as long as it fits.
              child: LayoutBuilder(
                builder: (context, box) => SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: box.maxHeight),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Text(
                                  'Active Checkout',
                                  style: GoogleFonts.poppins(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.white,
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  '${_cart.length} ${_cart.length == 1 ? 'line' : 'lines'}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Colors.white38,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            // Cart as a table: one row per line, columns aligned so the
                            // worker reads down a single column to check the numbers.
                            const _CartHeaderRow(),
                            // Shrink-wrapped rather than Expanded: the card is the
                            // scrollable now, and one long card is easier to work
                            // than a list that scrolls inside a list.
                            if (_cart.isEmpty)
                              const SizedBox(
                                height: 120,
                                child: Center(
                                  child: Text(
                                    'Tap products to add them',
                                    style: TextStyle(color: Colors.white38),
                                  ),
                                ),
                              )
                            else
                              ListView.separated(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                itemCount: _cart.length,
                                separatorBuilder: (_, __) => const Divider(
                                  height: 1,
                                  color: Colors.white10,
                                ),
                                itemBuilder: (_, i) {
                                  final c = _cart[i];
                                  return _CartRow(
                                    key: ValueKey(c.product.id),
                                    name: c.product.name,
                                    price: _money.format(c.product.retailPrice),
                                    total: _money.format(c.total),
                                    stepper: _QtyStepper(
                                      qty: c.qty,
                                      stock: c.product.stockCount,
                                      onChanged: (v) =>
                                          setState(() => c.qty = v),
                                      onRemove: () =>
                                          setState(() => _cart.removeAt(i)),
                                    ),
                                  );
                                },
                              ),
                          ],
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Divider(),
                            _SummaryRow(
                              label: 'Items',
                              value: _money.format(
                                _cart.fold(0.0, (a, c) => a + c.qty),
                              ),
                            ),
                            const SizedBox(height: 6),
                            // Discount: a currency amount, or a % of the subtotal.
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _discount,
                                    keyboardType: TextInputType.number,
                                    onChanged: (_) => setState(() {}),
                                    decoration: const InputDecoration(
                                      labelText: 'Discount',
                                      isDense: true,
                                      border: OutlineInputBorder(),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                SegmentedButton<bool>(
                                  segments: [
                                    ButtonSegment(
                                      value: false,
                                      label: Text(
                                        PosConfig.instance.profile.currency,
                                      ),
                                    ),
                                    const ButtonSegment(
                                      value: true,
                                      label: Text('%'),
                                    ),
                                  ],
                                  selected: {_discountPct},
                                  showSelectedIcon: false,
                                  onSelectionChanged: (s) =>
                                      setState(() => _discountPct = s.first),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            if (_discountValue > 0) ...[
                              _sumRow('Subtotal', _subtotal),
                              _sumRow(
                                'Discount',
                                -_discountValue,
                                color: Colors.orangeAccent,
                              ),
                              const SizedBox(height: 4),
                            ],
                            _sumRow('TOTAL', _total, bold: true),
                            const SizedBox(height: 10),
                            SegmentedButton<String>(
                              segments: const [
                                ButtonSegment(
                                  value: 'cash',
                                  label: Text('Cash'),
                                ),
                                ButtonSegment(
                                  value: 'card',
                                  label: Text('Card'),
                                ),
                                ButtonSegment(
                                  value: 'mobile',
                                  label: Text('Mobile'),
                                ),
                                ButtonSegment(
                                  value: 'loan',
                                  label: Text('Loan'),
                                ),
                              ],
                              selected: {_channel},
                              showSelectedIcon: false,
                              onSelectionChanged: (s) =>
                                  _selectChannel(s.first),
                            ),
                            const SizedBox(height: 10),
                            if (_channel != 'loan') _splitToggle(),
                            if (_split && _channel != 'loan') ...[
                              _splitEditor(),
                            ] else if (_channel == 'cash') ...[
                              TextField(
                                controller: _cashReceived,
                                keyboardType: TextInputType.number,
                                onChanged: (_) => setState(() {}),
                                decoration: const InputDecoration(
                                  labelText: 'Cash received',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                              const SizedBox(height: 8),
                              _SummaryRow(
                                label: 'Change due',
                                value:
                                    '${PosConfig.instance.profile.currency} ${_money.format(_changeDue)}',
                                emphasise: true,
                                valueColor: Colors.greenAccent,
                              ),
                            ] else if (_channel == 'card' ||
                                _channel == 'mobile') ...[
                              // Card and mobile money settle at the exact total — no
                              // change. The worker just marks how it was taken so QR and
                              // contactless takings are traceable on the receipt.
                              Align(
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  _channel == 'card'
                                      ? 'How was the card taken?'
                                      : 'How was the mobile money taken?',
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              SegmentedButton<String>(
                                segments: [
                                  for (final m in _methodOptions)
                                    ButtonSegment(value: m, label: Text(m)),
                                ],
                                selected: {_payMethod},
                                showSelectedIcon: false,
                                onSelectionChanged: (s) =>
                                    setState(() => _payMethod = s.first),
                              ),
                              const SizedBox(height: 8),
                              _SummaryRow(
                                label:
                                    'Charge ${_channel == 'card' ? 'card' : 'wallet'}',
                                value:
                                    '${PosConfig.instance.profile.currency} ${_money.format(_total)}',
                                emphasise: true,
                                valueColor: Colors.greenAccent,
                              ),
                            ] else ...[
                              // Loans are ONLY given here, on a purchase — this is not
                              // a lending business.
                              TextField(
                                controller: _loanCustomer,
                                decoration: const InputDecoration(
                                  labelText: 'Customer name (required)',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                              const SizedBox(height: 8),
                              TextField(
                                controller: _loanContact,
                                keyboardType: TextInputType.phone,
                                maxLength: 10,
                                decoration: const InputDecoration(
                                  labelText: 'Contact — exactly 10 digits',
                                  counterText: '',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                              const SizedBox(height: 8),
                              TextField(
                                controller: _loanCashNow,
                                keyboardType: TextInputType.number,
                                onChanged: (_) => setState(() {}),
                                decoration: const InputDecoration(
                                  labelText: 'Cash paid now',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                              const SizedBox(height: 8),
                              _SummaryRow(
                                label: 'Balance on loan',
                                value:
                                    '${PosConfig.instance.profile.currency} ${_money.format(_loanBalance)}',
                                emphasise: true,
                                valueColor: Colors.orangeAccent,
                              ),
                              const SizedBox(height: 8),
                              OutlinedButton.icon(
                                icon: const Icon(Icons.event),
                                label: Text(
                                  _pledgedDate == null
                                      ? 'Pledged repayment date'
                                      : DateFormat(
                                          'dd MMM yyyy',
                                        ).format(_pledgedDate!),
                                ),
                                onPressed: () async {
                                  final picked = await showDatePicker(
                                    context: context,
                                    firstDate: DateTime.now(),
                                    lastDate: DateTime.now().add(
                                      const Duration(days: 365),
                                    ),
                                    initialDate: DateTime.now().add(
                                      const Duration(days: 14),
                                    ),
                                  );
                                  if (picked != null) {
                                    setState(() => _pledgedDate = picked);
                                  }
                                },
                              ),
                            ],
                            const SizedBox(height: 12),
                            FilledButton.icon(
                              onPressed: _busy ? null : _checkout,
                              icon: const Icon(Icons.receipt_long),
                              label: Text(
                                _busy
                                    ? 'Processing…'
                                    : 'Complete sale & show receipt',
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// Shared column widths for the checkout table. The header, every cart row and
// the summary below it all measure off these, so the columns never drift.
const double _kQtyCol = 94;
const double _kPriceCol = 62;
const double _kTotalCol = 74;
const double _kColGap = 8;

/// Column titles above the cart lines.
class _CartHeaderRow extends StatelessWidget {
  const _CartHeaderRow();

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(
      fontSize: 10,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.8,
      color: Colors.white54,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        children: [
          Row(
            children: const [
              Expanded(child: Text('ITEM', style: style)),
              SizedBox(width: _kColGap),
              SizedBox(
                width: _kQtyCol,
                child: Text('QTY', style: style, textAlign: TextAlign.center),
              ),
              SizedBox(width: _kColGap),
              SizedBox(
                width: _kPriceCol,
                child: Text('PRICE', style: style, textAlign: TextAlign.right),
              ),
              SizedBox(width: _kColGap),
              SizedBox(
                width: _kTotalCol,
                child: Text('TOTAL', style: style, textAlign: TextAlign.right),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Divider(height: 1, color: Colors.white24),
        ],
      ),
    );
  }
}

/// One cart line laid out on the shared column grid.
class _CartRow extends StatelessWidget {
  final String name;
  final String price;
  final String total;
  final Widget stepper;

  const _CartRow({
    super.key,
    required this.name,
    required this.price,
    required this.total,
    required this.stepper,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13),
            ),
          ),
          const SizedBox(width: _kColGap),
          SizedBox(width: _kQtyCol, child: stepper),
          const SizedBox(width: _kColGap),
          SizedBox(
            width: _kPriceCol,
            child: Text(
              price,
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 13, color: Colors.white70),
            ),
          ),
          const SizedBox(width: _kColGap),
          SizedBox(
            width: _kTotalCol,
            child: Text(
              total,
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

/// A label/value line in the money summary. Values sit on the same right edge
/// as the cart's TOTAL column.
class _SummaryRow extends StatelessWidget {
  final String label;
  final String value;
  final bool emphasise;
  final Color? valueColor;

  const _SummaryRow({
    required this.label,
    required this.value,
    this.emphasise = false,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: emphasise ? 14 : 13,
                fontWeight: emphasise ? FontWeight.bold : FontWeight.normal,
                color: emphasise ? Colors.white : Colors.white70,
              ),
            ),
          ),
          Text(
            value,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: emphasise ? 17 : 13,
              fontWeight: emphasise ? FontWeight.bold : FontWeight.w500,
              color: valueColor ?? (emphasise ? Colors.white : Colors.white70),
            ),
          ),
        ],
      ),
    );
  }
}

/// The –/type/+ control for a single cart line. Editing happens inline, right
/// in the cart row — no dialog. A typed amount over stock is clamped when the
/// field loses focus, so a worker can never oversell.
class _QtyStepper extends StatefulWidget {
  final double qty;
  final double stock;
  final ValueChanged<double> onChanged;
  final VoidCallback onRemove;

  const _QtyStepper({
    required this.qty,
    required this.stock,
    required this.onChanged,
    required this.onRemove,
  });

  @override
  State<_QtyStepper> createState() => _QtyStepperState();
}

class _QtyStepperState extends State<_QtyStepper> {
  late final TextEditingController _ctrl;
  late final FocusNode _focus;

  String _fmt(double q) => q == q.roundToDouble() ? q.toInt().toString() : '$q';

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: _fmt(widget.qty));
    _focus = FocusNode()..addListener(_settle);
  }

  // Focus lost: settle the typed value — clamp to stock, drop the line if it
  // was cleared to zero, and repaint the box with the clean number.
  void _settle() {
    if (_focus.hasFocus) return;
    final v = double.tryParse(_ctrl.text.replaceAll(',', '').trim()) ?? 0;
    if (v <= 0) {
      widget.onRemove();
    } else {
      final clamped = v > widget.stock ? widget.stock : v;
      if (clamped != widget.qty) widget.onChanged(clamped);
      _ctrl.text = _fmt(clamped);
    }
  }

  @override
  void didUpdateWidget(_QtyStepper old) {
    super.didUpdateWidget(old);
    // Reflect +/- taps, but never yank the cursor while the worker is typing.
    if (!_focus.hasFocus && widget.qty != old.qty) {
      _ctrl.text = _fmt(widget.qty);
    }
  }

  @override
  void dispose() {
    _focus.removeListener(_settle);
    _focus.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const tight = BoxConstraints(minWidth: 28, minHeight: 28);
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          icon: const Icon(Icons.remove, size: 16),
          padding: EdgeInsets.zero,
          constraints: tight,
          onPressed: () => widget.qty - 1 <= 0
              ? widget.onRemove()
              : widget.onChanged(widget.qty - 1),
        ),
        SizedBox(
          width: 38,
          child: TextField(
            controller: _ctrl,
            focusNode: _focus,
            textAlign: TextAlign.center,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
            decoration: const InputDecoration(
              isDense: true,
              contentPadding: EdgeInsets.symmetric(vertical: 6),
            ),
            // Live-update the running total as the worker types.
            onChanged: (t) {
              final v = double.tryParse(t.replaceAll(',', '').trim());
              if (v != null && v > 0) widget.onChanged(v);
            },
            onSubmitted: (_) => _focus.unfocus(),
          ),
        ),
        IconButton(
          icon: const Icon(Icons.add, size: 16),
          padding: EdgeInsets.zero,
          constraints: tight,
          onPressed: () {
            if (widget.qty + 1 <= widget.stock) {
              widget.onChanged(widget.qty + 1);
            }
          },
        ),
      ],
    );
  }
}

/// Product button in the picker grid: same glass card, same cream hover as
/// every other card in the suite.
class _ProductTile extends StatefulWidget {
  final Product product;
  final NumberFormat money;
  final String currency;
  final VoidCallback onTap;

  const _ProductTile({
    required this.product,
    required this.money,
    required this.currency,
    required this.onTap,
  });

  @override
  State<_ProductTile> createState() => _ProductTileState();
}

class _ProductTileState extends State<_ProductTile> {
  bool _hover = false;

  /// Everything the CSV import carries for this product, shown on hover so the
  /// worker can check the details without leaving the terminal or losing the
  /// cart. Tapping the tile still adds it to the cart.
  String _details() {
    final p = widget.product;
    final cur = widget.currency;
    final m = widget.money;
    final margin = p.retailPrice - p.buyingCost;
    final marginPct = p.retailPrice > 0
        ? (margin / p.retailPrice * 100).round()
        : 0;
    final status = p.stockCount <= 0
        ? 'OUT OF STOCK'
        : p.expired
        ? 'EXPIRED — cannot sell'
        : p.lowStock
        ? 'LOW STOCK'
        : 'In stock';
    return [
      p.name,
      if (p.category.trim().isNotEmpty) 'Category: ${p.category}',
      '',
      'Retail:  $cur ${m.format(p.retailPrice)}',
      'Buying:  $cur ${m.format(p.buyingCost)}',
      'Limit:   $cur ${m.format(p.limitPrice)}',
      'Margin:  $cur ${m.format(margin)} ($marginPct%)',
      '',
      'Stock:   ${m.format(p.stockCount)}',
      'Reorder: ${m.format(p.lowStockThreshold)}',
      'Status:  $status',
      if (p.expiryDate != null)
        'Expiry:  ${DateFormat('dd MMM yyyy').format(p.expiryDate!)}',
      if (p.batchNo.trim().isNotEmpty) 'Batch:   ${p.batchNo}',
      if ((p.barcode ?? '').trim().isNotEmpty) 'Barcode: ${p.barcode}',
      if (p.tag.trim().isNotEmpty) 'Tag:     ${p.tag}',
    ].join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    final out = p.stockCount <= 0;
    final stockColor = out
        ? GlassLiquidTheme.accentRed
        : (p.lowStock
              ? GlassLiquidTheme.accentOrange
              : (_hover ? Colors.black54 : Colors.white54));
    // Hover reveals the full CSV record; tap still adds to the cart.
    return Tooltip(
      message: _details(),
      excludeFromSemantics: true,
      waitDuration: const Duration(milliseconds: 250),
      preferBelow: false,
      padding: const EdgeInsets.all(12),
      margin: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF12141C).withOpacity(0.96),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withOpacity(0.25)),
      ),
      textStyle: GoogleFonts.poppins(
        color: Colors.white,
        fontSize: 12,
        height: 1.5,
      ),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _hover ? kGlassHoverFill : Colors.white.withOpacity(0.08),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: _hover
                    ? kGlassHoverBorder
                    : Colors.white.withOpacity(0.25),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  p.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: _hover ? Colors.black : Colors.white,
                  ),
                ),
                const Spacer(),
                Text(
                  '${widget.currency} ${widget.money.format(p.retailPrice)}',
                  style: GoogleFonts.poppins(
                    fontSize: 13,
                    color: _hover ? Colors.black87 : Colors.white70,
                  ),
                ),
                Text(
                  out
                      ? 'OUT OF STOCK'
                      : 'Stock: ${widget.money.format(p.stockCount)}',
                  style: GoogleFonts.poppins(fontSize: 11, color: stockColor),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
