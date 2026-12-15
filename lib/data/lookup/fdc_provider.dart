import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:http/http.dart' as http;

import 'fdc_ranking.dart';
import 'food_match.dart';
import 'lookup_provider.dart';

/// USDA FoodData Central implementation of [LookupProvider] (Decision 1).
///
/// One network call per search: GET /foods/search. Search-result nutrients are
/// matched by FDC's stable nutrient *number* (the search payload nests them as
/// either `nutrientNumber`/`value` or `number`/`amount`) and treated as per-100g.
/// Candidates are scored so the auto-picked top match is the plain whole food
/// with real nutrients, not an empty entry or a processed variant. The full
/// scored list is returned for change-match.
///
/// The API key comes from the compile-time environment (`--dart-define=
/// FDC_API_KEY=...`) so it never lives in the repo. Empty key => empty results.
class FdcProvider implements LookupProvider {
  FdcProvider({
    this.apiKey = const String.fromEnvironment('FDC_API_KEY'),
    this.pageSize = 25,
    http.Client? client,
  }) : _injectedClient = client;

  final String apiKey;
  final int pageSize;

  /// Test seam: when supplied, this client is reused (and never closed here).
  /// In production it stays null and every [search] uses a fresh client that is
  /// closed afterward — USDA's nginx drops idle keep-alive connections, and
  /// reusing a stale socket yields intermittent nginx HTTP 400s.
  final http.Client? _injectedClient;

  static const _base = 'https://api.nal.usda.gov/fdc/v1/foods/search';
  static const _detailBase = 'https://api.nal.usda.gov/fdc/v1/food';
  static const _maxAttempts = 3; // 1 attempt + 2 retries
  static const _userAgent = 'CalorieTrackingApp/0.1 (personal use)';

  // FDC nutrient numbers (stable across data releases).
  static const _nCalories = '208';
  // Foundation foods often omit 208 and report energy as Atwater kcal instead.
  static const _nEnergyAtwaterSpecific = '958';
  static const _nEnergyAtwaterGeneral = '957';
  static const _nProtein = '203';
  static const _nCarbs = '205';
  static const _nFats = '204';
  static const _nFiber = '291';
  static const _nAddedSugar = '539';

  @override
  Future<List<FoodMatch>> search(String query) async {
    final q = query.trim();
    if (q.isEmpty || apiKey.isEmpty) return const [];

    final uri = Uri.parse(_base).replace(queryParameters: {
      'api_key': apiKey,
      'query': q,
      'pageSize': '$pageSize',
      'dataType': 'Foundation,SR Legacy,Survey (FNDDS),Branded',
    });

    final raw = await _getWithRetry(uri, q);

    final body = jsonDecode(raw) as Map<String, dynamic>;
    final foods =
        ((body['foods'] as List?) ?? const []).whereType<Map<String, dynamic>>().toList();

    debugPrint('FDC "$q" -> ${foods.length} results');

    // Score then sort (desc), with original-index tiebreak for stability.
    final indexed = [for (var i = 0; i < foods.length; i++) (i, foods[i])];
    indexed.sort((a, b) {
      final s = _score(b.$2, q).compareTo(_score(a.$2, q));
      return s != 0 ? s : a.$1.compareTo(b.$1);
    });

    // Dedupe by description (case-insensitive), keeping the highest-scored.
    final seen = <String>{};
    final out = <FoodMatch>[];
    for (final e in indexed) {
      final m = _toMatch(e.$2);
      if (seen.add(m.description.toLowerCase().trim())) out.add(m);
    }
    // Addendum A3.1: prefer a match that reports added sugar (guarded).
    return applyAddedSugarSwitch(out, q);
  }

  @override
  Future<FoodMatch> resolveMeasures(FoodMatch match) async {
    final id = match.sourceId;
    if (id == null || id.isEmpty || match.measures.isNotEmpty || apiKey.isEmpty) {
      return match;
    }

    final uri = Uri.parse('$_detailBase/$id')
        .replace(queryParameters: {'api_key': apiKey});

    try {
      final raw = await _getWithRetry(uri, 'detail $id');
      final body = jsonDecode(raw) as Map<String, dynamic>;
      final measures = <HouseholdMeasure>[];
      for (final p in (body['foodPortions'] as List?) ?? const []) {
        if (p is! Map) continue;
        final g = p['gramWeight'];
        if (g is! num) continue;
        final unitName =
            (p['measureUnit'] is Map) ? p['measureUnit']['name'] : null;
        final desc =
            (p['portionDescription'] ?? p['modifier'] ?? unitName ?? '')
                .toString();
        measures.add(
            HouseholdMeasure(description: desc, gramWeight: g.toDouble()));
      }
      return measures.isEmpty ? match : match.copyWith(measures: measures);
    } catch (_) {
      return match;
    }
  }

  /// GET with a fresh connection per attempt + bounded retry. USDA's nginx
  /// intermittently returns HTTP 400 when a stale keep-alive socket is reused,
  /// so each attempt uses its own client (closed after) and transient failures
  /// retry with a short backoff. Throws if every attempt fails (→ manual path).
  Future<String> _getWithRetry(Uri uri, String q) async {
    Object? lastError;
    for (var attempt = 1; attempt <= _maxAttempts; attempt++) {
      final client = _injectedClient ?? http.Client();
      try {
        final res = await client.get(uri, headers: const {
          'User-Agent': _userAgent,
          'Accept': 'application/json',
        });
        if (res.statusCode == 200) return res.body;
        final snippet =
            res.body.length > 200 ? res.body.substring(0, 200) : res.body;
        debugPrint('FDC "$q" attempt $attempt -> HTTP ${res.statusCode}: $snippet');
        lastError = Exception('FDC search failed (HTTP ${res.statusCode})');
        if (res.statusCode == 404) break; // deterministic not-found; don't retry
      } catch (e) {
        debugPrint('FDC "$q" attempt $attempt -> $e');
        lastError = e;
      } finally {
        if (_injectedClient == null) client.close();
      }
      if (attempt < _maxAttempts) {
        await Future<void>.delayed(Duration(milliseconds: 200 * attempt));
      }
    }
    throw lastError ?? Exception('FDC search failed');
  }

  /// Calories per 100 g: nutrient 208, else Atwater specific (958), else
  /// Atwater general (957). Without the fallback, Foundation foods such as
  /// "Chicken, breast, boneless, skinless, raw" read as 0 kcal and sink.
  double _calories(List nutrients) {
    for (final n in [
      _nCalories,
      _nEnergyAtwaterSpecific,
      _nEnergyAtwaterGeneral,
    ]) {
      if (_hasNutrient(nutrients, n)) {
        final v = _nutrient(nutrients, n);
        if (v > 0) return v;
      }
    }
    return 0;
  }

  /// True when FDC reported this nutrient at all (even as 0).
  bool _hasNutrient(List nutrients, String number) {
    for (final raw in nutrients) {
      if (raw is! Map) continue;
      final numStr = (raw['nutrientNumber'] ?? raw['number'])?.toString();
      if (numStr == number && (raw['value'] ?? raw['amount']) is num) {
        return true;
      }
    }
    return false;
  }

  double _nutrient(List nutrients, String number) {
    for (final raw in nutrients) {
      if (raw is! Map) continue;
      final numStr = (raw['nutrientNumber'] ?? raw['number'])?.toString();
      if (numStr == number) {
        final v = raw['value'] ?? raw['amount'];
        // Foundation "carbohydrate, by difference" can come back slightly
        // negative (e.g. -0.4 for raw chicken) — never show a negative value.
        if (v is num) return v < 0 ? 0 : v.toDouble();
      }
    }
    return 0;
  }

  /// Scoring lives in fdc_ranking.dart (pure, unit-tested — Addendum A2/A3).
  double _score(Map<String, dynamic> f, String query) {
    final nutrients = (f['foodNutrients'] as List?) ?? const [];
    return scoreCandidate(
      description: (f['description'] ?? '').toString(),
      dataType: (f['dataType'] ?? '').toString(),
      caloriesPer100g: _calories(nutrients),
      reportsAddedSugar: _hasNutrient(nutrients, _nAddedSugar),
      query: query,
    );
  }

  FoodMatch _toMatch(Map<String, dynamic> f) {
    final nutrients = (f['foodNutrients'] as List?) ?? const [];

    final measures = <HouseholdMeasure>[];
    for (final raw in (f['foodMeasures'] as List?) ?? const []) {
      if (raw is! Map) continue;
      final g = raw['gramWeight'];
      if (g is num) {
        measures.add(HouseholdMeasure(
          description:
              (raw['disseminationText'] ?? raw['modifier'] ?? '').toString(),
          gramWeight: g.toDouble(),
        ));
      }
    }

    // A5.3: search payload carries foodCategory as a string (or, rarely, a
    // {description} map).
    final cat = f['foodCategory'];
    final category = (cat is Map ? cat['description'] : cat)?.toString();

    return FoodMatch(
      description: (f['description'] ?? '').toString(),
      foodCategory: category,
      sourceId: f['fdcId']?.toString(),
      caloriesPer100g: _calories(nutrients),
      proteinPer100g: _nutrient(nutrients, _nProtein),
      carbsPer100g: _nutrient(nutrients, _nCarbs),
      fatsPer100g: _nutrient(nutrients, _nFats),
      fiberPer100g: _nutrient(nutrients, _nFiber),
      addedSugarPer100g: _nutrient(nutrients, _nAddedSugar),
      reportsAddedSugar: _hasNutrient(nutrients, _nAddedSugar),
      measures: measures,
    );
  }
}
