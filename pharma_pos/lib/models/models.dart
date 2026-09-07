/// Core POS models. Kept deliberately small — most list screens read rows
/// straight from SQLite; models exist where business rules live.
class Product {
  final int? id;

  /// An optional picture of the product. Null is the normal case, and stays
  /// normal: a shelf with no pictures works exactly as it did.
  final String? imagePath;
  String name;
  String category;
  double buyingCost;
  double limitPrice;
  double retailPrice;
  double stockCount;
  double lowStockThreshold;
  DateTime? expiryDate;
  String? barcode;
  String tag;
  String batchNo;
  double reorderQty; // preferred quantity to order when low; 0 = auto-suggest
  String supplier;

  /// Sales ledger — the staff ids allowed to sell this medicine. Empty means
  /// everybody, which is the default when a product is added; the manager
  /// deselects the few who should not touch it.
  List<int> salesLedger;

  Product({
    this.id,
    required this.name,
    this.category = '',
    required this.buyingCost,
    required this.limitPrice,
    required this.retailPrice,
    this.stockCount = 0,
    this.lowStockThreshold = 5,
    this.expiryDate,
    this.barcode,
    this.tag = '',
    this.batchNo = '',
    this.reorderQty = 0,
    this.supplier = '',
    this.imagePath,
    List<int>? salesLedger,
  }) : salesLedger = salesLedger ?? [];

  /// How much to reorder when this medicine runs low: the preferred order
  /// quantity if set, otherwise enough to reach twice the reorder threshold.
  double get suggestedReorderQty {
    if (reorderQty > 0) return reorderQty;
    final target = lowStockThreshold * 2 - stockCount;
    return target > 0 ? target : lowStockThreshold;
  }

  bool get sellableByAll => salesLedger.isEmpty;

  bool sellableBy(Session session) =>
      sellableByAll ||
      session.isManager ||
      (session.staffId != null && salesLedger.contains(session.staffId));

  /// The saving rule: retail sale price may never be below the limit price
  /// or the stocked buying cost. Batch number and expiry date come first —
  /// in a pharmacy they are the two facts that must never be missing.
  String? validate() {
    if (name.trim().isEmpty) return 'Medicine name is required';
    if (batchNo.trim().isEmpty) return 'Batch number is required for medicines';
    if (expiryDate == null) return 'Expiry date is required for medicines';
    if (retailPrice < limitPrice) {
      return 'Retail sale price cannot be below the limit price';
    }
    if (retailPrice < buyingCost) {
      return 'Retail sale price cannot be below the stocked buying cost';
    }
    return null;
  }

  bool get lowStock => stockCount <= lowStockThreshold;
  bool get expired =>
      expiryDate != null && expiryDate!.isBefore(DateTime.now());

  Map<String, dynamic> toRow() => {
        if (id != null) 'id': id,
        'name': name.trim(),
        'category': category.trim(),
        'buying_cost': buyingCost,
        'limit_price': limitPrice,
        'retail_price': retailPrice,
        'stock_count': stockCount,
        'low_stock_threshold': lowStockThreshold,
        'expiry_date': expiryDate?.toIso8601String(),
        'barcode': barcode,
        'tag': tag,
        'batch_no': batchNo,
        'reorder_qty': reorderQty,
        'supplier': supplier,
        'sales_ledger': salesLedger.join(','),
      };

  factory Product.fromRow(Map<String, dynamic> r) => Product(
        id: r['id'] as int,
        name: r['name'] as String,
        category: (r['category'] ?? '') as String,
        buyingCost: (r['buying_cost'] as num).toDouble(),
        limitPrice: (r['limit_price'] as num).toDouble(),
        retailPrice: (r['retail_price'] as num).toDouble(),
        stockCount: (r['stock_count'] as num).toDouble(),
        lowStockThreshold: (r['low_stock_threshold'] as num).toDouble(),
        expiryDate: r['expiry_date'] == null
            ? null
            : DateTime.tryParse(r['expiry_date'] as String),
        barcode: r['barcode'] as String?,
        tag: (r['tag'] ?? '') as String,
        batchNo: (r['batch_no'] ?? '') as String,
        reorderQty: (r['reorder_qty'] as num?)?.toDouble() ?? 0,
        supplier: (r['supplier'] ?? '') as String,
        salesLedger: ((r['sales_ledger'] ?? '') as String)
            .split(',')
            .map((s) => int.tryParse(s.trim()))
            .whereType<int>()
            .toList(),
        imagePath: r['image_path'] as String?,
      );
}

class CartItem {
  final Product product;
  double qty;
  CartItem(this.product, this.qty);
  double get total => qty * product.retailPrice;
}

/// The signed-in user for this app run.
class Session {
  Session._();
  static final Session instance = Session._();
  int? staffId;
  String username = '';
  String role = '';
  int? shiftId;
  double commissionRate = 0; // % of sale value earned by this operator
  bool get isManager => role == 'manager';
  bool get isLoggedIn => staffId != null;

  void clear() {
    staffId = null;
    username = '';
    role = '';
    shiftId = null;
    commissionRate = 0;
  }
}

/// Uganda phone contact rule used for loan customers: strictly 10 digits.
String? validateContact(String? v) {
  final t = (v ?? '').trim();
  if (!RegExp(r'^\d{10}$').hasMatch(t)) {
    return 'Contact must be exactly 10 digits';
  }
  return null;
}
