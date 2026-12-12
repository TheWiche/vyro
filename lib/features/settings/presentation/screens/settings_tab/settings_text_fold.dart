/// Case- and accent-insensitive text folding for the settings search.
///
/// Intentionally self-contained (no dependency on other search helpers).
/// "Caché" -> "cache", "Música" -> "musica", "Año" -> "ano", "Wi-Fi" -> "wifi".
String foldSettingsText(String input) {
  final lower = input.toLowerCase();
  final out = StringBuffer();
  for (final rune in lower.runes) {
    // Combining diacritical marks (already decomposed input).
    if (rune >= 0x0300 && rune <= 0x036F) continue;
    final ch = String.fromCharCode(rune);
    if (ch == '-' || ch == '‐' || ch == '‑' || ch == '–') {
      continue;
    }
    out.write(_foldMap[ch] ?? ch);
  }
  return out.toString();
}

/// Splits a query into folded, non-empty tokens.
List<String> foldSettingsTokens(String query) => foldSettingsText(
  query,
).split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList(growable: false);

const Map<String, String> _foldMap = {
  'á': 'a',
  'à': 'a',
  'ä': 'a',
  'â': 'a',
  'ã': 'a',
  'å': 'a',
  'ā': 'a',
  'é': 'e',
  'è': 'e',
  'ë': 'e',
  'ê': 'e',
  'ē': 'e',
  'í': 'i',
  'ì': 'i',
  'ï': 'i',
  'î': 'i',
  'ī': 'i',
  'ó': 'o',
  'ò': 'o',
  'ö': 'o',
  'ô': 'o',
  'õ': 'o',
  'ō': 'o',
  'ú': 'u',
  'ù': 'u',
  'ü': 'u',
  'û': 'u',
  'ū': 'u',
  'ñ': 'n',
  'ç': 'c',
  'ý': 'y',
  'ÿ': 'y',
  '“': '"',
  '”': '"',
  '’': "'",
  '‘': "'",
};
