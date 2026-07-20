import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../config/pos_config.dart';
import '../db/pos_database.dart';
import '../models/models.dart';
import '../services/receipt_service.dart';
import '../theme/glass_liquid_theme.dart';
import '../widgets/glass_ui.dart';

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
  final _cashReceived = TextEditingController();
  // Loan fields — customer name and 10-digit contact are compulsory.
  final _loanCustomer = TextEditingController();
  final _loanContact = TextEditingController();
  final _loanCashNow = TextEditingController(text: '0');
  DateTime? _pledgedDate;
  bool _busy = false;

  double get _total => _cart.fold(0.0, (a, c) => a + c.total);

  double get _changeDue {
    final received = double.tryParse(_cashReceived.text.replaceAll(',', '')) ?? 0;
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
      rows = await d.query('products',
          where: 'active = 1', orderBy: 'name', limit: 30);
    } else {
      // A barcode scanner types the code + Enter into the same box, so exact
      // barcode hits are checked first, then name search.
      rows = await d.query('products',
          where: 'active = 1 AND barcode = ?', whereArgs: [t]);
      if (rows.isNotEmpty && PosConfig.instance.profile.barcodeScanner) {
        _addToCart(Product.fromRow(rows.first));
        _search.clear();
        _searchFocus.requestFocus();
        await _query('');
        return;
      }
      rows = await d.query('products',
          where: 'active = 1 AND (name LIKE ? OR category LIKE ? OR tag LIKE ?)',
          whereArgs: ['%$t%', '%$t%', '%$t%'],
          orderBy: 'name',
          limit: 30);
    }
    setState(() => _results = rows.map(Product.fromRow).toList());
  }

  void _addToCart(Product p) {
    // Pharmacy rule: expired medicines can never be sold.
    if (p.expired) {
      _toast('${p.name} is EXPIRED and cannot be sold');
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

      final saleId = await d.insert('sales', {
        'receipt_no': receiptNo,
        'at': now.toIso8601String(),
        'operator': s.username,
        'channel': _channel,
        'total': _total,
        'cash_received': received,
        'change_due': _channel == 'loan' ? 0 : _changeDue,
      });
      for (final c in _cart) {
        await d.insert('sale_items', {
          'sale_id': saleId,
          'product_id': c.product.id,
          'name': c.product.name,
          'qty': c.qty,
          'unit_price': c.product.retailPrice,
          'total': c.total,
        });
        await d.rawUpdate(
            'UPDATE products SET stock_count = stock_count - ? WHERE id = ?',
            [c.qty, c.product.id]);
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
      if (_channel == 'loan') {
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
          s.username, 'sale', '$receiptNo ${_channel} total=$_total');

      final bytes = await ReceiptService.build(
        receiptNo: receiptNo,
        at: now,
        operator: s.username,
        channel: _channel,
        items: List.of(_cart),
        total: _total,
        cashReceived: received,
        changeDue: _channel == 'loan' ? 0 : _changeDue,
        loanCustomer:
            _channel == 'loan' ? _loanCustomer.text.trim() : null,
        loanBalance: _loanBalance,
      );
      await ReceiptService.print(bytes);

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
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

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
      child: Row(children: [
        // Product picker
        Expanded(
          flex: 3,
          child: _results.isEmpty
              ? const GlassEmptyState(
                  icon: FontAwesomeIcons.boxesStacked,
                  title: 'No medicines found',
                  subtitle: 'Try a different search, or add stock in Inventory',
                )
              : GridView.builder(
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 210,
                      mainAxisExtent: 100,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12),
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
          width: 360,
          child: GlassPanel(
            padding: const EdgeInsets.all(20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Active Checkout',
                        style: GoogleFonts.poppins(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: Colors.white)),
                    const SizedBox(height: 8),
                    Expanded(
                      child: _cart.isEmpty
                          ? const Center(
                              child: Text('Tap products to add them',
                                  style: TextStyle(color: Colors.white38)))
                          : ListView.builder(
                              itemCount: _cart.length,
                              itemBuilder: (_, i) {
                                final c = _cart[i];
                                return ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(c.product.name, maxLines: 1),
                                  subtitle: Text(
                                      '${_money.format(c.qty)} × ${_money.format(c.product.retailPrice)} = ${_money.format(c.total)}'),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                          icon:
                                              const Icon(Icons.remove, size: 18),
                                          onPressed: () => setState(() {
                                                c.qty -= 1;
                                                if (c.qty <= 0) {
                                                  _cart.removeAt(i);
                                                }
                                              })),
                                      IconButton(
                                          icon: const Icon(Icons.add, size: 18),
                                          onPressed: () => setState(() {
                                                if (c.qty + 1 <=
                                                    c.product.stockCount) {
                                                  c.qty += 1;
                                                }
                                              })),
                                    ],
                                  ),
                                );
                              },
                            ),
                    ),
                    const Divider(),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('TOTAL',
                            style: TextStyle(fontWeight: FontWeight.bold)),
                        Text(
                            '${PosConfig.instance.profile.currency} ${_money.format(_total)}',
                            style: const TextStyle(
                                fontSize: 18, fontWeight: FontWeight.bold)),
                      ],
                    ),
                    const SizedBox(height: 10),
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(value: 'cash', label: Text('Cash')),
                        ButtonSegment(value: 'mobile', label: Text('Mobile')),
                        ButtonSegment(value: 'loan', label: Text('Loan')),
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
                            border: OutlineInputBorder()),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Change due'),
                          Text(
                              '${PosConfig.instance.profile.currency} ${_money.format(_changeDue)}',
                              style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.greenAccent)),
                        ],
                      ),
                    ] else ...[
                      // Loans are ONLY given here, on a purchase — this is not
                      // a lending business.
                      TextField(
                        controller: _loanCustomer,
                        decoration: const InputDecoration(
                            labelText: 'Customer name (required)',
                            border: OutlineInputBorder()),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _loanContact,
                        keyboardType: TextInputType.phone,
                        maxLength: 10,
                        decoration: const InputDecoration(
                            labelText: 'Contact — exactly 10 digits',
                            counterText: '',
                            border: OutlineInputBorder()),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _loanCashNow,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                            labelText: 'Cash paid now',
                            border: OutlineInputBorder()),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Balance on loan'),
                          Text(
                              '${PosConfig.instance.profile.currency} ${_money.format(_loanBalance)}',
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: Colors.orangeAccent)),
                        ],
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.event),
                        label: Text(_pledgedDate == null
                            ? 'Pledged repayment date'
                            : DateFormat('dd MMM yyyy').format(_pledgedDate!)),
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            firstDate: DateTime.now(),
                            lastDate: DateTime.now()
                                .add(const Duration(days: 365)),
                            initialDate:
                                DateTime.now().add(const Duration(days: 14)),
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
                      icon: const Icon(Icons.print),
                      label: Text(_busy
                          ? 'Processing…'
                          : 'Complete sale & print receipt'),
                    ),
                  ]),
          ),
        ),
      ]),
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

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    final out = p.stockCount <= 0;
    final stockColor = out
        ? GlassLiquidTheme.accentRed
        : (p.lowStock
            ? GlassLiquidTheme.accentOrange
            : (_hover ? Colors.black54 : Colors.white54));
    return MouseRegion(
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
              color:
                  _hover ? kGlassHoverBorder : Colors.white.withOpacity(0.25),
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
                out ? 'OUT OF STOCK' : 'Stock: ${widget.money.format(p.stockCount)}',
                style: GoogleFonts.poppins(fontSize: 11, color: stockColor),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
