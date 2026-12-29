/// A query can combine words from the source name, translated name, and technical fields.
class CatalogQuery {
  CatalogQuery(String text)
    : words = text
          .toLowerCase()
          .replaceAllMapped(RegExp(r'[\u3400-\u9fff]+'), (m) => ' ${m[0]} ')
          .trim()
          .split(RegExp(r'\s+'))
          .where((s) => s.isNotEmpty)
          .toList(growable: false);
  final List<String> words;

  static final _grade = RegExp(
    r'^(军用?|民用?|工业?|隐形?|竞速?|mil(?:itary)?|civil(?:ian)?|ind(?:ustrial)?|stealth|comp(?:etition)?)\s*([a-d])$',
    caseSensitive: false,
  );

  bool matchesEquipment(String rating, Iterable<Object?> fields) {
    // Keep the grade bound to its class even when the item name contains A-D.
    final pair = _grade.firstMatch(words.join(' '));
    if (pair != null && rating.isNotEmpty) {
      return rating.toLowerCase().contains('${pair[1]} ${pair[2]}');
    }
    return matches([rating, ...fields]);
  }

  static final _modelSeparator = RegExp(r'[-‐‑‒–—_ .]+');
  static final _modelHint = RegExp(r'\d');
  bool get isNotEmpty => words.isNotEmpty;
  bool matches(Iterable<Object?> fields) {
    if (words.isEmpty) return true;
    final haystack = fields.whereType<Object>().join('\n').toLowerCase();
    if (words.every(haystack.contains)) return true;
    // Match model codes such as P4AR, P4-AR and F7C_M across typography.
    // Keep field boundaries so an item's identifier cannot join its name.
    if (!words.any(_modelHint.hasMatch)) return false;
    final compact = haystack.replaceAll(_modelSeparator, '');
    return words.every((part) {
      if (haystack.contains(part)) return true;
      final bare = part.replaceAll(_modelSeparator, '');
      return bare.length >= 2 &&
          _modelHint.hasMatch(bare) &&
          bare.contains(RegExp(r'[a-z]')) &&
          compact.contains(bare);
    });
  }
}
