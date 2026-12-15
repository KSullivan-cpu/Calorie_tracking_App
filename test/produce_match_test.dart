import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:calorie_tracking_app/data/enums.dart';
import 'package:calorie_tracking_app/data/lookup/food_match.dart';
import 'package:calorie_tracking_app/data/produce/category_fallback.dart';
import 'package:calorie_tracking_app/data/produce/produce_entry.dart';
import 'package:calorie_tracking_app/data/produce/produce_reference.dart';
import 'package:calorie_tracking_app/features/entry/item_resolver.dart';

/// Addendum A4 / A5 — produce matching, category fallback, cup precedence.
void main() {
  // The real bundled list, so content changes are covered too.
  final ref = ProduceReference.fromRows(
      (jsonDecode(File('assets/produce.json').readAsStringSync()) as List)
          .cast<Map<String, dynamic>>());

  ProduceMatchKind? kind(String s) => ref.classify(s)?.kind;
  String? name(String s) => ref.classify(s)?.entry.name;

  group('A4 produce matching', () {
    test('exact and plural auto-fill', () {
      expect(kind('banana'), ProduceMatchKind.auto);
      expect(kind('bananas'), ProduceMatchKind.auto);
      expect(name('collards'), 'collard greens');
    });

    test('last word (+ cut word) auto-fills', () {
      expect(name('fresh blueberries'), 'blueberry');
      expect(kind('fresh blueberries'), ProduceMatchKind.auto);
      expect(name('carrot sticks'), 'carrot');
      expect(kind('carrot sticks'), ProduceMatchKind.auto);
      expect(name('baby spinach'), 'spinach');
      expect(kind('broccoli florets'), ProduceMatchKind.auto);
    });

    test('criterion 4: "orange chicken" needs confirm, no auto', () {
      expect(kind('orange chicken'), ProduceMatchKind.confirm);
      expect(ref.match('orange chicken'), isNull);
      expect(ref.matchCandidate('orange chicken')?.name, 'orange');
    });

    test('other contains-only matches confirm', () {
      expect(kind('apple pie'), ProduceMatchKind.confirm);
      expect(kind('orange juice'), ProduceMatchKind.confirm);
      expect(kind('spinach and feta wrap'), ProduceMatchKind.confirm);
    });

    test('produce word after with / and / & confirms', () {
      expect(kind('beef with broccoli'), ProduceMatchKind.confirm);
      expect(kind('chicken and broccoli'), ProduceMatchKind.confirm);
      expect(kind('chicken & broccoli'), ProduceMatchKind.confirm);
    });

    test('whole words only; bare "pepper" dropped', () {
      expect(ref.classify('pearl barley'), isNull);
      expect(ref.classify('black pepper'), isNull);
      expect(name('red bell pepper'), 'bell pepper');
    });

    test('criterion 5: new list items auto-fill (multi-word keys win)', () {
      expect(name('collard greens'), 'collard greens');
      expect(name('black beans'), 'black beans');
      expect(name('green beans'), 'green beans');
      expect(name('lentils'), 'lentils');
      expect(name('garbanzo beans'), 'chickpeas');
      expect(ref.match('black beans')!.cls, ProduceClass.veggie);
    });
  });

  group('A5.3 category fallback', () {
    test('confirmed category names map to a class', () {
      expect(categoryCups('Frozen Vegetables', 'X')!.cls, ProduceClass.veggie);
      expect(categoryCups('Pre-Packaged Fruit & Vegetables', 'KIWI')!.cls,
          ProduceClass.veggie);
      expect(categoryCups('Other vegetables and combinations', 'Asparagus, raw'),
          isNotNull);
      final beans = categoryCups('Canned & Bottled Beans', 'BLACK BEANS')!;
      expect(beans.cls, ProduceClass.veggie);
      expect(beans.gramsPerCup, kLegumeGramsPerCup);
      expect(categoryCups('Fruits and Fruit Juices', 'Mangos, raw')!.cls,
          ProduceClass.fruit);
    });

    test('mixes, dishes, drinks and juice stay out', () {
      expect(categoryCups('Vegetable and Lentil Mixes', 'LENTILS'), isNull);
      expect(categoryCups('Bean, pea, legume dishes', 'Lentil curry'), isNull);
      expect(categoryCups('Stir-fry and soy-based sauce mixtures',
          'Orange chicken'), isNull);
      expect(categoryCups('Fruits and Fruit Juices', 'Mango nectar, canned'),
          isNull);
      expect(categoryCups(null, 'Asparagus'), isNull);
    });
  });

  group('fillFor cup precedence', () {
    const orangeChicken = FoodMatch(
      description: 'Orange chicken',
      caloriesPer100g: 262,
      foodCategory: 'Stir-fry and soy-based sauce mixtures',
    );
    const asparagus = FoodMatch(
      description: 'Asparagus, raw',
      caloriesPer100g: 20,
      foodCategory: 'Vegetables and Vegetable Products',
    );

    test('candidate unconfirmed -> 0 cups; confirmed -> fruit cups', () {
      final cand = ref.matchCandidate('orange chicken');
      final off = fillFor(
          produceRef: ref,
          produceCandidate: cand,
          match: orangeChicken,
          qty: 100,
          unit: FoodUnit.g);
      expect(off.fruitCups, isNull);
      expect(off.cupsEstimated, isFalse);
      final on = fillFor(
          produceRef: ref,
          produceCandidate: cand,
          produceConfirmed: true,
          match: orangeChicken,
          qty: 100,
          unit: FoodUnit.g);
      expect(on.fruitCups, closeTo(100 / 131, 0.001));
    });

    test('list miss + veg category -> estimated cups', () {
      final f = fillFor(
          produceRef: ref, match: asparagus, qty: 130, unit: FoodUnit.g);
      expect(f.veggieCups, closeTo(1.0, 0.001));
      expect(f.cupsEstimated, isTrue);
    });

    test('seeded list beats category and is not estimated', () {
      final f = fillFor(
          produceRef: ref,
          produceEntry: ref.match('collard greens'),
          match: asparagus,
          qty: 6,
          unit: FoodUnit.oz);
      expect(f.veggieCups, closeTo(6 * 28.3495 / 190, 0.001));
      expect(f.cupsEstimated, isFalse);
    });
  });
}
