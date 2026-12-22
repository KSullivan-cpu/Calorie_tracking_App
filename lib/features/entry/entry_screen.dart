import 'package:flutter/material.dart';
import 'package:drift/drift.dart' show Value;

import 'package:calorie_tracking_app/core/bootstrap.dart';
import 'package:calorie_tracking_app/data/app_database.dart';
import 'package:calorie_tracking_app/data/daos/lookup_cache_dao.dart'
    show PortionValues;
import 'package:calorie_tracking_app/data/enums.dart';
import 'package:calorie_tracking_app/data/lookup/fdc_provider.dart';
import 'package:calorie_tracking_app/data/lookup/fdc_ranking.dart'
    show headNounMatch, isMultiWord;
import 'package:calorie_tracking_app/data/lookup/lookup_provider.dart';
import 'package:calorie_tracking_app/data/lookup/portion_scaler.dart'
    show resolveGramsFromMatch;
import 'package:calorie_tracking_app/data/produce/produce_entry.dart'
    show ProduceClass;
import 'package:calorie_tracking_app/data/sync/drain.dart' show Drain;
import 'package:calorie_tracking_app/features/dashboard/day_totals.dart';
import 'package:calorie_tracking_app/features/dashboard/metric_bar.dart';
import 'package:calorie_tracking_app/features/dashboard/unverified_note.dart';
import 'package:calorie_tracking_app/features/editing/edit_format.dart';
import 'package:calorie_tracking_app/features/editing/edit_window.dart';
import 'package:calorie_tracking_app/features/editing/entry_time_dialog.dart';
import 'package:calorie_tracking_app/features/entry/draft_item.dart';
import 'package:calorie_tracking_app/features/entry/food_edit.dart';
import 'package:calorie_tracking_app/features/entry/impact_line.dart';
import 'package:calorie_tracking_app/features/entry/item_resolver.dart';
import 'package:calorie_tracking_app/features/entry/meal_time.dart';
import 'package:calorie_tracking_app/features/entry/parser.dart';
import 'package:calorie_tracking_app/features/entry/rescale.dart';
import 'package:calorie_tracking_app/features/fasting/fast_format.dart'
    show fmtDayClock;
import 'package:calorie_tracking_app/features/library/frequent_items_screen.dart';
import 'package:calorie_tracking_app/features/library/save_to_library.dart';
import 'package:calorie_tracking_app/features/library/saved_items_list.dart';
import 'package:calorie_tracking_app/features/stats/day_stats.dart' show dayOf;

/// Stage 2d entry: comma batch -> editable review list, with a persistent
/// impact panel + commit pinned at the bottom. The panel shows the *projected*
/// day total (committed today + in-progress items), live, build-up vs stay-under
/// (Decision 6); commit writes one Food entry per card, shared meal-type + ts.
///
/// Slice 5 (§3.2–§3.3): [day] pre-sets a past day (History "Add to this
/// day"); a time option (default now, or the current clock time on [day])
/// stamps the batch, re-sets the default meal by clock band, and switches
/// the impact panel to that day's totals.
///
/// Addendum C: while the keyboard is open the panel collapses to one line and
/// Commit all hides (C1); the input area folds to one line after Parse or on
/// tapping into a card (C2); Parse adds cards, never replaces them.
///
/// Edit mode (Slice 5 §3.4, Addendum C C4): with [entry] set, the screen holds
/// that one saved entry's card. Meal and time stay editable; the text box,
/// Parse and library picks are hidden; Save changes updates the row in place
/// and pops a [FoodEditResult] for the caller's Undo.
class EntryScreen extends StatefulWidget {
  final String userId;

  /// Local-midnight day to log for; null = today.
  final DateTime? day;

  /// The committed entry being edited; null = logging new food.
  final FoodEntry? entry;
  const EntryScreen({super.key, required this.userId, this.day, this.entry})
    : assert(day == null || entry == null);

  @override
  State<EntryScreen> createState() => _EntryScreenState();
}

class _EntryScreenState extends State<EntryScreen> with WidgetsBindingObserver {
  final LookupProvider _provider = FdcProvider();

  final _input = TextEditingController();
  final _inputFocus = FocusNode();

  /// C2: false = folded to one line. Only applies while cards exist.
  bool _inputOpen = true;
  bool get _inputFolded => _items.isNotEmpty && !_inputOpen;

  /// C1: on-screen keyboard showing.
  bool _keyboardOpen = false;
  final List<DraftItem> _items = [];
  late MealType _mealType = defaultMealType(_at);
  bool _parsing = false;
  bool _saving = false;

  late final DateTime _today;
  late Stream<List<FoodEntry>> _committedStream;
  late DateTime _streamDay;
  late final Stream<PerUserTarget?> _targetsStream;

  /// Slice 5 time option: null = default ([_defaultTime]).
  DateTime? _time;

  bool get _editing => widget.entry != null;

  /// The edited entry's saved time.
  DateTime get _savedTime => widget.entry!.entryTimestamp.toLocal();

  bool get _isPastDay => widget.day != null && widget.day != _today;

  /// IC-3: now for today; the current clock time on a pre-set past day.
  /// Editing: the entry's saved time.
  DateTime _defaultTime() {
    if (_editing) return _savedTime;
    final n = DateTime.now();
    final d = widget.day;
    if (d == null || !_isPastDayFor(d)) return n;
    return DateTime(d.year, d.month, d.day, n.hour, n.minute);
  }

  bool _isPastDayFor(DateTime d) {
    final n = DateTime.now();
    return d != DateTime(n.year, n.month, n.day);
  }

  DateTime get _at => _time ?? _defaultTime();
  DateTime get _atDay => DateTime(_at.year, _at.month, _at.day);

  void _watchDay(DateTime day) {
    _streamDay = day;
    _committedStream = db.foodEntryDao.watchEntriesForDay(widget.userId, day);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final n = DateTime.now();
    _today = DateTime(n.year, n.month, n.day);
    _watchDay(_atDay);
    _targetsStream = db.perUserTargetsDao.watchTargets(widget.userId);
    if (_editing) _loadEntry(widget.entry!);
  }

  /// Edit mode: the saved entry as an open card, at full precision and
  /// anchored so a quantity or unit change rescales from the saved portion.
  /// An unverified entry's zeros are "not filled in yet", so they stay blank.
  void _loadEntry(FoodEntry e) {
    _mealType = e.mealType;
    final d = DraftItem(unit: e.unit);
    d.nameCtl.text = e.name;
    d.qtyCtl.text = exactText(e.quantity);
    d.lastQty = e.quantity;
    // The saved values are the user's: without a re-search, a unit that can't
    // convert reverts to the saved portion instead of being re-sized.
    d.valuesEdited = true;
    if (e.isVerified) {
      final values = entryValues(e);
      for (var i = 0; i < values.length; i++) {
        d.valueCtls[i].text = exactText(values[i]);
      }
      _anchor(d, exact: values);
    }
    _items.add(d);
  }

  /// Slice 5 §3.3: pick the batch time. Re-sets the default meal by clock
  /// band (user can still override) and switches the panel's day.
  Future<void> _pickTime() async {
    final t = await pickEntryTime(
      context,
      title: 'Eaten at',
      confirmLabel: 'OK',
      initial: _at,
      validate: (t, now) {
        final e = checkNewTime(t, now);
        return e == null ? null : editWindowErrorText(e);
      },
    );
    if (t == null || !mounted) return;
    setState(() {
      _time = t;
      // CG-4: an edit keeps the saved meal unless the user changes it.
      if (!_editing) _mealType = defaultMealType(t);
      if (_atDay != _streamDay) _watchDay(_atDay);
    });
  }

  /// C1: rebuild only when the keyboard opens or closes, not on every frame
  /// of its animation. Read from the view because the Scaffold removes the
  /// inset from its body's MediaQuery.
  @override
  void didChangeMetrics() {
    if (!mounted) return;
    final open = View.of(context).viewInsets.bottom > 0;
    if (open != _keyboardOpen) setState(() => _keyboardOpen = open);
  }

  /// C2: tapping the folded line. Focus moves to the text box, so a later tap
  /// into any card field registers as a change and folds again.
  void _openInput() {
    setState(() => _inputOpen = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _inputFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _inputFocus.dispose();
    _input.dispose();
    for (final it in _items) {
      it.dispose();
    }
    super.dispose();
  }

  double _d(TextEditingController c) => double.tryParse(c.text.trim()) ?? 0;

  String _fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  DayTotals _draftTotals() {
    var cal = 0.0,
        pro = 0.0,
        carb = 0.0,
        fat = 0.0,
        fib = 0.0,
        sug = 0.0,
        fr = 0.0,
        vg = 0.0;
    for (final i in _items) {
      if (i.logUnverified) continue; // counts as zero (FSD §3.7)
      cal += _d(i.calCtl);
      pro += _d(i.proteinCtl);
      carb += _d(i.carbsCtl);
      fat += _d(i.fatsCtl);
      fib += _d(i.fiberCtl);
      sug += _d(i.sugarCtl);
      fr += _d(i.fruitCtl);
      vg += _d(i.veggieCtl);
    }
    return DayTotals(
      calories: cal,
      proteinG: pro,
      carbsG: carb,
      fatsG: fat,
      fiberG: fib,
      addedSugarG: sug,
      fruitCups: fr,
      veggieCups: vg,
    );
  }

  void _applyFill(DraftItem item, ItemFill fill) {
    final m = fill.macros;
    if (m != null) {
      item.calCtl.text = _fmt(m.calories);
      item.proteinCtl.text = _fmt(m.proteinG);
      item.carbsCtl.text = _fmt(m.carbsG);
      item.fatsCtl.text = _fmt(m.fatsG);
      item.fiberCtl.text = _fmt(m.fiberG);
      item.sugarCtl.text = _fmt(m.addedSugarG);
    }
    // A4/A5: cups follow the fill exactly (a new match can drop an estimate).
    item.fruitCtl.text = fill.fruitCups != null ? _fmt(fill.fruitCups!) : '';
    item.veggieCtl.text = fill.veggieCups != null ? _fmt(fill.veggieCups!) : '';
    item.cupsEstimated = fill.cupsEstimated;
    item.status = fill.status;
    _anchor(
      item,
      exact: [
        m?.calories,
        m?.proteinG,
        m?.carbsG,
        m?.fatsG,
        m?.fiberG,
        m?.addedSugarG,
        fill.fruitCups,
        fill.veggieCups,
      ],
    );
  }

  // --- Addendum A2 / A3.3: match flags --------------------------------------

  /// Call after any fill. [autoPick] = the app chose the match (parse / 🔍);
  /// a user change-match clears the dish flag. "Not reported" blanks the
  /// added-sugar field and keeps it blank through rescales.
  void _setMatchFlags(DraftItem item, {bool? autoPick}) {
    final idx = item.selectedIndex;
    final m = (idx >= 0 && idx < item.candidates.length)
        ? item.candidates[idx]
        : null;
    final name = item.nameCtl.text.trim();
    if (autoPick != null) {
      item.dishCheck =
          autoPick &&
          m != null &&
          isMultiWord(name) &&
          !headNounMatch(m.description, name);
    }
    item.sugarNotReported =
        m != null &&
        item.source == ItemSource.fdc &&
        !item.logUnverified &&
        !m.reportsAddedSugar;
    if (item.sugarNotReported) {
      item.sugarCtl.clear();
      final a = item.anchorValues;
      if (a != null) a[5] = null; // index 5 = added sugar (valueCtls order)
    }
  }

  /// A4: "counts as fruit/veggie? — check" confirmed -> fill cups from the
  /// card's grams (FDC match, else the produce reference). Other values are
  /// left as they are.
  void _confirmProduce(DraftItem item) {
    final pe = item.produceCandidate;
    if (pe == null) return;
    final qty = double.tryParse(item.qtyCtl.text.trim()) ?? 1;
    final idx = item.selectedIndex;
    final m = (idx >= 0 && idx < item.candidates.length)
        ? item.candidates[idx]
        : null;
    final grams =
        (m != null ? resolveGramsFromMatch(m, qty, item.unit) : null) ??
        produce.resolve(pe, qty, item.unit).grams;
    if (grams == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Set a cup or weight amount to count it')),
      );
      return;
    }
    setState(() {
      item.produceConfirmed = true;
      final ctl = pe.cls == ProduceClass.fruit ? item.fruitCtl : item.veggieCtl;
      ctl.text = _fmt(grams / pe.gramsPerCup);
      _reanchorAfterEdit(item, item.valueCtls.indexOf(ctl));
    });
  }

  void _confirmZeroSugar(DraftItem item) => setState(() {
    item.sugarCtl.text = '0';
    item.sugarNotReported = false;
    final a = item.anchorValues;
    if (a != null) a[5] = 0;
  });

  // --- Addendum A1: anchor-based rescale ---------------------------------

  static const _mismatchNote = 'Unit mismatch — adjust';

  /// Record the card's scaling anchor at its current qty/unit: exact values
  /// where known (unrounded fill), else the field's current text.
  void _anchor(DraftItem item, {List<double?>? exact}) {
    final ctls = item.valueCtls;
    item.anchorValues = [
      for (var i = 0; i < ctls.length; i++)
        (exact != null ? exact[i] : null) ??
            double.tryParse(ctls[i].text.trim()),
    ];
    item.anchorQty = double.tryParse(item.qtyCtl.text.trim()) ?? 1;
    item.anchorUnit = item.unit;
  }

  /// A typed nutrient value joins the anchor at the card's current qty/unit;
  /// the other fields keep their exact scaled values.
  void _reanchorAfterEdit(DraftItem item, int edited) {
    final qty = double.tryParse(item.qtyCtl.text.trim());
    final a = item.anchorValues;
    final f = (a == null || qty == null || qty <= 0)
        ? null
        : rescaleFactor(
            anchorQty: item.anchorQty,
            anchorUnit: item.anchorUnit,
            qty: qty,
            unit: item.unit,
          );
    final ctls = item.valueCtls;
    item.anchorValues = [
      for (var i = 0; i < ctls.length; i++)
        (i != edited && a != null && f != null && a[i] != null)
            ? a[i]! * f
            : double.tryParse(ctls[i].text.trim()),
    ];
    if (qty != null && qty > 0) item.anchorQty = qty;
    item.anchorUnit = item.unit;
  }

  void _writeScaled(DraftItem item, double f) {
    final a = item.anchorValues;
    if (a == null) return;
    final ctls = item.valueCtls;
    for (var i = 0; i < ctls.length; i++) {
      final v = a[i];
      if (v != null) ctls[i].text = _fmt(v * f);
    }
  }

  /// Back to the anchor portion + "unit mismatch — adjust" (G4).
  void _revertToAnchor(DraftItem item) {
    item.unit = item.anchorUnit;
    item.unitRev++; // force the dropdown to redraw with the reverted unit
    item.qtyCtl.text = _fmt(item.anchorQty);
    item.lastQty = item.anchorQty;
    _writeScaled(item, 1);
    item.unitMismatch = true; // A6: shown as a flag line, not in the status
  }

  /// Always strip the note — a successful rescale means the card is sized.
  void _clearMismatch(DraftItem item) {
    item.unitMismatch = false;
    item.status = item.status
        ?.replaceAll(' · $_mismatchNote', '')
        .replaceAll(_mismatchNote, '');
  }

  /// Any qty or unit change rescales the card from its anchor. Same unit or
  /// g <-> oz scales exactly. A non-convertible unit change re-sizes an
  /// FDC/produce card from its match; a Saved/Frequent or user-edited card
  /// (or a failed re-size) reverts to the anchor portion with the G4 flag.
  void _rescale(DraftItem item) {
    final qty = double.tryParse(item.qtyCtl.text.trim());
    if (qty == null || qty <= 0) {
      setState(() {});
      return;
    }
    item.lastQty = qty;
    if (item.anchorValues == null) {
      setState(() {});
      return;
    }
    final f = rescaleFactor(
      anchorQty: item.anchorQty,
      anchorUnit: item.anchorUnit,
      qty: qty,
      unit: item.unit,
    );
    if (f != null) {
      setState(() {
        _writeScaled(item, f);
        _clearMismatch(item);
      });
      return;
    }
    // Bridge through the match's weight (grams per item / cup), so typed
    // values convert too — e.g. 3 oz -> 1 item = 182 g / 85 g.
    final bridge = _gramsBridge(item, qty);
    if (bridge != null) {
      setState(() {
        _writeScaled(item, bridge);
        _clearMismatch(item);
      });
      return;
    }
    final name = item.nameCtl.text.trim();
    // A card with a chosen FDC match re-sizes even if the first fill couldn't
    // size it (e.g. "1 item" of a packaged food -> switch to oz).
    final hasMatch =
        item.selectedIndex >= 0 && item.selectedIndex < item.candidates.length;
    final fromMatch =
        item.source == ItemSource.fdc ||
        hasMatch ||
        (item.source == ItemSource.manual && produce.match(name) != null);
    if (!item.valuesEdited && fromMatch) {
      setState(() {});
      _resize(item, qty);
    } else {
      setState(() => _revertToAnchor(item));
    }
  }

  /// Grams ratio anchor -> (qty, unit) via the produce reference (any card,
  /// incl. Saved/Frequent — produce is the sizing authority) or the card's
  /// FDC match (same precedence as [fillFor]). Null when neither can size
  /// both sides (Saved/Frequent non-produce cards carry no match).
  double? _gramsBridge(DraftItem item, double qty) {
    final pe = produce.match(item.nameCtl.text.trim());
    final idx = item.selectedIndex;
    final m = (idx >= 0 && idx < item.candidates.length)
        ? item.candidates[idx]
        : null;
    double? grams(double q, FoodUnit u) {
      if (pe != null) return produce.resolve(pe, q, u).grams;
      if (m != null) return resolveGramsFromMatch(m, q, u);
      return null;
    }

    final from = grams(item.anchorQty, item.anchorUnit);
    final to = grams(qty, item.unit);
    if (from == null || to == null || from <= 0) return null;
    return to / from;
  }

  /// Re-run portion sizing from the card's match at the new qty/unit.
  Future<void> _resize(DraftItem item, double qty) async {
    final unit = item.unit;
    final idx = item.selectedIndex;
    final match = (idx >= 0 && idx < item.candidates.length)
        ? item.candidates[idx]
        : null;
    final fill = await fillForWithMeasures(
      provider: _provider,
      produceRef: produce,
      produceEntry: produce.match(item.nameCtl.text.trim()),
      produceCandidate: item.produceCandidate,
      produceConfirmed: item.produceConfirmed,
      match: match,
      qty: qty,
      unit: unit,
    );
    if (!mounted) return;
    // The user changed qty/unit again while this ran — that call wins.
    if (item.unit != unit || double.tryParse(item.qtyCtl.text.trim()) != qty) {
      return;
    }
    setState(() {
      if (fill.macros != null ||
          fill.fruitCups != null ||
          fill.veggieCups != null) {
        _applyFill(item, fill);
        if (fill.macros != null) item.source = ItemSource.fdc;
        _setMatchFlags(item);
        _clearMismatch(item);
      } else {
        _revertToAnchor(item);
      }
    });
  }

  // --- Slice 2 Stage 4: saved -> cache -> FDC -> manual (FSD §4) ---------

  /// Copy + scale a stored portion (saved item or cache row) onto [item]:
  /// total ÷ base qty × parsed qty (Architecture §1 Decision 8). No qty typed
  /// -> base portion. g<->oz converts; other unit differences fill at base
  /// with a "unit mismatch — adjust" flag (G4).
  void _fillFromStored(
    DraftItem item, {
    required double baseQty,
    required FoodUnit baseUnit,
    required PortionValues v,
    required ItemSource source,
  }) {
    final parsedQty = double.tryParse(item.qtyCtl.text.trim()) ?? 1;
    double factor = 1;
    item.unitMismatch = false;
    if (!item.hasQty || baseQty <= 0) {
      item.unit = baseUnit;
      item.qtyCtl.text = _fmt(baseQty);
    } else if (item.unit == baseUnit) {
      factor = parsedQty / baseQty;
    } else if (isWeightUnit(item.unit) && isWeightUnit(baseUnit)) {
      factor = toGrams(parsedQty, item.unit) / toGrams(baseQty, baseUnit);
    } else {
      item.unit = baseUnit;
      item.qtyCtl.text = _fmt(baseQty);
      item.unitMismatch = true;
    }
    final vals = [
      v.calories,
      v.proteinG,
      v.carbsG,
      v.fatsG,
      v.fiberG,
      v.addedSugarG,
      v.fruitCups,
      v.veggieCups,
    ];
    final ctls = item.valueCtls;
    for (var i = 0; i < ctls.length; i++) {
      ctls[i].text = _fmt(vals[i] * factor);
    }
    _anchor(item, exact: [for (final x in vals) x * factor]);
    item.lastQty = double.tryParse(item.qtyCtl.text.trim()) ?? 1;
    item.source = source;
    item.candidates = const [];
    item.selectedIndex = -1;
    item.valuesEdited = false;
    item.dishCheck = false;
    item.sugarNotReported = false;
    // Stored cups are the user's (saved) or a prior commit (cache): no A4/A5
    // flags.
    item.produceCandidate = null;
    item.produceConfirmed = false;
    item.cupsEstimated = false;
    item.status = source == ItemSource.frequent
        ? 'Matched from frequent items — tap to check'
        : 'From your library';
  }

  PortionValues _valuesOf(DraftItem i) => PortionValues(
    calories: _d(i.calCtl),
    proteinG: _d(i.proteinCtl),
    carbsG: _d(i.carbsCtl),
    fatsG: _d(i.fatsCtl),
    fiberG: _d(i.fiberCtl),
    addedSugarG: _d(i.sugarCtl),
    fruitCups: _d(i.fruitCtl),
    veggieCups: _d(i.veggieCtl),
  );

  /// Local tiers (saved, then cache). True if one resolved the item.
  Future<bool> _resolveLocal(DraftItem item, String name) async {
    final saved = await db.savedItemDao.findByName(widget.userId, name);
    if (saved != null) {
      item.cacheRow = null;
      _fillFromStored(
        item,
        baseQty: saved.quantity,
        baseUnit: saved.unit,
        v: PortionValues(
          calories: saved.calories,
          proteinG: saved.proteinG,
          carbsG: saved.carbsG,
          fatsG: saved.fatsG,
          fiberG: saved.fiberG,
          addedSugarG: saved.addedSugarG,
          fruitCups: saved.fruitCups,
          veggieCups: saved.veggieCups,
        ),
        source: ItemSource.saved,
      );
      return true;
    }
    final cached = await db.lookupCacheDao.findByName(widget.userId, name);
    if (cached != null) {
      item.cacheRow = cached;
      _fillFromStored(
        item,
        baseQty: cached.quantity,
        baseUnit: cached.unit,
        v: PortionValues(
          calories: cached.calories,
          proteinG: cached.proteinG,
          carbsG: cached.carbsG,
          fatsG: cached.fatsG,
          fiberG: cached.fiberG,
          addedSugarG: cached.addedSugarG,
          fruitCups: cached.fruitCups,
          veggieCups: cached.veggieCups,
        ),
        source: ItemSource.frequent,
      );
      return true;
    }
    return false;
  }

  // --- Stage 4d: Save to library (FSD §3.1, G5) -----------------------------

  /// Name dialog → duplicate check → "Replace?". Marks the card; nothing is
  /// written until commit. "No" on Replace returns to the name field.
  Future<void> _markSave(DraftItem item) async {
    final t = await chooseSaveTarget(
      context,
      userId: widget.userId,
      initialName: item.saveName ?? item.nameCtl.text.trim(),
      hint: 'Saves on commit with this card\'s quantity and values.',
    );
    if (t == null || !mounted) return;
    setState(() {
      item.saveToLibrary = true;
      item.saveName = t.name;
      item.replaces = t.replaces;
    });
  }

  void _unmarkSave(DraftItem item) => setState(() {
    item.saveToLibrary = false;
    item.saveName = null;
    item.replaces = null;
  });

  /// Parse-time resolve runs the full tier order. A user-initiated 🔍 re-search
  /// ([preserveOnFailure]) goes straight to FDC — it's an explicit "look this
  /// up online", e.g. to replace a Frequent match (FSD §4 "row exists").
  Future<void> _resolve(
    DraftItem item, {
    bool preserveOnFailure = false,
  }) async {
    final name = item.nameCtl.text.trim();
    if (name.isEmpty) return;
    if (!preserveOnFailure && await _resolveLocal(item, name)) {
      if (mounted) setState(() {});
      return;
    }
    final qty = double.tryParse(item.qtyCtl.text.trim()) ?? 1;
    final produceEntry = produce.match(name);
    // A4: contains-only produce word -> confirm before cups count.
    final produceCandidate = produce.matchCandidate(name);
    // A3: device offline -> skip FDC entirely (instant); online but every
    // attempt threw -> also unreachable. Judged per item.
    final outcome = await Drain.isOnline()
        ? await lookupCandidates(_provider, name)
        : const LookupOutcome.unreachable();
    final candidates = outcome.matches;
    // A user-initiated re-search (🔍) that finds nothing must not clobber a good
    // fill: keep candidates, selection, field values, and status as they were.
    if (candidates.isEmpty && preserveOnFailure) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              outcome.unreachable
                  ? 'FDC unavailable — kept previous values'
                  : 'No results — kept previous match',
            ),
          ),
        );
      }
      return;
    }
    item.candidates = candidates;
    item.selectedIndex = candidates.isNotEmpty ? 0 : -1;
    item.produceCandidate = produceCandidate;
    item.produceConfirmed = false;
    final match = candidates.isNotEmpty ? candidates.first : null;
    final fill = await fillForWithMeasures(
      provider: _provider,
      produceRef: produce,
      produceEntry: produceEntry,
      produceCandidate: produceCandidate,
      match: match,
      qty: qty,
      unit: item.unit,
    );
    item.lastQty = qty;
    _applyFill(item, fill);
    item.source = fill.macros != null ? ItemSource.fdc : ItemSource.manual;
    item.cacheRow = null;
    item.unitMismatch = false;
    item.valuesEdited = false;
    // Stage 5a: unreachable cards default to "Log as unverified" (B hybrid).
    item.unreachable = outcome.unreachable;
    item.logUnverified = outcome.unreachable;
    _setMatchFlags(item, autoPick: true); // A2 dish flag + A3.3
    if (outcome.unreachable) {
      debugPrint('Lookup "$name": FDC unreachable -> unverified default');
      item.status = 'FDC unavailable';
      _clearValues(item); // unverified = zero; typing a value -> manual
    }
    if (mounted) setState(() {});
  }

  Future<void> _parse() async {
    final parsed = parseEntry(_input.text);
    if (parsed.isEmpty) return;

    final items = parsed.map((p) {
      final d = DraftItem(unit: p.unit, initiallyExpanded: false);
      d.nameCtl.text = p.name;
      d.qtyCtl.text = _fmt(p.qty);
      d.lastQty = p.qty;
      d.hasQty = p.hasQty;
      d.status = 'Resolving…';
      return d;
    }).toList();

    // Close the keyboard so the full impact panel shows with the new cards.
    FocusScope.of(context).unfocus();
    setState(() {
      _items.addAll(items); // Addendum C: adds, never replaces
      _parsing = true;
      _inputOpen = false;
      _input.clear();
    });

    for (final item in items) {
      if (!mounted) return;
      if (!_items.contains(item)) continue; // removed while waiting
      await _resolve(item); // sequential -> avoids FDC throttling
    }
    if (mounted) setState(() => _parsing = false);
  }

  Future<void> _changeMatch(DraftItem item, int index) async {
    if (index < 0 || index >= item.candidates.length) return;
    item.selectedIndex = index;
    final qty = double.tryParse(item.qtyCtl.text.trim()) ?? 1;
    final produceEntry = produce.match(item.nameCtl.text.trim());
    final fill = await fillForWithMeasures(
      provider: _provider,
      produceRef: produce,
      produceEntry: produceEntry,
      produceCandidate: item.produceCandidate,
      produceConfirmed: item.produceConfirmed,
      match: item.candidates[index],
      qty: qty,
      unit: item.unit,
    );
    if (!mounted) return;
    setState(() {
      _applyFill(item, fill);
      item.source = fill.macros != null ? ItemSource.fdc : ItemSource.manual;
      item.valuesEdited = false;
      _setMatchFlags(item, autoPick: false); // user's pick: no dish flag
    });
  }

  void _clearValues(DraftItem item) {
    for (final c in item.valueCtls) {
      c.clear();
    }
    item.anchorValues = null; // A1: nothing to scale until values are typed
  }

  /// B hybrid: the switch on an unreachable card. On -> values cleared (counts
  /// as zero) and any library save un-marked (nothing to save). Off -> manual.
  void _setUnverified(DraftItem item, bool on) => setState(() {
    item.logUnverified = on;
    if (on) {
      _clearValues(item);
      item.saveToLibrary = false;
      item.saveName = null;
      item.replaces = null;
    }
  });

  void _addItem() => setState(() => _items.add(DraftItem()));

  /// 4e pick mode: a picked saved item lands as a normal card at its base
  /// portion (FSD §3.1) — fully adjustable, part of Commit-all. Picking the
  /// same item twice adds two cards.
  void _addSaved(SavedItem s) {
    final d = DraftItem(unit: s.unit, initiallyExpanded: false);
    d.nameCtl.text = s.name;
    d.hasQty = false; // -> base portion
    _fillFromStored(
      d,
      baseQty: s.quantity,
      baseUnit: s.unit,
      v: PortionValues(
        calories: s.calories,
        proteinG: s.proteinG,
        carbsG: s.carbsG,
        fatsG: s.fatsG,
        fiberG: s.fiberG,
        addedSugarG: s.addedSugarG,
        fruitCups: s.fruitCups,
        veggieCups: s.veggieCups,
      ),
      source: ItemSource.saved,
    );
    setState(() => _items.add(d));
  }

  Future<void> _pickFromLibrary() => SavedItemsList.showPickSheet(
    context,
    userId: widget.userId,
    onPick: _addSaved,
  );

  void _removeItem(DraftItem item) {
    setState(() {
      _items.remove(item);
      if (_items.isEmpty) _inputOpen = true; // C2: no cards -> full input
    });
    item.dispose();
  }

  Future<void> _commitAll() async {
    final valid = _items
        .where((i) => i.nameCtl.text.trim().isNotEmpty)
        .toList();
    if (valid.isEmpty) return;

    // Shared across the batch: the picked time, the pre-set day's default,
    // or now (Slice 5 §3.3).
    final ts = _time ?? (_isPastDay ? _defaultTime() : DateTime.now());
    // Soft-commit (FSD §4): unverified cards write is_verified=false with all
    // values zero; they enter the Needs-attention queue at commit (G1a).
    double valOrZero(DraftItem i, TextEditingController c) =>
        i.logUnverified ? 0 : _d(c);
    if (_blockedByMissingSugar(valid)) return;
    final companions = valid
        .map(
          (i) => FoodEntriesCompanion.insert(
            userId: widget.userId,
            name: i.nameCtl.text.trim(),
            mealType: _mealType,
            quantity: double.tryParse(i.qtyCtl.text.trim()) ?? 1,
            unit: i.unit,
            entryTimestamp: ts,
            calories: Value(valOrZero(i, i.calCtl)),
            proteinG: Value(valOrZero(i, i.proteinCtl)),
            carbsG: Value(valOrZero(i, i.carbsCtl)),
            fatsG: Value(valOrZero(i, i.fatsCtl)),
            fiberG: Value(valOrZero(i, i.fiberCtl)),
            addedSugarG: Value(valOrZero(i, i.sugarCtl)),
            fruitCups: Value(valOrZero(i, i.fruitCtl)),
            veggieCups: Value(valOrZero(i, i.veggieCtl)),
            isVerified: Value(!i.logUnverified),
          ),
        )
        .toList();
    final nUnverified = valid.where((i) => i.logUnverified).length;
    for (final i in valid) {
      debugPrint(
        'Commit item "${i.nameCtl.text.trim()}": '
        'source=${i.source.name} unreachable=${i.unreachable} '
        'logUnverified=${i.logUnverified}',
      );
    }
    debugPrint('Commit: ${valid.length} item(s), $nUnverified soft-committed');

    setState(() => _saving = true);
    // One transaction: entries (+ outbox) and cache writes (FSD §4 "On
    // commit"; Stage 4 D4). Counts bump only here, never at lookup.
    try {
      await db.transaction(() async {
        await db.foodEntryDao.insertEntries(companions);
        for (final i in valid) {
          if (i.logUnverified) continue; // never cached or saved (G6)
          await _recordSideEffects(i);
        }
      });
    } on EditWindowException catch (e) {
      // Screen left open past the window edge (Slice 5 E9): nothing written.
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(editWindowErrorText(e.error))));
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  /// A3.3: added sugar "not reported" on any card stops the save; opens those
  /// cards and says so.
  bool _blockedByMissingSugar(List<DraftItem> valid) {
    final missing = valid
        .where((i) => i.sugarNotReported && !i.logUnverified)
        .toList();
    if (missing.isEmpty) return false;
    setState(() {
      for (final i in missing) {
        i.forceOpen = true;
        i.openRev++;
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Added sugar not reported on ${missing.length} '
          'item${missing.length == 1 ? '' : 's'} — enter a value or '
          'confirm 0',
        ),
      ),
    );
    return true;
  }

  /// Cache and library writes that go with a saved card (FSD §4 "On commit").
  /// On an edit the source is only FDC after a re-search or change-match, so
  /// a plain edit leaves Frequent items alone (C4). Call in the transaction.
  Future<void> _recordSideEffects(DraftItem i) async {
    final name = i.nameCtl.text.trim();
    final qty = double.tryParse(i.qtyCtl.text.trim()) ?? 1;
    switch (i.source) {
      case ItemSource.fdc:
        final m =
            (i.selectedIndex >= 0 && i.selectedIndex < i.candidates.length)
            ? i.candidates[i.selectedIndex]
            : null;
        await db.lookupCacheDao.recordFdcCommit(
          userId: widget.userId,
          name: name,
          quantity: qty,
          unit: i.unit,
          values: _valuesOf(i),
          sourceRef: m?.sourceId == null ? null : 'fdc:${m!.sourceId}',
        );
      case ItemSource.frequent:
        if (i.cacheRow != null) {
          await db.lookupCacheDao.recordFrequentUse(
            i.cacheRow!,
            quantity: qty,
            unit: i.unit,
            editedValues: i.valuesEdited ? _valuesOf(i) : null,
          );
        }
      case ItemSource.saved:
      case ItemSource.manual:
        break; // not cached (G6)
    }

    // Save to library (FSD §3.1): as logged; Replace = soft-delete the
    // existing item + insert (G5). Re-checked here so a same-name save
    // earlier in this batch is replaced too. Each write enqueued.
    if (i.saveToLibrary) {
      final saveName = (i.saveName ?? name).trim();
      final existing = await db.savedItemDao.findByName(
        widget.userId,
        saveName,
      );
      if (existing != null) await db.savedItemDao.softDelete(existing);
      final v = _valuesOf(i);
      await db.savedItemDao.insertItem(
        SavedItemsCompanion.insert(
          userId: widget.userId,
          name: saveName,
          quantity: qty,
          unit: i.unit,
          calories: Value(v.calories),
          proteinG: Value(v.proteinG),
          carbsG: Value(v.carbsG),
          fatsG: Value(v.fatsG),
          fiberG: Value(v.fiberG),
          addedSugarG: Value(v.addedSugarG),
          fruitCups: Value(v.fruitCups),
          veggieCups: Value(v.veggieCups),
        ),
      );
    }
  }

  // --- Slice 5 Stage 4: edit mode ------------------------------------------

  List<double> _valuesList(DraftItem i) => i.valueCtls.map(_d).toList();

  /// Save changes: on once something differs. An unverified entry can always
  /// be saved, because saving verifies it (CG-2).
  bool get _canSaveEdit {
    final i = _items.single;
    final name = i.nameCtl.text.trim();
    final qty = double.tryParse(i.qtyCtl.text.trim());
    if (_saving || name.isEmpty || qty == null || qty <= 0) return false;
    final e = widget.entry!;
    return !e.isVerified ||
        i.saveToLibrary ||
        i.sugarNotReported ||
        foodEntryChanged(
          e,
          name: name,
          quantity: qty,
          unit: i.unit,
          meal: _mealType,
          time: _at,
          values: _valuesList(i),
        );
  }

  Future<void> _saveEdit() async {
    final e = widget.entry!;
    final i = _items.single;
    if (_blockedByMissingSugar([i])) return;
    final v = _valuesList(i);
    // Same check as the Needs-attention review (G8).
    if (!e.isVerified && v.every((x) => x == 0)) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('No nutrition values'),
          content: const Text(
            'This item has no nutrition values. Saving records it as zero.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    final name = i.nameCtl.text.trim();
    final moved = !sameMinute(_at, _savedTime);
    await _finishEdit(
      () => db.transaction(() async {
        final undo = await db.foodEntryDao.editEntry(
          e.id,
          FoodEntriesCompanion(
            name: Value(name),
            mealType: Value(_mealType),
            quantity: Value(double.parse(i.qtyCtl.text.trim())),
            unit: Value(i.unit),
            entryTimestamp: moved ? Value(_at) : const Value.absent(),
            calories: Value(v[0]),
            proteinG: Value(v[1]),
            carbsG: Value(v[2]),
            fatsG: Value(v[3]),
            fiberG: Value(v[4]),
            addedSugarG: Value(v[5]),
            fruitCups: Value(v[6]),
            veggieCups: Value(v[7]),
          ),
        );
        await _recordSideEffects(i);
        return FoodEditResult(undo, name: name);
      }),
    );
  }

  Future<void> _deleteEntry() => _finishEdit(() async {
    final e = widget.entry!;
    final undo = await db.foodEntryDao.softDelete(e.id);
    return FoodEditResult(undo, name: e.name, deleted: true);
  });

  /// Runs a save or delete, then closes with its result. A window refusal
  /// (E9: aged out while open) writes nothing and stays on the screen.
  Future<void> _finishEdit(Future<FoodEditResult> Function() action) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final result = await action();
      if (mounted) Navigator.of(context).pop(result);
    } on EditWindowException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            checkEditable(_savedTime, DateTime.now()) != null
                ? 'That entry is older than 7 days and can no longer be changed'
                : editWindowErrorText(e.error),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _editing
              ? 'Edit food'
              : _isPastDay
              ? 'Log food · ${dayChipLabel(widget.day!, DateTime.now())}'
              : 'Log food',
        ),
        actions: _editing
            ? null
            : [
                IconButton(
                  tooltip: 'Saved items',
                  icon: const Icon(Icons.menu_book_outlined),
                  onPressed: _pickFromLibrary,
                ),
                IconButton(
                  tooltip: 'Frequent items',
                  icon: const Icon(Icons.history),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          FrequentItemsScreen(userId: widget.userId),
                    ),
                  ),
                ),
              ],
      ),
      body: Column(
        children: [
          if (_editing)
            _editHeader()
          else if (_inputFolded)
            _foldedInput()
          else
            _inputArea(),
          const Divider(height: 1),
          Expanded(
            // C2: tapping into a card field folds the input area.
            child: Focus(
              canRequestFocus: false,
              skipTraversal: true,
              onFocusChange: (focused) {
                if (focused && _inputOpen && _items.isNotEmpty) {
                  setState(() => _inputOpen = false);
                }
              },
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                children: [
                  ..._items.map(_itemCard),
                  if (!_editing) ...[
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: _addItem,
                      icon: const Icon(Icons.add),
                      label: const Text('Add item'),
                    ),
                  ],
                ],
              ),
            ),
          ),
          _impactPanel(),
          // C1: only offered with the full panel showing.
          // Keep Commit clear of the Android nav bar (edge-to-edge).
          if (!_keyboardOpen)
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: SizedBox(
                  width: double.infinity,
                  child: _editing
                      ? FilledButton(
                          onPressed: _canSaveEdit ? _saveEdit : null,
                          child: Text(_saving ? 'Saving…' : 'Save changes'),
                        )
                      : FilledButton(
                          onPressed: (_saving || _items.isEmpty)
                              ? null
                              : _commitAll,
                          child: Text(_saving ? 'Committing…' : 'Commit all'),
                        ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// The current time choice, as shown on the time option and folded line.
  String get _timeLabel =>
      _time == null && !_isPastDay && !_editing ? 'Now' : fmtDayClock(_at);

  /// C2: one tap target; meal and time are changed in the opened area.
  Widget _foldedInput() => InkWell(
    onTap: _openInput,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          const Icon(Icons.add, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Add more items · ${mealTypeLabel(_mealType)} · $_timeLabel',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    ),
  );

  Widget _mealField() => DropdownButtonFormField<MealType>(
    initialValue: _mealType,
    decoration: const InputDecoration(
      labelText: 'Meal',
      border: OutlineInputBorder(),
      isDense: true,
    ),
    items: MealType.values
        .map((m) => DropdownMenuItem(value: m, child: Text(mealTypeLabel(m))))
        .toList(),
    onChanged: (m) => setState(() => _mealType = m ?? _mealType),
  );

  /// Slice 5 §3.3 time option.
  Widget _timeButton() => TextButton.icon(
    style: TextButton.styleFrom(padding: EdgeInsets.zero),
    onPressed: _pickTime,
    icon: const Icon(Icons.schedule, size: 18),
    label: Text(_timeLabel),
  );

  /// Edit mode: only meal and time apply to the one entry (C4).
  Widget _editHeader() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
    child: Row(
      children: [
        Expanded(child: _mealField()),
        const SizedBox(width: 12),
        _timeButton(),
      ],
    ),
  );

  Widget _inputArea() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        children: [
          TextField(
            controller: _input,
            focusNode: _inputFocus,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(
              labelText: 'Items (comma-separated)',
              hintText: 'e.g. 2 eggs, 1 banana, 100g chicken breast',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: _mealField()),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _parsing ? null : _parse,
                icon: _parsing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.playlist_add),
                label: const Text('Parse'),
              ),
            ],
          ),
          // Slice 5 §3.3 time option.
          Align(alignment: Alignment.centerLeft, child: _timeButton()),
        ],
      ),
    );
  }

  Widget _impactPanel() {
    return StreamBuilder<PerUserTarget?>(
      stream: _targetsStream,
      builder: (context, tSnap) {
        final targets = tSnap.data;
        return StreamBuilder<List<FoodEntry>>(
          stream: _committedStream,
          builder: (context, cSnap) {
            final committed = cSnap.data ?? const <FoodEntry>[];
            final drafts = _draftTotals();
            final before = sumEntries(committed);
            // Edit mode: the card stands in for the saved row, so take that
            // row out of the day first (no-op when moved to another day).
            final others = _editing
                ? committed.where((e) => e.id != widget.entry!.id).toList()
                : committed;
            final projected = addDayTotals(sumEntries(others), drafts);
            final rows = buildMetricRowsFromTotals(projected, targets);
            // C5: same targets, so the same metrics in the same order.
            final rowsBefore = buildMetricRowsFromTotals(before, targets);
            if (_keyboardOpen) {
              return _collapsedImpact(
                buildImpactLine(
                  changeKcal: projected.calories - before.calories,
                  projected: projected,
                  rows: rows,
                  dayLabel: _atDay == _today
                      ? null
                      : dayChipLabel(_atDay, DateTime.now()),
                ),
              );
            }
            final nUnverified =
                others.where((e) => !e.isVerified).length +
                _items.where((i) => i.logUnverified).length;
            return Container(
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                border: Border(
                  top: BorderSide(color: Theme.of(context).dividerColor),
                ),
              ),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _atDay == _today
                        ? 'Projected today'
                        : 'Projected ${dayChipLabel(_atDay, DateTime.now())}',
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                  if (_editing && _atDay != dayOf(_savedTime))
                    Text(
                      'Moving from ${dayChipLabel(dayOf(_savedTime), DateTime.now())}'
                      ' to ${dayChipLabel(_atDay, DateTime.now())}',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.tertiary,
                      ),
                    ),
                  if (nUnverified > 0) UnverifiedNote(count: nUnverified),
                  const SizedBox(height: 4),
                  if (rows.isEmpty)
                    Text(
                      'No tracked metrics',
                      style: Theme.of(context).textTheme.bodySmall,
                    )
                  else
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 184),
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          for (var i = 0; i < rows.length; i++)
                            MetricBar(rows[i], before: rowsBefore[i].consumed),
                        ],
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  /// C1: one line above the keyboard. The flag wraps to a second line when it
  /// doesn't fit; nothing is cut off (LG-3).
  Widget _collapsedImpact(ImpactLine line) {
    final theme = Theme.of(context);
    final error = TextStyle(color: theme.colorScheme.error);
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(top: BorderSide(color: theme.dividerColor)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Wrap(
        children: [
          Text.rich(
            TextSpan(
              children: [
                TextSpan(text: line.lead),
                TextSpan(
                  text: line.calories,
                  style: line.caloriesOver ? error : null,
                ),
                if (line.protein != null) TextSpan(text: ' · ${line.protein}'),
              ],
            ),
            style: theme.textTheme.bodySmall,
          ),
          if (line.flag != null)
            Text(
              ' · ${line.flag}',
              style: theme.textTheme.bodySmall?.merge(error),
            ),
        ],
      ),
    );
  }

  Widget _itemCard(DraftItem item) {
    final kcal = item.calCtl.text.trim();
    final name = item.nameCtl.text.trim();
    final summary = [
      if (_editing && item.candidates.isEmpty)
        'Logged'
      else if (item.status != 'Resolving…')
        item.source.label,
      '${item.qtyCtl.text.trim()} ${item.unit.name}',
      if (item.logUnverified)
        'Unverified — not counted'
      else if (kcal.isNotEmpty && kcal != '0')
        '$kcal kcal',
      if (item.saveToLibrary) '→ library',
      if (item.status != null) item.status!,
    ].join('  ·  ');

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ExpansionTile(
        key: ValueKey('${identityHashCode(item)}-${item.openRev}'),
        initiallyExpanded: item.initiallyExpanded || item.forceOpen,
        tilePadding: const EdgeInsets.symmetric(horizontal: 12),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        title: Text(
          name.isEmpty ? '(unnamed)' : name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              summary,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            // A6: flags stack, one line each
            for (final f in item.flags)
              Text(
                '⚠ $f',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
          ],
        ),
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: item.nameCtl,
                  decoration: const InputDecoration(
                    labelText: 'Name',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              IconButton(
                tooltip: 'Look up',
                icon: const Icon(Icons.search),
                onPressed: () => _resolve(item, preserveOnFailure: true),
              ),
              IconButton(
                tooltip: _editing ? 'Delete' : 'Remove',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => _editing ? _deleteEntry() : _removeItem(item),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              SizedBox(
                width: 80,
                child: TextField(
                  controller: item.qtyCtl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Qty',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  // A1: rescale live from the anchor (not only on Done)
                  onChanged: (_) => _rescale(item),
                  onSubmitted: (_) => _rescale(item),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButtonFormField<FoodUnit>(
                  // keyed on unit so a saved/cache fill that changes the unit
                  // (no-qty base portion, G4 mismatch) re-renders the field
                  key: ValueKey(
                    '${identityHashCode(item)}-${item.unit.name}-${item.unitRev}',
                  ),
                  initialValue: item.unit,
                  decoration: const InputDecoration(
                    labelText: 'Unit',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: FoodUnit.values
                      .map(
                        (u) => DropdownMenuItem(value: u, child: Text(u.name)),
                      )
                      .toList(),
                  onChanged: (u) {
                    if (u == null || u == item.unit) return;
                    item.unit = u;
                    _rescale(item); // A1: unit change rescales too
                  },
                ),
              ),
            ],
          ),
          if (item.candidates.length > 1) ...[
            const SizedBox(height: 8),
            DropdownButton<int>(
              isExpanded: true,
              itemHeight: null, // let long match names wrap to 2 lines
              value: item.selectedIndex >= 0 ? item.selectedIndex : null,
              hint: const Text('Change match'),
              items: [
                for (var i = 0; i < item.candidates.length; i++)
                  DropdownMenuItem(
                    value: i,
                    child: Text(
                      '${item.candidates[i].description}  ·  '
                      '${item.candidates[i].caloriesPer100g.round()} kcal/100g'
                      // A3.2 badge: this match reports added sugar
                      '${item.candidates[i].reportsAddedSugar ? '  ·  added sugar ✓' : ''}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (i) => i == null ? null : _changeMatch(item, i),
            ),
          ],
          const SizedBox(height: 8),
          _pair(
            item,
            item.calCtl,
            'Calories',
            'kcal',
            item.proteinCtl,
            'Protein',
            'g',
          ),
          _pair(item, item.carbsCtl, 'Carbs', 'g', item.fatsCtl, 'Fats', 'g'),
          _pair(
            item,
            item.fiberCtl,
            'Fiber',
            'g',
            item.sugarCtl,
            'Added sugar',
            'g',
          ),
          if (item.sugarNotReported)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => _confirmZeroSugar(item),
                child: const Text('Added sugar not reported — Confirm 0'),
              ),
            ),
          _pair(
            item,
            item.fruitCtl,
            'Fruit',
            'cups',
            item.veggieCtl,
            'Veggies',
            'cups',
          ),
          // A4: contains-only produce word — cups count only once confirmed.
          if (item.needsProduceConfirm)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => _confirmProduce(item),
                child: Text(
                  'Count as '
                  '${item.produceCandidate!.cls == ProduceClass.fruit ? 'fruit' : 'veggie'}'
                  ' (${item.produceCandidate!.name})',
                ),
              ),
            ),
          // D5: an edited Frequent card offers one-tap promotion (never auto).
          if (item.source == ItemSource.frequent &&
              item.valuesEdited &&
              !item.saveToLibrary)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => _markSave(item),
                icon: const Icon(Icons.bookmark_add_outlined),
                label: const Text('Save to library?'),
              ),
            ),
          // B hybrid: soft-commit choice, only on unreachable cards (FSD §4).
          if (item.unreachable)
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text('Log as unverified'),
              subtitle: Text(
                item.logUnverified
                    ? 'Counted as zero until you review it in Needs attention'
                    : 'Logging the values you entered',
              ),
              value: item.logUnverified,
              onChanged: (on) => _setUnverified(item, on),
            ),
          if (!item.logUnverified)
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('Save to library'),
              subtitle: item.saveToLibrary
                  ? Text(
                      'as "${item.saveName}"'
                      '${item.replaces != null ? ' · replaces existing' : ''}',
                    )
                  : null,
              value: item.saveToLibrary,
              onChanged: (v) => v == true ? _markSave(item) : _unmarkSave(item),
            ),
        ],
      ),
    );
  }

  Widget _pair(
    DraftItem item,
    TextEditingController a,
    String aLabel,
    String aUnit,
    TextEditingController b,
    String bLabel,
    String bUnit,
  ) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(child: _num(item, a, aLabel, aUnit)),
        const SizedBox(width: 8),
        Expanded(child: _num(item, b, bLabel, bUnit)),
      ],
    ),
  );

  Widget _num(
    DraftItem item,
    TextEditingController c,
    String label,
    String unit,
  ) => TextField(
    controller: c,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    decoration: InputDecoration(
      labelText: label,
      suffixText: unit,
      hintText: (c == item.sugarCtl && item.sugarNotReported)
          ? 'not reported'
          : null,
      border: const OutlineInputBorder(),
      isDense: true,
    ),
    onChanged: (t) => setState(() {
      item.valuesEdited = true;
      _reanchorAfterEdit(item, item.valueCtls.indexOf(c)); // A1
      // A3.3: typing an added-sugar value clears "not reported".
      if (c == item.sugarCtl && t.trim().isNotEmpty) {
        item.sugarNotReported = false;
      }
      // A4/A5: a typed cup value is the user's call — clears the checks.
      if ((c == item.fruitCtl || c == item.veggieCtl) && t.trim().isNotEmpty) {
        item.produceConfirmed = true;
        item.cupsEstimated = false;
      }
      // B hybrid: typing a value = manual entry -> switch off.
      if (item.logUnverified && t.trim().isNotEmpty) {
        item.logUnverified = false;
      }
    }),
  );
}

// "Save to library" name dialog moved to library/save_to_library.dart (4f).
