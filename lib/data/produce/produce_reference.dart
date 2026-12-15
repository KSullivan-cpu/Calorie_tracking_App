import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import 'package:calorie_tracking_app/data/enums.dart';
import 'produce_entry.dart';

const double _gramsPerOz = 28.3495;

/// Result of sizing a produce entry to a portion: grams (for FDC macro scaling)
/// + cups (for the fruit/veggie metric). Either is null when the unit can't be
/// resolved (e.g. "item" on a non-countable produce).
class ProduceResolution {
  final double? grams;
  final double? cups;
  final ProduceClass cls;
  const ProduceResolution({this.grams, this.cups, required this.cls});
}

/// Addendum A4: how strongly a food name matched the produce list.
/// [auto] fills cups (and sizes) from the list; [confirm] only offers
/// "counts as fruit/veggie? — check" until the user confirms.
enum ProduceMatchKind { auto, confirm }

class ProduceMatch {
  final ProduceEntry entry;
  final ProduceMatchKind kind;
  const ProduceMatch(this.entry, this.kind);
}

class _Key {
  final List<String> toks;
  final ProduceEntry entry;
  const _Key(this.toks, this.entry);
}

/// The bundled, read-only seeded produce reference (Decision 5). Loaded once at
/// startup from `assets/produce.json`. Authoring forms accepted per row:
///   countable:     { cupsPerItem, gramsPerItem }   (grams-per-cup derived)
///   non-countable: { gramsPerCup }                 (e.g. berries, greens)
/// `gramsPerItem` may also be supplied alongside `gramsPerCup` for countables.
class ProduceReference {
  final List<_Key> _keys; // longest (most tokens) first
  ProduceReference._(this._keys);

  static Future<ProduceReference> load([
    String assetPath = 'assets/produce.json',
  ]) async {
    final raw = await rootBundle.loadString(assetPath);
    return ProduceReference.fromRows(
        (jsonDecode(raw) as List).cast<Map<String, dynamic>>());
  }

  /// Build from already-decoded rows (also the unit-test seam).
  factory ProduceReference.fromRows(List<Map<String, dynamic>> rows) {
    final keys = <_Key>[];
    for (final m in rows) {
      final cupsPerItem = (m['cupsPerItem'] as num?)?.toDouble();
      final gramsPerItem = (m['gramsPerItem'] as num?)?.toDouble();
      final explicit = (m['gramsPerCup'] as num?)?.toDouble();
      final gramsPerCup = explicit ??
          ((gramsPerItem != null && cupsPerItem != null && cupsPerItem != 0)
              ? gramsPerItem / cupsPerItem
              : null);
      if (gramsPerCup == null) continue; // malformed row -> skip

      final entry = ProduceEntry(
        name: (m['name'] as String).trim(),
        aliases: ((m['aliases'] as List?) ?? const [])
            .map((a) => a.toString())
            .toList(),
        cls: (m['class'] == 'fruit') ? ProduceClass.fruit : ProduceClass.veggie,
        gramsPerCup: gramsPerCup,
        gramsPerItem: gramsPerItem,
      );
      for (final k in [entry.name, ...entry.aliases]) {
        final t = produceTokens(k);
        if (t.isNotEmpty) keys.add(_Key(t, entry));
      }
    }
    keys.sort((a, b) {
      final c = b.toks.length.compareTo(a.toks.length);
      return c != 0 ? c : b.toks.join(' ').length.compareTo(a.toks.join(' ').length);
    });
    return ProduceReference._(keys);
  }

  /// A4 cut words: "carrot sticks", "apple slices" still auto-fill.
  static const cutWords = [
    'stick', 'slice', 'chunk', 'wedge', 'spear', 'floret',
    'half', 'halves', 'piece', 'strip', 'ring', 'cube', 'leaf', 'leaves',
  ];

  /// A produce word right after one of these is part of a dish
  /// ("beef with broccoli") -> confirm, not auto.
  static const _connectors = {'with', 'and', 'n'};

  /// Addendum A4 matcher (whole words only):
  ///  1. exact name / alias (plural-tolerant)            -> auto
  ///  2. produce word(s) are the last word(s), optionally
  ///     followed by one cut word, not after with/and/&  -> auto
  ///  3. produce word(s) appear anywhere else            -> confirm
  ProduceMatch? classify(String foodName) {
    final toks = produceTokens(foodName);
    if (toks.isEmpty) return null;

    for (final k in _keys) {
      if (k.toks.length == toks.length && _seqAt(toks, 0, k.toks)) {
        return ProduceMatch(k.entry, ProduceMatchKind.auto);
      }
    }

    ProduceMatch? confirm;
    final endsWithCut = toks.length > 1 && _isCutWord(toks.last);
    for (final k in _keys) {
      for (final end in [toks.length, if (endsWithCut) toks.length - 1]) {
        final start = end - k.toks.length;
        if (start < 0 || !_seqAt(toks, start, k.toks)) continue;
        final prev = start > 0 ? toks[start - 1] : null;
        if (prev != null && _connectors.contains(prev)) {
          confirm ??= ProduceMatch(k.entry, ProduceMatchKind.confirm);
        } else {
          return ProduceMatch(k.entry, ProduceMatchKind.auto);
        }
      }
    }

    if (confirm != null) return confirm;
    for (final k in _keys) {
      for (var s = 0; s + k.toks.length <= toks.length; s++) {
        if (_seqAt(toks, s, k.toks)) {
          return ProduceMatch(k.entry, ProduceMatchKind.confirm);
        }
      }
    }
    return null;
  }

  /// Auto-fill match only (exact / last-word). Sizing authority for produce.
  ProduceEntry? match(String foodName) {
    final m = classify(foodName);
    return m?.kind == ProduceMatchKind.auto ? m!.entry : null;
  }

  /// Contains-only match that needs the user's "counts as fruit/veggie?" OK.
  ProduceEntry? matchCandidate(String foodName) {
    final m = classify(foodName);
    return m?.kind == ProduceMatchKind.confirm ? m!.entry : null;
  }

  static bool _isCutWord(String t) => cutWords.any((c) => _tokEq(t, c));

  static bool _seqAt(List<String> toks, int start, List<String> key) {
    for (var i = 0; i < key.length; i++) {
      if (!_tokEq(toks[start + i], key[i])) return false;
    }
    return true;
  }

  /// Input token [a] equals key token [b], allowing simple plurals.
  static bool _tokEq(String a, String b) =>
      a == b ||
      a == '${b}s' ||
      a == '${b}es' ||
      (b.endsWith('y') && a == '${b.substring(0, b.length - 1)}ies');

  /// Size an entry to (qty, unit): grams for macro scaling + cups for the metric.
  ProduceResolution resolve(ProduceEntry e, double qty, FoodUnit unit) {
    double? grams;
    switch (unit) {
      case FoodUnit.g:
        grams = qty;
      case FoodUnit.oz:
        grams = qty * _gramsPerOz;
      case FoodUnit.cups:
        grams = qty * e.gramsPerCup;
      case FoodUnit.item:
        grams = e.gramsPerItem == null ? null : qty * e.gramsPerItem!;
    }
    final cups = grams == null ? null : grams / e.gramsPerCup;
    return ProduceResolution(grams: grams, cups: cups, cls: e.cls);
  }
}

/// Lowercase whole-word tokens; "&" reads as "and".
List<String> produceTokens(String s) => s
    .toLowerCase()
    .replaceAll('&', ' and ')
    .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
    .trim()
    .split(' ')
    .where((t) => t.isNotEmpty)
    .toList();
