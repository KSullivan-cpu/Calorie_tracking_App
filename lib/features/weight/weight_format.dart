/// Shared weight display helpers (Slice 4 FSD §3.2–§3.3). Weight is lbs,
/// always shown with one decimal ("198.0 lbs").
String fmtLbs(double v) => v.toStringAsFixed(1);

const _wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _mo = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
];

/// "Mon, Nov 23" — the reading's local date.
String fmtReadingDate(DateTime t) =>
    '${_wd[t.weekday - 1]}, ${_mo[t.month - 1]} ${t.day}';

bool isSameLocalDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;
