import 'package:flutter_test/flutter_test.dart';
import 'package:theye_pos/theye_pos.dart';

/// The trade a shop is in, and why it is a setting rather than a product.
void main() {
  test('the trades cover what was asked for', () {
    // Hardware, boutiques and malls were the three named. None of them is a
    // separate build.
    final ids = TradeProfile.all.map((t) => t.id).toList();
    expect(ids, containsAll(['hardware', 'boutique', 'mall']));
  });

  test('every trade is distinct and completely filled in', () {
    final ids = TradeProfile.all.map((t) => t.id).toSet();
    expect(ids, hasLength(TradeProfile.all.length),
        reason: 'a duplicate id would make one trade unreachable');
    for (final t in TradeProfile.all) {
      expect(t.label.trim(), isNotEmpty);
      expect(t.itemNoun.trim(), isNotEmpty);
      expect(t.itemNounPlural.trim(), isNotEmpty);
      expect(t.categories, isNotEmpty,
          reason: 'a shop should not start with an empty category list');
    }
  });

  test('an unknown trade falls back rather than throwing', () {
    // A till that synced a profile from a newer build must still open, with
    // sensible wording, rather than refusing to start over a string it does
    // not recognise.
    expect(TradeProfile.byId('a_trade_from_next_year').id, 'general');
    expect(TradeProfile.byId(null).id, 'general');
    expect(TradeProfile.byId('').id, 'general');
  });

  test('the fields each trade shows are the ones it actually uses', () {
    // A field everybody ignores hides the ones that matter.
    expect(TradeProfile.byId('boutique').showsSizeAndColour, isTrue);
    expect(TradeProfile.byId('boutique').showsExpiry, isFalse,
        reason: 'nothing in a boutique has an expiry date');
    expect(TradeProfile.byId('hardware').showsExpiry, isFalse,
        reason: 'a hinge does not expire');
    expect(TradeProfile.byId('hardware').showsUnit, isTrue,
        reason: 'sold by the bag, the metre and the piece on one counter');
    expect(TradeProfile.byId('groceries').showsExpiry, isTrue);
    expect(TradeProfile.byId('pharmacy').showsBatch, isTrue,
        reason: 'batch numbers are how a recall is answered');
  });

  test('a profile written before trades existed reads as a general shop', () {
    // The compatibility that matters: no till already trading may have its
    // wording or its fields change because this setting was added.
    final old = PosProfile.fromJson({'companyName': 'Kabalagala Stores'});
    expect(old.trade, 'general');
    expect(TradeProfile.byId(old.trade).id, 'general');
  });

  test('the trade survives being written and read back', () {
    final saved = PosProfile(companyName: 'Ntinda Hardware', trade: 'hardware');
    final read = PosProfile.fromJson(saved.toJson());
    expect(read.trade, 'hardware');
    expect(TradeProfile.byId(read.trade).itemNounPlural, 'stock');
  });
}
