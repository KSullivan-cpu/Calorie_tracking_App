import 'produce_entry.dart';

/// Addendum A5.3: estimated cups from the FDC match's food category when the
/// food isn't on the seeded produce list. Flagged "estimated cups — check".
class CategoryCups {
  final ProduceClass cls;
  final double gramsPerCup;
  const CategoryCups(this.cls, this.gramsPerCup);
}

// Category names confirmed against live FDC search payloads (2026-12-14).
// Grow on a miss; mixes, dishes, juices, snacks and drinks stay out.
const _veggie = {
  'vegetables and vegetable products', // SR Legacy / Foundation
  'other vegetables and combinations', // FNDDS (plain veg live here too)
  'frozen vegetables', // Branded
  'canned vegetables', // Branded
  'pre-packaged fruit & vegetables', // Branded — counted as veggie (decided)
};
const _legume = {
  'legumes and legume products', // SR Legacy / Foundation
  'beans, peas, legumes', // FNDDS
  'canned & bottled beans', // Branded
};
const _fruit = {
  'fruits and fruit juices', // SR Legacy / Foundation
  'mango and papaya', // FNDDS
  'other fruits and fruit salads', // FNDDS
  'canned fruit', // Branded
};

const kVeggieGramsPerCup = 130.0;
const kFruitGramsPerCup = 150.0;
const kLegumeGramsPerCup = 170.0; // beans count as veggie cups (A5.2)

final _drink = RegExp(r'\b(juice|juices|nectar|nectars|drink|drinks)\b');

CategoryCups? categoryCups(String? category, String description) {
  if (category == null) return null;
  final c = category.trim().toLowerCase();
  if (_drink.hasMatch(description.toLowerCase())) return null;
  if (_veggie.contains(c)) {
    return const CategoryCups(ProduceClass.veggie, kVeggieGramsPerCup);
  }
  if (_legume.contains(c)) {
    return const CategoryCups(ProduceClass.veggie, kLegumeGramsPerCup);
  }
  if (_fruit.contains(c)) {
    return const CategoryCups(ProduceClass.fruit, kFruitGramsPerCup);
  }
  return null;
}
