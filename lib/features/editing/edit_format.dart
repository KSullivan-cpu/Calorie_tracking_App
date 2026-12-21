/// Slice 5 editing display text. Pure — unit-tested.
library;

import 'package:calorie_tracking_app/features/editing/edit_window.dart';
import 'package:calorie_tracking_app/features/stats/day_stats.dart';

const _wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// Inline / message text for a window refusal.
String editWindowErrorText(EditWindowError e) => switch (e) {
  EditWindowError.future => 'That time is in the future',
  EditWindowError.outsideWindow => 'Pick a time within the last 7 days',
};

/// The window's days, newest first: today + the 6 previous days.
List<DateTime> windowDays(DateTime now) => [
  for (var i = 0; i < kEditWindowDays; i++) addDays(dayOf(now), -i),
];

/// Day chip label: "Today", "Yesterday", then "Fri 12/18".
String dayChipLabel(DateTime day, DateTime now) {
  final today = dayOf(now);
  if (day == today) return 'Today';
  if (day == addDays(today, -1)) return 'Yesterday';
  return '${_wd[day.weekday - 1]} ${day.month}/${day.day}';
}
