import 'package:flutter/material.dart';

import 'package:calorie_tracking_app/features/editing/entry_time_dialog.dart';
import 'package:calorie_tracking_app/features/fasting/fast_format.dart';
import 'package:calorie_tracking_app/features/fasting/fast_rules.dart';

/// Start / End time picker (Slice 4 FSD §3.2). Since Slice 5 (XR-2, decided
/// 2026-12-21) this is the shared [pickEntryTime] with fast rule messages:
/// day chips cover the editable window instead of 48 h.
Future<DateTime?> pickFastTime(
  BuildContext context, {
  required String title,
  required String confirmLabel,
  required FastRuleError? Function(DateTime t, DateTime now) validate,
  DateTime? initial,
}) => pickEntryTime(
  context,
  title: title,
  confirmLabel: confirmLabel,
  initial: initial,
  validate: (t, now) {
    final e = validate(t, now);
    return e == null ? null : fastErrorText(e);
  },
);
