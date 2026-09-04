/// Core POS models. Kept deliberately small — most list screens read rows
/// straight from SQLite; models exist where business rules live.
class Product {
  final int? id;

  /// An optional picture of the product. Null is the normal case, and stays
  /// normal: a shelf with no pictures works exactly as it did.
  final String? imagePath;
  String name;
  String category;

  /// Unit of measure the item is sold in — 'kg', 'L', 'bag', 'pc'. Free text,
  /// because a shop's units are its own; blank simply prints nothing.
  String unit;
  double buyingCost;
  double limitPrice;
  double retailPrice;
  double stockCount;
  double lowStockThreshold;
  DateTime? expiryDate;
  String? barcode;
  String tag;

  /// The three the trade decides, not the schema (see `TradeProfile`).
  ///
  /// Free text and blank by default, because a hardware shop never fills any
  /// of them in and must not be made to. They are columns rather than a
  /// generic attribute bag so a boutique can sort and search by them.
  String size;
  String colour;

  /// Batch or lot number. A pharmacy needs it to answer a recall.
  String batchNo;

  Product({
    this.id,
    required this.name,
    this.category = '',
    this.unit = '',
    required this.buyingCost,
    required this.limitPrice,
    required this.retailPrice,
    this.stockCount = 0,
    this.lowStockThreshold = 5,
    this.expiryDate,
    this.barcode,
    this.tag = '',
    this.size = '',
    this.colour = '',
    this.batchNo = '',
    this.imagePath,
  });

  /// The saving rule: retail sale price may never be below the limit price
  /// or the stocked buying cost.
  String? validate() {
    if (name.trim().isEmpty) return 'Commodity name is required';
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
    'unit': unit.trim(),
    'buying_cost': buyingCost,
    'limit_price': limitPrice,
    'retail_price': retailPrice,
    'stock_count': stockCount,
    'low_stock_threshold': lowStockThreshold,
    'expiry_date': expiryDate?.toIso8601String(),
    'barcode': barcode,
    'tag': tag,
    'size': size.trim(),
    'colour': colour.trim(),
    'batch_no': batchNo.trim(),
  };

  factory Product.fromRow(Map<String, dynamic> r) => Product(
    id: r['id'] as int,
    name: r['name'] as String,
    category: (r['category'] ?? '') as String,
    unit: (r['unit'] ?? '') as String,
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
    size: (r['size'] ?? '') as String,
    colour: (r['colour'] ?? '') as String,
    batchNo: (r['batch_no'] ?? '') as String,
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
  bool get isManager => role == 'manager';
  bool get isLoggedIn => staffId != null;

  void clear() {
    staffId = null;
    username = '';
    role = '';
    shiftId = null;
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
