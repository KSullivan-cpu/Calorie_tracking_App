import 'package:flutter/material.dart';

import 'package:calorie_tracking_app/data/app_database.dart';
import 'package:calorie_tracking_app/data/enums.dart';
import 'package:calorie_tracking_app/data/lookup/food_match.dart';
import 'package:calorie_tracking_app/data/produce/produce_entry.dart';

/// Where a card's values came from (Slice 2 FSD §3.1). Entry-time display
/// only — never stored (Architecture §1 Decision 9).
enum ItemSource {
  saved('Saved'),
  frequent('Frequent'),
  fdc('FDC'),
  manual('Manual');

  final String label;
  const ItemSource(this.label);
}

/// Working state for one row in the review list (Decision 2): editable values +
/// the ranked candidate list + which one is selected. Owns its TextEditing
/// controllers; the screen disposes them when the row is removed.
class DraftItem {
  final nameCtl = TextEditingController();
  final qtyCtl = TextEditingController(text: '1');
  final calCtl = TextEditingController();
  final proteinCtl = TextEditingController();
  final carbsCtl = TextEditingController();
  final fatsCtl = TextEditingController();
  final fiberCtl = TextEditingController();
  final sugarCtl = TextEditingController();
  final fruitCtl = TextEditingController();
  final veggieCtl = TextEditingController();

  FoodUnit unit;
  List<FoodMatch> candidates;
  int selectedIndex; // -1 = none / manual
  String? status;
  double lastQty; // for proportional rescale on qty change
  final bool initiallyExpanded;

  // --- Slice 2 (Stage 4) ---
  ItemSource source = ItemSource.manual;

  /// False when the user typed no quantity (parser). Saved/cache matches then
  /// fill at the item's base portion.
  bool hasQty = true;

  /// Set when a Saved/Frequent match had a non-convertible unit (G4).
  bool unitMismatch = false;

  /// The cache row a Frequent card came from (bumped/updated at commit).
  LookupCacheEntry? cacheRow;

  /// User typed into a nutrient field after the fill (D5 promote prompt;
  /// in-place cache update on commit). Qty rescale is NOT an edit.
  bool valuesEdited = false;

  /// "Save to library" marked (FSD §3.1). Saves on commit, as logged, under
  /// [saveName]. [replaces] = the existing item the user agreed to replace
  /// (G5); it is soft-deleted at commit.
  bool saveToLibrary = false;
  String? saveName;
  SavedItem? replaces;

  // --- Slice 2 (Stage 5) ---

  /// The online lookup for this card couldn't reach FDC (A3; per item).
  /// Soft-commit is offered only on these cards (FSD §4).
  bool unreachable = false;

  /// "Log as unverified" switch (B hybrid). Defaults on for an unreachable
  /// card; typing a nutrient value turns it off (= manual entry). Commits as
  /// `is_verified=false` with zero values (Stage 5b).
  bool logUnverified = false;

  // --- Addendum A1: scaling anchor ---

  /// Exact (unrounded) values in [valueCtls] order, and the qty/unit they
  /// belong to. Every qty or unit change rescales from here, so edits don't
  /// drift and g <-> oz converts. Null = nothing to scale (blank / cleared).
  List<double?>? anchorValues;
  double anchorQty = 1;
  FoodUnit anchorUnit = FoodUnit.item;

  /// Bumped when the app resets [unit] itself (G4 revert), so the unit
  /// dropdown redraws even when the unit value ends up unchanged.
  int unitRev = 0;

  // --- Addendum A2 / A3.3 / A6: card flags ---

  /// A2: multi-word auto-pick whose name starts differently from what was
  /// typed (e.g. "chicken alfredo" -> "Fettuccine Alfredo with chicken").
  bool dishCheck = false;

  /// A3.3: FDC match doesn't report added sugar. Blocks commit until a value
  /// is typed or 0 is confirmed.
  bool sugarNotReported = false;

  /// A4: name contains a produce word but not as an exact / last-word match
  /// ("orange chicken"). Cups fill only after the user confirms.
  ProduceEntry? produceCandidate;
  bool produceConfirmed = false;

  /// A5.3: cups were estimated from the FDC category.
  bool cupsEstimated = false;

  /// Bumped to re-open the card (e.g. commit blocked on this card).
  int openRev = 0;
  bool forceOpen = false;

  /// A6: flags stack, one line each. Only "not reported" blocks commit.
  List<String> get flags => [
        if (unitMismatch) 'Unit mismatch — adjust',
        if (dishCheck) 'Dish — check match',
        if (needsProduceConfirm) 'Counts as fruit/veggie? — check',
        if (cupsEstimated && !logUnverified) 'Estimated cups — check',
        if (sugarNotReported) 'Added sugar not reported',
      ];

  bool get needsProduceConfirm =>
      produceCandidate != null && !produceConfirmed && !logUnverified;

  DraftItem({this.unit = FoodUnit.item, this.initiallyExpanded = true})
      : candidates = const [],
        selectedIndex = -1,
        lastQty = 1;

  List<TextEditingController> get valueCtls => [
        calCtl,
        proteinCtl,
        carbsCtl,
        fatsCtl,
        fiberCtl,
        sugarCtl,
        fruitCtl,
        veggieCtl,
      ];

  void dispose() {
    for (final c in [nameCtl, qtyCtl, ...valueCtls]) {
      c.dispose();
    }
  }
}
