/// Slice 5 food edit (FSD §3.4, Addendum C C4). Pure helpers — unit-tested.
library;

import 'package:calorie_tracking_app/data/app_database.dart';
import 'package:calorie_tracking_app/data/daos/entry_undo.dart';
import 'package:calorie_tracking_app/data/enums.dart';

/// What the edit screen hands back to History, which shows the confirmation
/// with Undo. Null from the screen = Back, nothing changed.
class FoodEditResult {
  final EntryUndo<FoodEntry> undo;
  final String name;
  final bool deleted;
  const FoodEditResult(this.undo, {required this.name, this.deleted = false});
}

/// Saved value as field text at full precision, so opening and saving an
/// entry never rounds a value the user didn't touch (1.25 stays 1.25).
String exactText(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

/// The time picker works in whole minutes; saved times carry seconds.
bool sameMinute(DateTime a, DateTime b) =>
    a.year == b.year &&
    a.month == b.month &&
    a.day == b.day &&
    a.hour == b.hour &&
    a.minute == b.minute;

/// The entry's 8 values in card order (`DraftItem.valueCtls`).
List<double> entryValues(FoodEntry e) => [
  e.calories,
  e.proteinG,
  e.carbsG,
  e.fatsG,
  e.fiberG,
  e.addedSugarG,
  e.fruitCups,
  e.veggieCups,
];

/// Whether the card differs from the saved entry (turns on Save changes).
bool foodEntryChanged(
  FoodEntry e, {
  required String name,
  required double quantity,
  required FoodUnit unit,
  required MealType meal,
  required DateTime time,
  required List<double> values,
}) {
  final saved = entryValues(e);
  return name != e.name ||
      quantity != e.quantity ||
      unit != e.unit ||
      meal != e.mealType ||
      !sameMinute(time, e.entryTimestamp.toLocal()) ||
      [
        for (var i = 0; i < saved.length; i++) values[i] != saved[i],
      ].contains(true);
}
