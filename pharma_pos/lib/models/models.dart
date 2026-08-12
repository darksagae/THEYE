/// Core POS models. Kept deliberately small — most list screens read rows
/// straight from SQLite; models exist where business rules live.
library;

/// How this pharmacy sells stocked medicines — drives inventory form fields
/// and till unit-vs-pack behaviour.
enum SellingMode {
  retail,
  wholesale,
  both;

  bool get showsUnitPricing => this == retail || this == both;
  bool get showsPackPricing => this == wholesale || this == both;
  bool get sellsByUnit => this == retail || this == both;
  bool get sellsByPack => this == wholesale || this == both;

  String get label => switch (this) {
        retail => 'Retail',
        wholesale => 'Wholesale',
        both => 'Retail + Wholesale',
      };
}

/// Common strength values for the Quantity Mg dropdown. "Other" lets the
/// operator type a free value.
const List<String> kPharmacyStrengths = [
  '50 mg',
  '100 mg',
  '125 mg',
  '200 mg',
  '250 mg',
  '400 mg',
  '500 mg',
  '600 mg',
  '1 g',
  '125 mg/5 ml',
  '250 mg/5 ml',
  'Other',
];

/// Dosage forms for the Tab/form dropdown.
const List<String> kPharmacyForms = [
  'Tablet',
  'Capsule',
  'Syrup',
  'Suspension',
  'Injection',
  'Cream',
  'Ointment',
  'Gel',
  'Drops',
  'Powder',
  'Solution',
  'Inhaler',
  'Spray',
  'Lotion',
  'Infusion',
  'Suppository',
  'Other',
];

class Product {
  final int? id;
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
  String genericName;
  String strength;
  String form;
  String usageText;
  String description;
  double qtyPerPack;
  double packCost;
  double packSalePrice;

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
    this.genericName = '',
    this.strength = '',
    this.form = '',
    this.usageText = '',
    this.description = '',
    this.qtyPerPack = 1,
    this.packCost = 0,
    this.packSalePrice = 0,
    List<int>? salesLedger,
  }) : salesLedger = salesLedger ?? [];

  /// Packs currently on the shelf (derived from unit stock).
  double get packQtyOnHand {
    final qpp = qtyPerPack <= 0 ? 1 : qtyPerPack;
    return stockCount / qpp;
  }

  /// Sync unit prices from pack prices (pack ÷ qty per pack).
  void deriveUnitFromPack() {
    final qpp = qtyPerPack <= 0 ? 1 : qtyPerPack;
    buyingCost = packCost / qpp;
    retailPrice = packSalePrice / qpp;
    if (limitPrice <= 0 || limitPrice > retailPrice) {
      limitPrice = buyingCost;
    }
  }

  /// Sync pack prices from unit prices (unit × qty per pack).
  void derivePackFromUnit() {
    final qpp = qtyPerPack <= 0 ? 1 : qtyPerPack;
    packCost = buyingCost * qpp;
    packSalePrice = retailPrice * qpp;
  }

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
  String? validate({SellingMode mode = SellingMode.retail}) {
    if (name.trim().isEmpty) return 'Medicine name is required';
    if (batchNo.trim().isEmpty) return 'Batch number is required for medicines';
    if (expiryDate == null) return 'Expiry date is required for medicines';
    if (qtyPerPack <= 0) return 'Qty per pack must be greater than zero';

    if (mode.showsUnitPricing) {
      if (retailPrice < limitPrice) {
        return 'Unit sale price cannot be below the limit price';
      }
      if (retailPrice < buyingCost) {
        return 'Unit sale price cannot be below the unit cost';
      }
    }
    if (mode.showsPackPricing) {
      if (packSalePrice < packCost) {
        return 'Pack sale price cannot be below the pack cost';
      }
      if (qtyPerPack < 1) {
        return 'Qty per pack is required for wholesale pricing';
      }
    }
    return null;
  }

  bool get lowStock => stockCount <= lowStockThreshold;
  bool get expired =>
      expiryDate != null && expiryDate!.isBefore(DateTime.now());

  String get displayStrengthForm {
    final parts = [
      if (strength.trim().isNotEmpty) strength.trim(),
      if (form.trim().isNotEmpty) form.trim(),
    ];
    return parts.join(' · ');
  }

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
        'generic_name': genericName.trim(),
        'strength': strength.trim(),
        'form': form.trim(),
        'usage_text': usageText.trim(),
        'description': description.trim(),
        'qty_per_pack': qtyPerPack <= 0 ? 1 : qtyPerPack,
        'pack_cost': packCost,
        'pack_sale_price': packSalePrice,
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
        genericName: (r['generic_name'] ?? '') as String,
        strength: (r['strength'] ?? '') as String,
        form: (r['form'] ?? '') as String,
        usageText: (r['usage_text'] ?? '') as String,
        description: (r['description'] ?? '') as String,
        qtyPerPack: (r['qty_per_pack'] as num?)?.toDouble() ?? 1,
        packCost: (r['pack_cost'] as num?)?.toDouble() ?? 0,
        packSalePrice: (r['pack_sale_price'] as num?)?.toDouble() ?? 0,
        salesLedger: ((r['sales_ledger'] ?? '') as String)
            .split(',')
            .map((s) => int.tryParse(s.trim()))
            .whereType<int>()
            .toList(),
      );
}

/// Whether a cart line is priced/sold as individual units or whole packs.
enum SellBasis { unit, pack }

class CartItem {
  final Product product;
  double qty;
  SellBasis basis;

  CartItem(this.product, this.qty, {this.basis = SellBasis.unit});

  double get unitPrice =>
      basis == SellBasis.pack ? product.packSalePrice : product.retailPrice;

  /// Units of stock this line will consume.
  double get stockUnits {
    if (basis == SellBasis.pack) {
      final qpp = product.qtyPerPack <= 0 ? 1 : product.qtyPerPack;
      return qty * qpp;
    }
    return qty;
  }

  double get total => qty * unitPrice;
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
