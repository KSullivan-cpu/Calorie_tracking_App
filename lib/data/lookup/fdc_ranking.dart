import 'food_match.dart';

/// Addendum A2 + A3.1–3.2 — FDC candidate ranking (pure, unit-tested).
///
/// Scoring is unchanged from Slice 1/2 except:
/// - **A2 phrase-first:** a multi-word query whose words all appear in the
///   description gets [_phraseBonus], which beats the head-noun bonus, so
///   "chicken alfredo" picks the dish, not plain chicken. Single-word queries
///   are unchanged ("eggs" still beats "bread, egg").
/// - **A3.2 tie-break:** candidates that report added sugar get a small boost.
/// - **A3.1 auto-switch:** see [applyAddedSugarSwitch].

const _headNounBonus = 150.0;
const _phraseBonus = 250.0;
const _addedSugarTieBreak = 3.0;

/// "whole" marks the base food (whole egg vs yolk / white, whole milk).
const _wholeBonus = 5.0;

/// Description words that signal a processed/non-base variant.
const _processed = [
  'dried', 'dehydrated', 'chip', 'juice', 'fried', 'sweetened', 'canned',
  'sauce', 'powder', 'baby food', 'cooked', 'frozen', 'jam', 'jelly',
  'syrup', 'candied', 'roasted', 'smoked', 'cured', 'breaded',
];

String _singular(String w) =>
    (w.endsWith('s') && !w.endsWith('ss')) ? w.substring(0, w.length - 1) : w;

/// Lowercase letter-only words, singularized ("Frosted Flakes" -> frosted, flake).
List<String> wordsOf(String s) => s
    .toLowerCase()
    .split(RegExp(r'[^a-z]+'))
    .where((t) => t.isNotEmpty)
    .map(_singular)
    .toList();

/// The description's first word equals the query's first word (S/plural aware).
bool headNounMatch(String description, String query) {
  final q = wordsOf(query);
  final d = wordsOf(description);
  return q.isNotEmpty && d.isNotEmpty && d.first == q.first;
}

/// Every query word appears somewhere in the description (any order).
bool phraseMatch(String description, String query) {
  final q = wordsOf(query);
  if (q.isEmpty) return false;
  final d = wordsOf(description).toSet();
  return q.every(d.contains);
}

bool isMultiWord(String query) => wordsOf(query).length > 1;

/// The name rule a candidate must pass for [query]: phrase (multi-word) or
/// head-noun (single word). Used by the A3.1 auto-switch guard.
bool passesNameRule(String description, String query) =>
    isMultiWord(query)
        ? phraseMatch(description, query)
        : headNounMatch(description, query);

double scoreCandidate({
  required String description,
  required String dataType,
  required double caloriesPer100g,
  required bool reportsAddedSugar,
  required String query,
}) {
  final desc = description.toLowerCase();
  final q = query.toLowerCase().trim();

  double s = 0;
  s += switch (dataType) {
    'Foundation' || 'SR Legacy' => 100,
    'Survey (FNDDS)' => 60,
    'Branded' => 20,
    _ => 0,
  };

  // Usable nutrition is the biggest factor — never auto-pick an empty entry.
  s += caloriesPer100g > 0 ? 50 : -200;

  if (desc == q) s += 40;
  if (desc.startsWith(q)) s += 20;
  if (desc.contains(q)) s += 10;
  if (desc.contains('raw')) s += 15;
  if (desc.contains('whole')) s += _wholeBonus;

  if (headNounMatch(description, query)) s += _headNounBonus;
  if (isMultiWord(query) && phraseMatch(description, query)) s += _phraseBonus;

  for (final w in _processed) {
    if (desc.contains(w)) s -= 25;
  }

  if (reportsAddedSugar) s += _addedSugarTieBreak;

  s -= desc.length * 0.05; // plainer (shorter) descriptions edge ahead
  return s;
}

/// A3.1: if the top match doesn't report added sugar, promote the best-ranked
/// candidate that does — only if it passes the same name rule and its
/// kcal/100 g is within [tolerance] of the top match. Otherwise unchanged.
List<FoodMatch> applyAddedSugarSwitch(
  List<FoodMatch> ranked,
  String query, {
  double tolerance = 0.15,
}) {
  if (ranked.isEmpty || ranked.first.reportsAddedSugar) return ranked;
  final topKcal = ranked.first.caloriesPer100g;
  if (topKcal <= 0) return ranked;
  for (var i = 1; i < ranked.length; i++) {
    final c = ranked[i];
    if (!c.reportsAddedSugar || c.caloriesPer100g <= 0) continue;
    if (!passesNameRule(c.description, query)) continue;
    if ((c.caloriesPer100g - topKcal).abs() / topKcal > tolerance) continue;
    return [c, ...ranked.sublist(0, i), ...ranked.sublist(i + 1)];
  }
  return ranked;
}
