/// Slice 5 editable window (FSD §5). Pure — no database, so the rules
/// unit-test directly; the DAOs re-check them inside their transactions
/// with a fresh `DateTime.now()`, which also covers ageing out mid-edit (E9).
///
/// Window = today + the 6 previous calendar days, local midnight boundaries,
/// on `entry_timestamp`. The review-and-confirm exception (MARD §3.1) is the
/// existing `FoodEntryDao.verify()` path, which does not call these checks.
library;

/// Number of calendar days in the editable window (today included).
const kEditWindowDays = 7;

/// Why an add / edit / delete was refused by the window rules.
enum EditWindowError {
  /// The entry (or its current time) is before the window start.
  outsideWindow,

  /// A picked time is after now.
  future,
}

class EditWindowException implements Exception {
  final EditWindowError error;
  const EditWindowException(this.error);
  @override
  String toString() => 'EditWindowException(${error.name})';
}

/// Local midnight at the start of the window. Built from calendar fields
/// rather than subtracting a Duration, so a DST change inside the week
/// can't shift the boundary by an hour.
DateTime editWindowStart(DateTime now) =>
    DateTime(now.year, now.month, now.day - (kEditWindowDays - 1));

/// True when [t] is at or after the window start. (Future is not checked
/// here — use [checkNewTime] for picked times.)
bool inEditWindow(DateTime t, DateTime now) =>
    !t.isBefore(editWindowStart(now));

/// Edit or delete of an existing entry: its current timestamp must be inside
/// the window.
EditWindowError? checkEditable(DateTime entryTs, DateTime now) =>
    inEditWindow(entryTs, now) ? null : EditWindowError.outsideWindow;

/// A newly picked time (moving an entry, or Add to this day): not in the
/// future and inside the window.
EditWindowError? checkNewTime(DateTime t, DateTime now) {
  if (t.isAfter(now)) return EditWindowError.future;
  return inEditWindow(t, now) ? null : EditWindowError.outsideWindow;
}
