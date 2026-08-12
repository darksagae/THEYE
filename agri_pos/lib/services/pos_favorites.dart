import 'package:shared_preferences/shared_preferences.dart';

/// Persisted POS product favourites, scoped per staff username the same way
/// the home-screen profile keys are.
class PosFavorites {
  PosFavorites._();

  static String prefsKey(String username) =>
      'pos_favorite_product_ids_${username.trim().isEmpty ? 'default' : username.trim()}';

  static Future<Set<int>> load(String username) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(prefsKey(username)) ?? const <String>[];
    return {
      for (final value in raw)
        if (int.tryParse(value) != null) int.parse(value),
    };
  }

  static Future<void> save(String username, Set<int> ids) async {
    final prefs = await SharedPreferences.getInstance();
    final sorted = ids.toList()..sort();
    await prefs.setStringList(
      prefsKey(username),
      sorted.map((id) => id.toString()).toList(),
    );
  }

  /// Returns whether [productId] is favourited after the toggle.
  static Future<bool> toggle(String username, int productId) async {
    final ids = await load(username);
    if (!ids.add(productId)) {
      ids.remove(productId);
    }
    await save(username, ids);
    return ids.contains(productId);
  }
}
