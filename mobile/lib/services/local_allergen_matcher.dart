import 'text_folding.dart';

/// Matches only observed label entries. Missing matches never establish safety.
class LocalPreferenceMatch {
  const LocalPreferenceMatch({required this.preference, required this.key,
    required this.category, required this.matchedTerms, required this.message});

  final String preference;
  final String key;
  final String category;
  final List<String> matchedTerms;
  final String message;

  Map<String, dynamic> toJson() => {
    'preference': preference,
    'key': key,
    'category': category,
    'matchedTerms': matchedTerms,
    'message': message,
    'source': 'observed_label',
  };
}

class LocalAllergenMatcher {
  const LocalAllergenMatcher._();

  static const _aliases = <String, List<String>>{
    'milk': ['milk', 'whey', 'casein', 'caseinate', 'butter', 'cream'],
    'egg': ['egg', 'eggs', 'albumen'],
    'peanut': ['peanut', 'peanuts', 'groundnut', 'groundnuts'],
    'tree nut': ['almond', 'almonds', 'cashew', 'cashews', 'walnut', 'walnuts',
      'hazelnut', 'hazelnuts', 'pistachio', 'pistachios'],
    'soy': ['soy', 'soya', 'soybean', 'soybeans'],
    'wheat': ['wheat', 'semolina', 'durum', 'spelt'],
    'fish': ['fish', 'anchovy', 'anchovies', 'salmon', 'tuna'],
    'shellfish': ['shrimp', 'prawn', 'prawns', 'crab', 'lobster'],
    'sesame': ['sesame', 'tahini'],
  };

  static List<String> _tokens(String text) => [
    for (final match in RegExp(r'[\p{L}\p{M}\p{N}]+', unicode: true)
        .allMatches(foldText(text)))
      match.group(0)!,
  ];

  static bool _containsPhrase(List<String> entry, List<String> phrase) {
    if (phrase.isEmpty || phrase.length > entry.length) return false;
    for (var start = 0; start <= entry.length - phrase.length; start++) {
      var equal = true;
      for (var i = 0; i < phrase.length; i++) {
        if (entry[start + i] != phrase[i]) { equal = false; break; }
      }
      if (equal) return true;
    }
    return false;
  }

  static List<LocalPreferenceMatch> match({
    required List<String> ingredients,
    required List<String> preferences,
    List<String> contains = const [],
    List<String> mayContain = const [],
  }) {
    final sources = <String, List<List<String>>>{
      'ingredient': ingredients.map(_tokens).toList(),
      'contains': contains.map(_tokens).toList(),
      'may_contain': mayContain.map(_tokens).toList(),
    };
    final matches = <LocalPreferenceMatch>[];
    final seen = <String>{};
    for (final preference in preferences.take(20)) {
      final raw = _tokens(preference).join(' ');
      if (raw.isEmpty) continue;
      final singular = raw.endsWith('s') && !raw.endsWith('ss')
          ? raw.substring(0, raw.length - 1) : raw;
      final key = _aliases.containsKey(raw) ? raw :
          _aliases.containsKey(singular) ? singular : raw;
      final aliases = _aliases[key] ?? [raw];
      for (final source in sources.entries) {
        final terms = <String>[
          for (final alias in aliases)
            if (source.value.any((entry) => _containsPhrase(entry, _tokens(alias)))) alias,
        ];
        if (terms.isEmpty || !seen.add('$key:${source.key}')) continue;
        final joined = terms.join(', ');
        final message = switch (source.key) {
          'contains' => 'A contains statement mentions your $preference preference ($joined). Check the package.',
          'may_contain' => 'A may-contain statement mentions your $preference preference ($joined). Check the package.',
          _ => 'Your $preference preference: possible ingredient match ($joined). Check the label and manufacturer; this is not an allergy-safety assessment.',
        };
        matches.add(LocalPreferenceMatch(preference: preference.trim(), key: key,
          category: source.key, matchedTerms: terms, message: message));
      }
    }
    return matches;
  }
}
