import 'package:calorie_tracking_app/data/enums.dart';

/// Addendum A1 — portion rescale math (pure, unit-tested).
///
/// A review card keeps a scaling *anchor*: the exact values it was filled with
/// and the quantity + unit they belong to. Every quantity or unit change
/// rescales from that anchor (never from the rounded text on screen), so
/// repeated edits don't drift and g <-> oz always converts.

const double kGramsPerOz = 28.349523125;

bool isWeightUnit(FoodUnit u) => u == FoodUnit.g || u == FoodUnit.oz;

double toGrams(double qty, FoodUnit unit) =>
    unit == FoodUnit.oz ? qty * kGramsPerOz : qty;

/// Factor that takes values anchored at ([anchorQty], [anchorUnit]) to
/// ([qty], [unit]).
///
/// - same unit -> qty ratio
/// - g <-> oz  -> gram ratio
/// - anything else (e.g. oz -> item, cups -> g) -> `null` = non-convertible;
///   the caller re-sizes from the match or flags "unit mismatch — adjust".
///
/// Both quantities must be > 0 (callers skip empty / zero input).
double? rescaleFactor({
  required double anchorQty,
  required FoodUnit anchorUnit,
  required double qty,
  required FoodUnit unit,
}) {
  assert(anchorQty > 0 && qty > 0);
  if (unit == anchorUnit) return qty / anchorQty;
  if (isWeightUnit(unit) && isWeightUnit(anchorUnit)) {
    return toGrams(qty, unit) / toGrams(anchorQty, anchorUnit);
  }
  return null;
}
