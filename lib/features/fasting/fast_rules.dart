/// Fast period time rules (Slice 4 FSD §3.2; Slice 5 FSD §3.6). Pure — no
/// database, so they unit-test directly; FastPeriodDao re-checks them inside
/// its transactions.
///
/// Slice 5 XR-2: the back-edit limit is the editable window (today + 6
/// previous days), replacing Slice 4's 48 h — for both quick-log picks and
/// edits.
library;

import '../editing/edit_window.dart';

/// Why a Start / End / resume was refused.
enum FastRuleError {
  /// Picked time is after now.
  future,

  /// Picked time is before the editable window start.
  tooFarBack,

  /// End is at or before the running fast's start.
  endNotAfterStart,

  /// Start while a fast is already running.
  alreadyRunning,

  /// End while no fast is running.
  notRunning,

  /// Resume target isn't the most recent ended fast (or a fast is running).
  cannotResume,

  /// Slice 5 edit: the new times overlap another fast.
  overlaps,

  /// Slice 5 IC-2: a start already before the window start can't move.
  startLocked,

  /// Slice 5 edit: a running fast has no end to edit (use End instead).
  endOnRunning,
}

class FastRuleException implements Exception {
  final FastRuleError error;
  const FastRuleException(this.error);
  @override
  String toString() => 'FastRuleException(${error.name})';
}

/// Shared window check for a picked Start or End time.
FastRuleError? checkPickedTime(DateTime t, DateTime now) {
  if (t.isAfter(now)) return FastRuleError.future;
  if (!inEditWindow(t, now)) return FastRuleError.tooFarBack;
  return null;
}

/// End time: inside the window AND strictly after the fast's start.
FastRuleError? checkEnd(DateTime end, DateTime start, DateTime now) =>
    checkPickedTime(end, now) ??
    (end.isAfter(start) ? null : FastRuleError.endNotAfterStart);

/// LG-3: a Start at or before the most recent fast's end overlaps it, so the
/// UI offers to resume that fast instead of creating a new one.
bool overlapsLast(DateTime start, DateTime? lastEnd) =>
    lastEnd != null && !start.isAfter(lastEnd);

/// Slice 5 §3.6: a fast is editable while running, or when its end is
/// inside the editable window.
bool fastEditable(DateTime? end, DateTime now) =>
    end == null || inEditWindow(end, now);

/// Slice 5 IC-2 start rule. [upper] = the fast's (new) end, or now if it is
/// running. An unchanged start always passes. A start already before the
/// window start is locked; otherwise the new start must be inside the window,
/// not in the future, and strictly before [upper].
FastRuleError? checkStartEdit(
  DateTime oldStart,
  DateTime newStart,
  DateTime upper,
  DateTime now,
) {
  if (newStart == oldStart) return null;
  if (oldStart.isBefore(editWindowStart(now))) return FastRuleError.startLocked;
  return checkPickedTime(newStart, now) ??
      (newStart.isBefore(upper) ? null : FastRuleError.endNotAfterStart);
}
