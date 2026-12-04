import 'package:flutter/material.dart';

import 'package:calorie_tracking_app/core/bootstrap.dart';
import 'package:calorie_tracking_app/data/app_database.dart';
import 'package:calorie_tracking_app/data/daos/supplement_entry_dao.dart';
import 'package:calorie_tracking_app/features/dashboard/backup_nudge.dart';
import 'package:calorie_tracking_app/features/dashboard/day_totals.dart';
import 'package:calorie_tracking_app/features/dashboard/metric_bar.dart';
import 'package:calorie_tracking_app/features/dashboard/supplement_tile.dart';
import 'package:calorie_tracking_app/features/dashboard/unverified_note.dart';
import 'package:calorie_tracking_app/features/fasting/fast_days.dart';
import 'package:calorie_tracking_app/features/fasting/fasting_chip.dart';
import 'package:calorie_tracking_app/features/stats/day_stats.dart';
import 'package:calorie_tracking_app/features/weight/weight_tile.dart';
import 'package:calorie_tracking_app/features/weight/weight_chart_screen.dart';

/// Stage 2d dashboard = the "today" view (MARD §1.4). Committed 8-metric totals
/// vs targets, rendered with the shared dual-semantic bars, grouped build-up vs
/// stay-under. Live via watchEntriesForDay.
class DashboardScreen extends StatelessWidget {
  final String userId;
  const DashboardScreen({super.key, required this.userId});

  DateTime get _todayStart {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day); // local midnight (MARD §1.8)
  }

  @override
  Widget build(BuildContext context) {
    // Slice 4 Stage 1: the app bar + log buttons moved to HomeShell; this
    // widget is now the Today tab body only.
    // Slice 4 Stage 3c (R4): the 7 days before today feed the calorie /
    // water "7-day avg" lines. Stage 6e: full fasting days leave the
    // calorie average (§4.5 LG-1); a running fast shows the chip (F4).
    final today = _todayStart;
    final weekAgo = addDays(today, -kAvgWindowDays);
    return StreamBuilder<List<FastPeriod>>(
      stream: db.fastPeriodDao
          .watchOverlapping(userId, weekAgo, addDays(today, 1)),
      builder: (context, fastSnap) {
      final fasts = fastSnap.data ?? const <FastPeriod>[];
      final fullFast = fullFastDays(spansOf(fasts), DateTime.now());
      final running = fasts.where((f) => f.endTimestamp == null).firstOrNull;
    return StreamBuilder<List<FoodEntry>>(
      stream: db.foodEntryDao.watchEntriesInRange(userId, weekAgo, today),
      builder: (context, pastFoodSnap) =>
    StreamBuilder<List<WaterEntry>>(
      stream: db.waterEntryDao.watchEntriesInRange(userId, weekAgo, today),
      builder: (context, pastWaterSnap) {
      final past = groupByDay(pastFoodSnap.data ?? const [],
          pastWaterSnap.data ?? const []);
      final yesterday = addDays(today, -1);
      String avgCaption(double? v, String unit) =>
          '7-day avg ${v == null ? '—' : '${v.round()} $unit'}';
      final calAvg = avgCaption(
          rollingAvg(
              calorieAvgValues(past, today, fullFastDays: fullFast),
              yesterday),
          'kcal');
      final waterAvg =
          avgCaption(rollingAvg(waterAvgValues(past, today), yesterday), 'oz');
    // Slice 4 Stage 2e: weight readings for the Weight tile (FSD §3.3).
    return StreamBuilder<List<WeightEntry>>(
      stream: db.weightEntryDao.watchAll(userId),
      builder: (context, weightSnap) {
      final weights = weightSnap.data ?? const <WeightEntry>[];
    return StreamBuilder<PerUserTarget?>(
        stream: db.perUserTargetsDao.watchTargets(userId),
        builder: (context, targetSnap) {
          final targets = targetSnap.data;
          return StreamBuilder<double>(
            stream: db.waterEntryDao.watchDayTotal(userId, _todayStart),
            builder: (context, waterSnap) {
          // Slice 3 FSD §3.4: one tile per active supplement, A–Z (D8).
          return StreamBuilder<List<SupplementCount>>(
            stream: db.supplementEntryDao.watchDayCounts(userId, _todayStart),
            builder: (context, suppSnap) {
          final supps = suppSnap.data ?? const <SupplementCount>[];
          return StreamBuilder<List<FoodEntry>>(
            stream: db.foodEntryDao.watchEntriesForDay(userId, _todayStart),
            builder: (context, entrySnap) {
              if (!entrySnap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final rows = buildMetricRows(entrySnap.data!, targets);
              // Slice 3 FSD §3.4: water tile only when a target is set (D8).
              final waterTarget = targets?.waterTarget;
              final waterRow = waterTarget == null
                  ? null
                  : MetricRow(
                      label: 'Water',
                      consumed: waterSnap.data ?? 0,
                      target: waterTarget,
                      unit: 'oz',
                      kind: MetricKind.buildUp,
                    );
              // G3: Weight tile when a target is set OR any reading exists.
              final weightTarget = targets?.weightTarget;
              final showWeight = weightTarget != null || weights.isNotEmpty;
              if (rows.isEmpty &&
                  waterRow == null &&
                  supps.isEmpty &&
                  !showWeight) {
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Text(
                      'No metrics tracked yet. Set targets in onboarding to see '
                      'your daily totals here.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                );
              }
              final nUnverified =
                  entrySnap.data!.where((e) => !e.isVerified).length;
              final buildUp =
                  rows.where((r) => r.kind == MetricKind.buildUp).toList();
              final stayUnder =
                  rows.where((r) => r.kind == MetricKind.stayUnder).toList();
              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 168),
                children: [
                  // FSD §3.7 one-time backup nudge (Stage 6c).
                  const BackupNudge(),
                  if (running != null) ...[
                    FastingChip(start: running.entryTimestamp),
                    const SizedBox(height: 8),
                  ],
                  if (nUnverified > 0) ...[
                    UnverifiedNote(count: nUnverified),
                    const SizedBox(height: 12),
                  ],
                  if (showWeight)
                    WeightTile(
                      readings: weights,
                      target: weightTarget,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => WeightChartScreen(userId: userId),
                        ),
                      ),
                    ),
                  if (buildUp.isNotEmpty) ...[
                    _header('Build up to'),
                    ...buildUp.map(MetricBar.new),
                  ],
                  if (stayUnder.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    _header('Stay under'),
                    ...stayUnder.map((r) => MetricBar(r,
                        caption: r.label == 'Calories' ? calAvg : null)),
                  ],
                  if (waterRow != null) ...[
                    const SizedBox(height: 16),
                    _header('Hydration'),
                    MetricBar(waterRow, caption: waterAvg),
                  ],
                  if (supps.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    _header('Supplements'),
                    ...supps.map(SupplementTile.new),
                  ],
                ],
              );
            },
          );
            },
          );
            },
          );
        },
      );
      },
    );
      },
    ),
    );
      },
    );
  }

  Widget _header(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(t,
            style:
                const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
      );
}
