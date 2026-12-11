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
  bool get isNotEmpty => words.isNotEmpty;
  bool matches(Iterable<Object?> fields) {
    if (words.isEmpty) return true;
    final haystack = fields.whereType<Object>().join('\n').toLowerCase();
    return words.every(haystack.contains);
  }
}
