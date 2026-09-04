/// What kind of shop this is, and what that changes.
///
/// The question this answers: how do hardware shops, boutiques, malls and
/// "many others" get served without a new product each time.
///
/// They do not need one. `supermarket_pos` and `agri_pos` already have
/// byte-identical `products` tables -- the same columns, the same types, the
/// same defaults -- so they are one product shipped twice. Adding a hardware
/// build and a boutique build would be a third and fourth copy of a schema
/// that has never differed, plus two more control apps, two more installers,
/// two more icons and two more things to keep in step.
///
/// What actually differs between trades is small and none of it is structural:
///
///   * what the thing on the shelf is *called* -- an item, a garment, a tool;
///   * which optional fields are worth showing -- expiry matters to a grocer
///     and never to a hardware shop; size and colour matter to a boutique and
///     to nobody else;
///   * what the categories start out as, so a new shop is not typing them
///     from nothing.
///
/// So the trade is a setting, chosen once at setup. It changes wording and
/// which fields appear. It does not change the schema, because there is
/// nothing there to change -- which is exactly why one product can serve all
/// of them.
class TradeProfile {
  const TradeProfile({
    required this.id,
    required this.label,
    required this.itemNoun,
    required this.itemNounPlural,
    required this.categories,
    this.showsExpiry = false,
    this.showsUnit = false,
    this.showsSizeAndColour = false,
    this.showsBatch = false,
  });

  /// Stored, so it must never change once shops are running on it.
  final String id;

  /// What the owner picked it by.
  final String label;

  /// "item", "garment", "tool". Used wherever the screen would otherwise say
  /// "product", which is a word from the database rather than from the trade.
  final String itemNoun;
  final String itemNounPlural;

  /// Seeded on first setup so the categories list is not empty on day one.
  /// Only a starting point -- nothing stops a shop renaming or replacing them.
  final List<String> categories;

  /// Expiry dates matter to anyone selling food or medicine and to nobody
  /// else. A hardware shop asked for an expiry date on a hinge learns to
  /// ignore the field, and a field everybody ignores is a field that hides
  /// the ones that matter.
  final bool showsExpiry;

  /// Kilogram, metre, litre. A boutique sells things, not quantities of them.
  final bool showsUnit;

  /// The two a boutique cannot work without and no other trade wants.
  final bool showsSizeAndColour;

  /// Batch numbers: pharmacy and anything else that gets recalled.
  final bool showsBatch;

  /// The trades this serves out of the box.
  ///
  /// Adding one is a line here, not a product. That is the whole point: a
  /// stationer or a phone-accessory kiosk is a new entry, not a new build, a
  /// new installer and a new icon.
  static const all = <TradeProfile>[
    TradeProfile(
      id: 'general',
      label: 'General shop',
      itemNoun: 'item',
      itemNounPlural: 'items',
      categories: ['General'],
      showsUnit: true,
    ),
    TradeProfile(
      id: 'groceries',
      label: 'Groceries and supermarket',
      itemNoun: 'item',
      itemNounPlural: 'items',
      categories: [
        'Foodstuff',
        'Drinks',
        'Household',
        'Toiletries',
        'Frozen',
      ],
      showsExpiry: true,
      showsUnit: true,
    ),
    TradeProfile(
      id: 'hardware',
      label: 'Hardware and building supplies',
      itemNoun: 'item',
      itemNounPlural: 'stock',
      categories: [
        'Cement and aggregates',
        'Timber',
        'Steel and roofing',
        'Plumbing',
        'Electrical',
        'Paint',
        'Tools',
        'Fixings',
      ],
      // Sold by the bag, the metre and the piece, all on one counter.
      showsUnit: true,
    ),
    TradeProfile(
      id: 'boutique',
      label: 'Boutique and clothing',
      itemNoun: 'garment',
      itemNounPlural: 'garments',
      categories: [
        'Dresses',
        'Tops',
        'Trousers',
        'Shoes',
        'Bags',
        'Accessories',
      ],
      showsSizeAndColour: true,
    ),
    TradeProfile(
      id: 'mall',
      label: 'Mall shop',
      itemNoun: 'item',
      itemNounPlural: 'items',
      categories: ['General', 'Electronics', 'Homeware', 'Gifts'],
      showsUnit: true,
    ),
    TradeProfile(
      id: 'agriculture',
      label: 'Agricultural inputs',
      itemNoun: 'input',
      itemNounPlural: 'inputs',
      categories: ['Seed', 'Fertiliser', 'Pesticide', 'Feed', 'Equipment'],
      showsExpiry: true,
      showsUnit: true,
    ),
    TradeProfile(
      id: 'pharmacy',
      label: 'Pharmacy',
      itemNoun: 'medicine',
      itemNounPlural: 'medicines',
      categories: ['Prescription', 'Over the counter', 'Consumables'],
      showsExpiry: true,
      showsBatch: true,
    ),
  ];

  /// The trade with this id, or the general shop.
  ///
  /// Never throws and never returns null. A stored id from a newer version --
  /// a shop that synced a trade this build has not heard of -- must leave the
  /// till working with sensible wording rather than refusing to open.
  static TradeProfile byId(String? id) => all.firstWhere(
        (t) => t.id == id,
        orElse: () => all.first,
      );

  /// The default, and what every existing shop gets: nothing about a till that
  /// is already trading should change because this setting was added.
  static TradeProfile get fallback => all.first;
}
