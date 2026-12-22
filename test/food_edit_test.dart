import 'package:calorie_tracking_app/data/app_database.dart';
import 'package:calorie_tracking_app/data/enums.dart';
import 'package:calorie_tracking_app/features/entry/food_edit.dart';
import 'package:flutter_test/flutter_test.dart';

final _at = DateTime(2026, 12, 21, 18, 5, 42);

final _entry = FoodEntry(
  id: 'e1',
  createdAt: _at,
  updatedAt: _at,
  userId: 'u1',
  version: 1,
  entryTimestamp: _at,
  quantity: 3,
  unit: FoodUnit.oz,
  calories: 140,
  proteinG: 26.3,
  carbsG: 0,
  fatsG: 3,
  fiberG: 0,
  addedSugarG: 0,
  fruitCups: 0,
  veggieCups: 1.25,
  name: 'chicken breast',
  mealType: MealType.dinner,
  isVerified: true,
);

bool _changed({
  String name = 'chicken breast',
  double quantity = 3,
  FoodUnit unit = FoodUnit.oz,
  MealType meal = MealType.dinner,
  DateTime? time,
  List<double>? values,
}) => foodEntryChanged(
  _entry,
  name: name,
  quantity: quantity,
  unit: unit,
  meal: meal,
  time: time ?? _at,
  values: values ?? entryValues(_entry),
);

void main() {
  test('exactText keeps every decimal', () {
    expect(exactText(140), '140');
    expect(exactText(1.25), '1.25');
    expect(exactText(0), '0');
  });

  test('prefilled text parses back to the saved values: unchanged', () {
    final back = [
      for (final v in entryValues(_entry)) double.parse(exactText(v)),
    ];
    expect(_changed(values: back), isFalse);
  });

  test('re-picking the same minute is not a change', () {
    expect(_changed(time: DateTime(2026, 12, 21, 18, 5)), isFalse);
    expect(_changed(time: DateTime(2026, 12, 21, 18, 6)), isTrue);
    expect(_changed(time: DateTime(2026, 12, 20, 18, 5)), isTrue);
  });

  test('each field counts as a change', () {
    expect(_changed(name: 'chicken thigh'), isTrue);
    expect(_changed(quantity: 4), isTrue);
    expect(_changed(unit: FoodUnit.g), isTrue);
    expect(_changed(meal: MealType.lunch), isTrue);
    final v = entryValues(_entry)..[7] = 1.3;
    expect(_changed(values: v), isTrue);
  });
}
