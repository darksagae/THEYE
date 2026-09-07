import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:theye_ui/theye_ui.dart';
// `show`, because this till has its own Product, Session and PosConfig;
// a bare import of the shared package makes all three ambiguous.
import 'package:theye_pos/theye_pos.dart' show PictureTile, SaleTile;

import '../config/pos_config.dart';
import '../db/pos_database.dart';
import '../models/models.dart';
import '../services/ledger.dart';
import '../services/receipt_service.dart';
import '../widgets/receipt_preview.dart';
import 'package:theye_ui/theme.dart';
// The shared keyboard layer. `show`, because this till keeps its own
// Session and PosConfig and a bare import would make those ambiguous.
import 'package:theye_pos/theye_pos.dart'
    show PosAction, ScreenShortcuts, describeActivator, kAcceptKey, kCancelKey, kFindKey, kPrintKey;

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

  /// Whether this shop has photographed anything at all.
  ///
  /// Asked once of the whole catalogue rather than of the search results, so
  /// the picker does not change shape as the cashier types. A shop that has
  /// added no pictures keeps the dense text cards it has now -- a grid of
  /// large squares each showing two initials is strictly worse than the words
  /// it replaced, and most shops will start with none.
  bool _anyPictures = false;
  final List<CartItem> _cart = [];

  String _channel = 'cash';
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

  double get _total => _cart.fold(0.0, (a, c) => a + c.total);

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
    setState(() => _results = rows.map(Product.fromRow).toList());
  }

  void _addToCart(Product p) {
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
    if (_channel == 'cash' || _channel == 'mobile') {
      final received =
          double.tryParse(_cashReceived.text.replaceAll(',', '')) ?? 0;
      if (_channel == 'cash' && received < _total) {
        return _toast('Cash received is less than the total');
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
      final received = _channel == 'loan'
          ? (double.tryParse(_loanCashNow.text.replaceAll(',', '')) ?? 0)
          : (double.tryParse(_cashReceived.text.replaceAll(',', '')) ?? 0);

      final costOfGoods = _cart.fold(
        0.0,
        (a, c) => a + c.qty * c.product.buyingCost,
      );
      await d.transaction((txn) async {
        final saleId = await txn.insert('sales', {
          'receipt_no': receiptNo,
          'at': now.toIso8601String(),
          'operator': s.username,
          'channel': _channel,
          'total': _total,
          'cash_received': received,
          'change_due': _channel == 'loan' ? 0 : _changeDue,
        });
        for (final c in _cart) {
          final changed = await txn.rawUpdate(
            'UPDATE products SET stock_count = stock_count - ? '
            'WHERE id = ? AND stock_count >= ?',
            [c.qty, c.product.id, c.qty],
          );
          if (changed != 1) {
            throw StateError('${c.product.name} no longer has enough stock');
          }
          await txn.insert('sale_items', {
            'sale_id': saleId,
            'product_id': c.product.id,
            'name': c.product.name,
            'qty': c.qty,
            'unit_price': c.product.retailPrice,
            'unit_cost': c.product.buyingCost,
            'total': c.total,
          });
          await txn.insert('stock_moves', {
            'product_id': c.product.id,
            'flow': 'out',
            'volume': c.qty,
            'unit_cost': c.product.buyingCost,
            'operator': s.username,
            'reason': 'sale $receiptNo',
            'at': now.toIso8601String(),
          });
        }
        if (_channel == 'loan') {
          await txn.insert('loans', {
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
        await Ledger.postSale(
          receiptNo: receiptNo,
          channel: _channel,
          total: _total,
          costOfGoods: costOfGoods,
          operator: s.username,
          cashNow: _channel == 'loan' ? received : 0,
          at: now,
          executor: txn,
        );
      });
      await PosDatabase.instance.audit(
        s.username,
        'sale',
        '$receiptNo ${_channel} total=$_total',
      );

      final bytes = await ReceiptService.build(
        receiptNo: receiptNo,
        at: now,
        operator: s.username,
        channel: _channel,
        items: List.of(_cart),
        total: _total,
        cashReceived: received,
        changeDue: _channel == 'loan' ? 0 : _changeDue,
        loanCustomer: _channel == 'loan' ? _loanCustomer.text.trim() : null,
        loanBalance: _loanBalance,
      );
      // The sale is banked either way — the receipt is now something the
      // worker looks at first and prints when they choose to.
      _lastReceipt = bytes;
      _lastReceiptNo = receiptNo;
      if (mounted) {
        await showReceiptPreview(context, bytes: bytes, receiptNo: receiptNo);
      }

      setState(() {
        _cart.clear();
        _cashReceived.clear();
        _loanCustomer.clear();
        _loanContact.clear();
        _loanCashNow.text = '0';
        _pledgedDate = null;
        _channel = 'cash';
      });
      _toast('Sale $receiptNo completed');
      await _query(_search.text);
    } catch (e) {
      _toast('Sale was not saved: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  /// Alt+X — Tally's cancel-voucher: throw away the entry in progress and
  /// start clean, without touching anything already saved.
  void _clearCart() {
    if (_cart.isEmpty) return;
    setState(() {
      _cart.clear();
      _cashReceived.clear();
      _loanCustomer.clear();
      _loanContact.clear();
      _loanCashNow.text = '0';
      _pledgedDate = null;
    });
    _searchFocus.requestFocus();
  }

  /// Whether anything in the catalogue has a picture, asked once.
  Future<void> _countPictures() async {
    final d = await PosDatabase.instance.db;
    final rows = await d.rawQuery(
      "SELECT 1 FROM products "
      "WHERE image_path IS NOT NULL AND TRIM(image_path) != '' LIMIT 1",
    );
    if (mounted) setState(() => _anyPictures = rows.isNotEmpty);
  }

  @override
  void initState() {
    super.initState();
    _query('');
    _countPictures();
    // The shell's key-catching Focus also autofocuses, and being built first
    // it wins the frame's autofocus race. Claim the caret back once that has
    // settled, or a barcode scan would type into nothing.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocus.requestFocus();
    });
  }

  /// The keys this screen adds while it is on show. Ctrl+A is the important
  /// one: in Tally it accepts the voucher from wherever the cursor happens to
  /// be, so a cashier can take the cash and hit Ctrl+A without tabbing to the
  /// button first.
  List<PosAction> get _actions => [
    PosAction(
      activator: kAcceptKey,
      label: 'Complete sale',
      onInvoke: (_busy || _cart.isEmpty) ? null : _checkout,
    ),
    PosAction(
      activator: kFindKey,
      label: 'Search / scan',
      onInvoke: () {
        _search.selection = TextSelection(
          baseOffset: 0,
          extentOffset: _search.text.length,
        );
        _searchFocus.requestFocus();
      },
    ),
    PosAction(
      activator: kCancelKey,
      label: 'Clear cart',
      onInvoke: _cart.isEmpty ? null : _clearCart,
    ),
    PosAction(
      activator: kPrintKey,
      label: 'Last receipt',
      onInvoke: _lastReceipt == null
          ? null
          : () => showReceiptPreview(
              context,
              bytes: _lastReceipt!,
              receiptNo: _lastReceiptNo!,
            ),
    ),
    PosAction(
      activator: const SingleActivator(LogicalKeyboardKey.digit1, alt: true),
      label: 'Pay cash',
      onInvoke: () => setState(() => _channel = 'cash'),
    ),
    PosAction(
      activator: const SingleActivator(LogicalKeyboardKey.digit2, alt: true),
      label: 'Pay mobile',
      onInvoke: () => setState(() => _channel = 'mobile'),
    ),
    PosAction(
      activator: const SingleActivator(LogicalKeyboardKey.digit3, alt: true),
      label: 'On loan',
      onInvoke: () => setState(() => _channel = 'loan'),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final scanner = PosConfig.instance.profile.barcodeScanner;
    return ScreenShortcuts(actions: _actions, child: _buildBody(scanner));
  }

  Widget _buildBody(bool scanner) {
    return GlassScreen(
      header: GlassHeader(
        icon: Icons.point_of_sale,
        title: 'POS Terminal',
        pill: '${_results.length} commodities',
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
            ? 'Scan barcode or search commodity...'
            : 'Search commodity...',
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
                    title: 'No commodities found',
                    subtitle:
                        'Try a different search, or add stock in Inventory',
                  )
                : GridView.builder(
                    gridDelegate: _anyPictures
                        // Picture-led: the assistant recognises the thing on
                        // the shelf by sight faster than they read its name.
                        // Taller cards, so fewer fit -- the cost of the
                        // picture, paid only by shops that have added one.
                        ? const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 180,
                            mainAxisExtent: 200,
                            crossAxisSpacing: 12,
                            mainAxisSpacing: 12,
                          )
                        : const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 210,
                            mainAxisExtent: 100,
                            crossAxisSpacing: 12,
                            mainAxisSpacing: 12,
                          ),
                    itemCount: _results.length,
                    itemBuilder: (_, i) {
                      final p = _results[i];
                      if (!_anyPictures) {
                        return _ProductTile(
                          product: p,
                          money: _money,
                          currency: PosConfig.instance.profile.currency,
                          onTap: () => _addToCart(p),
                        );
                      }
                      final out = p.stockCount <= 0;
                      return SaleTile(
                        name: p.name,
                        imagePath: p.imagePath,
                        price:
                            '${PosConfig.instance.profile.currency} '
                            '${_money.format(p.retailPrice)}',
                        footnote: out
                            ? 'OUT OF STOCK'
                            : 'Stock: ${_money.format(p.stockCount)}',
                        footnoteColor: out
                            ? GlassLiquidTheme.accentRed
                            : (p.lowStock
                                  ? GlassLiquidTheme.accentOrange
                                  : GlassLiquidTheme.textTertiary),
                        // Still drawn when it cannot be sold: an assistant
                        // hunting for it needs to see that it is here and
                        // out, not wonder whether they typed the name wrong.
                        enabled: !out,
                        tooltip: _ProductTile.detailsOf(
                          p,
                          _money,
                          PosConfig.instance.profile.currency,
                        ),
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
                                    color: GlassLiquidTheme.textPrimary,
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  '${_cart.length} ${_cart.length == 1 ? 'line' : 'lines'}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: GlassLiquidTheme.textTertiary,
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
                              SizedBox(
                                height: 120,
                                child: Center(
                                  child: Text(
                                    'Tap products to add them',
                                    style: TextStyle(
                                      color: GlassLiquidTheme.textTertiary,
                                    ),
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
                                    imagePath: c.product.imagePath,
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
                            // Money summary — the same label/value grid as the cart, so
                            // every figure on this card lines up on one right edge.
                            _SummaryRow(
                              label: 'Items',
                              value: _money.format(
                                _cart.fold(0.0, (a, c) => a + c.qty),
                              ),
                            ),
                            _SummaryRow(
                              label: 'TOTAL',
                              value:
                                  '${PosConfig.instance.profile.currency} ${_money.format(_total)}',
                              emphasise: true,
                            ),
                            const SizedBox(height: 10),
                            SegmentedButton<String>(
                              segments: const [
                                ButtonSegment(
                                  value: 'cash',
                                  label: Text('Cash'),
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
                              onSelectionChanged: (s) =>
                                  setState(() => _channel = s.first),
                            ),
                            const SizedBox(height: 10),
                            if (_channel != 'loan') ...[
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
                              // The key is printed on the button as well as in the
                              // bar — this is the one action worth learning first.
                              label: Text(
                                _busy
                                    ? 'Processing…'
                                    : 'Complete sale & show receipt  ·  '
                                          '${describeActivator(kAcceptKey)}',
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

/// The cart line's thumbnail. Small on purpose: the cart is read for its
/// money, and the picture is there to catch a wrong tap before the sale
/// closes, not to be browsed.
const double _kThumb = 26;

/// Column titles above the cart lines.
class _CartHeaderRow extends StatelessWidget {
  const _CartHeaderRow();

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontSize: 10,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.8,
      color: GlassLiquidTheme.textTertiary,
    );
    return Padding(
      padding: EdgeInsets.only(bottom: 6),
      child: Column(
        children: [
          Row(
            children: [
              // Matches the thumbnail on each line, so ITEM still sits over
              // the names rather than over the pictures.
              const SizedBox(width: _kThumb + _kColGap),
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
          Divider(height: 1, color: GlassLiquidTheme.borderSubtle),
        ],
      ),
    );
  }
}

/// One cart line laid out on the shared column grid.
class _CartRow extends StatelessWidget {
  final String name;
  final String? imagePath;
  final String price;
  final String total;
  final Widget stepper;

  const _CartRow({
    super.key,
    required this.name,
    required this.price,
    required this.total,
    required this.stepper,
    this.imagePath,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          // Inside the ITEM cell, not a column of its own: QTY, PRICE and
          // TOTAL keep the exact widths the header row uses, so the numbers
          // still read straight down. _kThumb is the matching indent on the
          // header.
          SizedBox(
            width: _kThumb,
            child: PictureTile(name: name, path: imagePath, size: 26),
          ),
          const SizedBox(width: _kColGap),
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
              style: TextStyle(
                fontSize: 13,
                color: GlassLiquidTheme.textSecondary,
              ),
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
                color: emphasise
                    ? GlassLiquidTheme.textPrimary
                    : GlassLiquidTheme.textSecondary,
              ),
            ),
          ),
          Text(
            value,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: emphasise ? 17 : 13,
              fontWeight: emphasise ? FontWeight.bold : FontWeight.w500,
              color:
                  valueColor ??
                  (emphasise
                      ? GlassLiquidTheme.textPrimary
                      : GlassLiquidTheme.textSecondary),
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

  /// Everything the CSV import carries for this product, shown on hover so the
  /// worker can check the details without leaving the terminal or losing the
  /// cart. Tapping the tile still adds it to the cart.
  ///
  /// Static because the picture-led [SaleTile] shows the same text, and two
  /// copies of a hover panel listing eleven fields would drift on the first
  /// column anybody added.
  static String detailsOf(Product p, NumberFormat m, String cur) {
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
      if ((p.barcode ?? '').trim().isNotEmpty) 'Barcode: ${p.barcode}',
      if (p.tag.trim().isNotEmpty) 'Tag:     ${p.tag}',
    ].join('\n');
  }
}

class _ProductTileState extends State<_ProductTile> {
  bool _hover = false;

  String _details() =>
      _ProductTile.detailsOf(widget.product, widget.money, widget.currency);

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    final out = p.stockCount <= 0;
    final stockColor = out
        ? GlassLiquidTheme.accentRed
        : (p.lowStock
              ? GlassLiquidTheme.accentOrange
              : (_hover ? Colors.black54 : GlassLiquidTheme.textTertiary));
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
        color: GlassLiquidTheme.textPrimary,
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
                    color: _hover ? Colors.black : GlassLiquidTheme.textPrimary,
                  ),
                ),
                const Spacer(),
                Text(
                  '${widget.currency} ${widget.money.format(p.retailPrice)}',
                  style: GoogleFonts.poppins(
                    fontSize: 13,
                    color: _hover
                        ? Colors.black87
                        : GlassLiquidTheme.textSecondary,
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
