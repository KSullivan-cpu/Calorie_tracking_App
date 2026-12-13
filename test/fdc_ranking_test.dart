import 'package:flutter_test/flutter_test.dart';

import 'package:calorie_tracking_app/data/lookup/fdc_ranking.dart';
import 'package:calorie_tracking_app/data/lookup/food_match.dart';

double _s(String desc, String type, String q,
        {double kcal = 100, bool sugar = false}) =>
    scoreCandidate(
      description: desc,
      dataType: type,
      caloriesPer100g: kcal,
      reportsAddedSugar: sugar,
      query: q,
    );

FoodMatch _m(String desc, double kcal, {bool sugar = false}) => FoodMatch(
      description: desc,
      caloriesPer100g: kcal,
      reportsAddedSugar: sugar,
      addedSugarPer100g: sugar ? 30 : 0,
    );

void main() {
  group('name rules', () {
    test('wordsOf singularizes and lowercases', () {
      expect(wordsOf('Frosted Flakes'), ['frosted', 'flake']);
    });
    test('phraseMatch: all words, any order', () {
      expect(phraseMatch('Fettuccine Alfredo with chicken', 'chicken alfredo'),
          isTrue);
      expect(phraseMatch('Chicken, broilers or fryers, raw', 'chicken alfredo'),
          isFalse);
    });
    test('headNounMatch is plural-aware', () {
      expect(headNounMatch('Egg, whole, raw, fresh', 'eggs'), isTrue);
      expect(headNounMatch('Bread, egg', 'eggs'), isFalse);
    });
  });

  group('scoreCandidate (A2)', () {
    test('single word unchanged: "eggs" beats "bread, egg"', () {
      expect(_s('Egg, whole, raw, fresh', 'SR Legacy', 'eggs', kcal: 143),
          greaterThan(_s('Bread, egg', 'SR Legacy', 'eggs', kcal: 287)));
    });
    test('multi word: "chicken alfredo" picks the dish, not plain chicken', () {
      final plain = _s('Chicken, broilers or fryers, meat only, raw',
          'SR Legacy', 'chicken alfredo', kcal: 119);
      final dish = _s('Fettuccine Alfredo with chicken', 'Survey (FNDDS)',
          'chicken alfredo', kcal: 150);
      expect(dish, greaterThan(plain));
    });
    test('"eggs": whole egg beats yolk (one-letter-shorter name)', () {
      expect(
          _s('Eggs, Grade A, Large, egg whole', 'Foundation', 'eggs', kcal: 148),
          greaterThan(_s(
              'Eggs, Grade A, Large, egg yolk', 'Foundation', 'eggs', kcal: 334)));
    });
    test('plain chicken breast with real kcal beats the deli roll', () {
      expect(
          _s('Chicken, breast, boneless, skinless, raw', 'Foundation',
              'chicken breast', kcal: 120),
          greaterThan(_s('Chicken breast, roll, oven-roasted', 'SR Legacy',
              'chicken breast', kcal: 134)));
    });
    test('added-sugar tie-break ranks a reporting match above an equal one', () {
      expect(_s('Frosted flakes', 'Branded', 'frosted flakes', sugar: true),
          greaterThan(_s('Frosted flakes', 'Branded', 'frosted flakes')));
    });
  });

  group('applyAddedSugarSwitch (A3.1)', () {
    test('switches to a guarded match that reports added sugar', () {
      final ranked = [
        _m('Cereals ready-to-eat, frosted flakes', 375),
        _m('Corn flakes', 357, sugar: true), // fails phrase rule
        _m("KELLOGG'S FROSTED FLAKES", 380, sugar: true),
      ];
      final out = applyAddedSugarSwitch(ranked, 'frosted flakes');
      expect(out.first.description, "KELLOGG'S FROSTED FLAKES");
      expect(out.length, 3);
    });
    test('kcal guard: >15% apart -> no switch', () {
      final ranked = [
        _m('Cereals ready-to-eat, frosted flakes', 375),
        _m('Frosted flakes, reduced sugar', 300, sugar: true), // -20%
      ];
      expect(applyAddedSugarSwitch(ranked, 'frosted flakes').first.description,
          'Cereals ready-to-eat, frosted flakes');
    });
    test('top already reports -> unchanged', () {
      final ranked = [
        _m('Frosted flakes', 375, sugar: true),
        _m('Frosted flakes, other', 370, sugar: true),
      ];
      expect(identical(applyAddedSugarSwitch(ranked, 'frosted flakes'), ranked),
          isTrue);
    });
    test('single-word query uses the head-noun rule', () {
      final ranked = [
        _m('Ketchup', 101),
        _m('Tomato ketchup, branded', 100, sugar: true), // head = tomato
        _m('Ketchup, branded', 105, sugar: true),
      ];
      expect(applyAddedSugarSwitch(ranked, 'ketchup').first.description,
          'Ketchup, branded');
    });
  });
}
