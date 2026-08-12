/// Core POS models. Kept deliberately small — most list screens read rows
/// straight from SQLite; models exist where business rules live.

enum SaleOverrideKind {
  none,
  nearExpiryMarkdown,
  expiredOverride;

  String get dbValue => switch (this) {
    SaleOverrideKind.none => 'none',
    SaleOverrideKind.nearExpiryMarkdown => 'near_expiry_markdown',
    SaleOverrideKind.expiredOverride => 'expired_override',
  };

  static SaleOverrideKind fromDb(Object? value) {
    switch ('$value') {
      case 'near_expiry_markdown':
        return SaleOverrideKind.nearExpiryMarkdown;
      case 'expired_override':
        return SaleOverrideKind.expiredOverride;
      default:
        return SaleOverrideKind.none;
    }
  }

  bool get isOrange => this != SaleOverrideKind.none;

  String get label => switch (this) {
    SaleOverrideKind.none => '',
    SaleOverrideKind.nearExpiryMarkdown => 'NEAR-EXPIRY MARKDOWN',
    SaleOverrideKind.expiredOverride => 'EXPIRED OVERRIDE',
  };
}

class Product {
  final int? id;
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
  bool active;
  double reorderQty;
  String supplier;

  /// Denormalized lot totals filled when a lot-aware query loads the product.
  double unexpiredStock;
  double expiredStock;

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
    this.active = true,
    this.reorderQty = 0,
    this.supplier = '',
    this.unexpiredStock = 0,
    this.expiredStock = 0,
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

  /// How much to reorder when this commodity runs low.
  double get suggestedReorderQty {
    if (reorderQty > 0) return reorderQty;
    final need = (lowStockThreshold * 2) - stockCount;
    return need > 0 ? need : lowStockThreshold;
  }

  /// True when every remaining unit is past expiry (or product-level expiry
  /// says so and no lot split is loaded).
  bool get expired {
    if (expiredStock > 0 && unexpiredStock <= 0) return true;
    if (unexpiredStock > 0) return false;
    return expiryDate != null && expiryDate!.isBefore(DateTime.now());
  }

  bool get hasExpiredLots => expiredStock > 0.0001;
  bool get hasUnexpiredLots => unexpiredStock > 0.0001;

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
    'active': active ? 1 : 0,
    'reorder_qty': reorderQty,
    'supplier': supplier,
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
    active: ((r['active'] as num?) ?? 1).toInt() != 0,
    reorderQty: (r['reorder_qty'] as num?)?.toDouble() ?? 0,
    supplier: (r['supplier'] ?? '') as String,
    unexpiredStock: (r['unexpired_stock'] as num?)?.toDouble() ?? 0,
    expiredStock: (r['expired_stock'] as num?)?.toDouble() ?? 0,
  );
}

class InventoryLot {
  final int? id;
  final int productId;
  final String lotCode;
  final double qtyRemaining;
  final double unitCost;
  final DateTime receivedAt;
  final DateTime? expiryDate;

  const InventoryLot({
    this.id,
    required this.productId,
    required this.lotCode,
    required this.qtyRemaining,
    required this.unitCost,
    required this.receivedAt,
    this.expiryDate,
  });

  bool isExpiredAt(DateTime now) =>
      expiryDate != null && expiryDate!.isBefore(now);

  Map<String, dynamic> toRow() => {
    if (id != null) 'id': id,
    'product_id': productId,
    'lot_code': lotCode,
    'qty_remaining': qtyRemaining,
    'unit_cost': unitCost,
    'received_at': receivedAt.toIso8601String(),
    'expiry_date': expiryDate?.toIso8601String(),
  };

  factory InventoryLot.fromRow(Map<String, dynamic> r) => InventoryLot(
    id: r['id'] as int,
    productId: r['product_id'] as int,
    lotCode: r['lot_code'] as String,
    qtyRemaining: (r['qty_remaining'] as num).toDouble(),
    unitCost: (r['unit_cost'] as num).toDouble(),
    receivedAt: DateTime.parse(r['received_at'] as String),
    expiryDate: r['expiry_date'] == null
        ? null
        : DateTime.tryParse(r['expiry_date'] as String),
  );
}

class CartItem {
  final Product product;
  double qty;
  double unitPrice;
  SaleOverrideKind overrideKind;
  String overrideReason;
  String overrideManager;
  SellStockPreference stockPreference;

  CartItem(
    this.product,
    this.qty, {
    double? unitPrice,
    this.overrideKind = SaleOverrideKind.none,
    this.overrideReason = '',
    this.overrideManager = '',
    this.stockPreference = SellStockPreference.unexpired,
  }) : unitPrice = unitPrice ?? product.retailPrice;

  double get total => qty * unitPrice;
  bool get isOrange => overrideKind.isOrange;
}

/// Which lot pool FEFO should draw from for this cart line.
enum SellStockPreference { unexpired, expired }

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
