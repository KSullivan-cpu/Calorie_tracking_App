import 'package:drift/drift.dart';
import '../app_database.dart';
import '../columns.dart' show genUuidV7;
import '../enums.dart';
import '../sync/outbox.dart';
import '../tables.dart';

part 'weight_entry_dao.g.dart';

/// What a Log did, so its Undo can reverse exactly that (Slice 4 FSD §3.2 G1).
class WeightLogResult {
  final String id;

  /// true = today's existing reading was updated in place (Replace).
  final bool replaced;

  /// The replaced reading's previous value + time (Replace only).
  final double? previousWeight;
  final DateTime? previousTimestamp;

  const WeightLogResult({
    required this.id,
    required this.replaced,
    this.previousWeight,
    this.previousTimestamp,
  });
}

/// Weight entries (Slice 4 FSD §3.2, §5, §6.1). Weight is **lbs**.
/// One active reading per local day, enforced here (W3). Every write and its
/// outbox entry share ONE transaction (Slice 2 FSD §5.2 invariant).
@DriftAccessor(tables: [WeightEntries])
class WeightEntryDao extends DatabaseAccessor<AppDatabase>
    with _$WeightEntryDaoMixin {
  WeightEntryDao(super.db);

  static DateTime _dayStart(DateTime t) => DateTime(t.year, t.month, t.day);

  /// Quick-log Log: today only, timestamp = now. If today already has an
  /// active reading, update it in place (value + entry_timestamp, bump
  /// updated_at / version) — the Replace rule (G1). Otherwise insert.
  Future<WeightLogResult> log(String userId, double lbs) =>
      transaction(() async {
        final now = DateTime.now();
        final dayStart = _dayStart(now);
        final dayEnd = dayStart.add(const Duration(days: 1));
        final today = await (select(weightEntries)
              ..where((w) =>
                  w.userId.equals(userId) &
                  w.deletedAt.isNull() &
                  w.entryTimestamp.isBiggerOrEqualValue(dayStart) &
                  w.entryTimestamp.isSmallerThanValue(dayEnd))
              ..orderBy([(w) => OrderingTerm.desc(w.entryTimestamp)])
              ..limit(1))
            .getSingleOrNull();

        if (today != null) {
          await (update(weightEntries)..where((w) => w.id.equals(today.id)))
              .write(WeightEntriesCompanion(
            weight: Value(lbs),
            entryTimestamp: Value(now),
            updatedAt: Value(now),
            version: Value(today.version + 1),
          ));
          await enqueue(attachedDatabase, 'weight_entries', today.id,
              SyncOperation.update);
          return WeightLogResult(
            id: today.id,
            replaced: true,
            previousWeight: today.weight,
            previousTimestamp: today.entryTimestamp,
          );
        }

        final id = genUuidV7();
        await into(weightEntries).insert(WeightEntriesCompanion.insert(
          id: Value(id),
          userId: userId,
          entryTimestamp: now,
          weight: lbs,
        ));
        await enqueue(
            attachedDatabase, 'weight_entries', id, SyncOperation.insert);
        return WeightLogResult(id: id, replaced: false);
      });

  /// Undo (G1, Slice 3 D4 pattern) — narrow, not a general edit path.
  /// New reading → soft-delete. Replace → restore the previous value AND its
  /// entry_timestamp. Bumps updated_at / version and enqueues, one transaction.
  Future<void> undo(WeightLogResult r) => transaction(() async {
        final row = await (select(weightEntries)
              ..where((w) => w.id.equals(r.id)))
            .getSingleOrNull();
        if (row == null || row.deletedAt != null) return;
        final now = DateTime.now();
        final companion = r.replaced
            ? WeightEntriesCompanion(
                weight: Value(r.previousWeight!),
                entryTimestamp: Value(r.previousTimestamp!),
                updatedAt: Value(now),
                version: Value(row.version + 1),
              )
            : WeightEntriesCompanion(
                deletedAt: Value(now),
                updatedAt: Value(now),
                version: Value(row.version + 1),
              );
        await (update(weightEntries)..where((w) => w.id.equals(r.id)))
            .write(companion);
        await enqueue(
            attachedDatabase, 'weight_entries', r.id, SyncOperation.update);
      });

  /// All active readings, oldest first. Volume stays small (a few a week),
  /// so the tile, chart and quick-log header all derive from this one list.
  Stream<List<WeightEntry>> watchAll(String userId) => (select(weightEntries)
        ..where((w) => w.userId.equals(userId) & w.deletedAt.isNull())
        ..orderBy([(w) => OrderingTerm.asc(w.entryTimestamp)]))
      .watch();

  /// Latest active reading before [dayStart] — the G6 jump check compares
  /// against this (a same-day Replace isn't compared with itself).
  Future<WeightEntry?> latestBefore(String userId, DateTime dayStart) =>
      (select(weightEntries)
            ..where((w) =>
                w.userId.equals(userId) &
                w.deletedAt.isNull() &
                w.entryTimestamp.isSmallerThanValue(dayStart))
            ..orderBy([(w) => OrderingTerm.desc(w.entryTimestamp)])
            ..limit(1))
          .getSingleOrNull();

  /// Live active readings with entry_timestamp in [from, to), oldest first
  /// (Slice 4: History). At most one per local day (W3).
  Stream<List<WeightEntry>> watchEntriesInRange(
          String userId, DateTime from, DateTime to) =>
      (select(weightEntries)
            ..where((w) =>
                w.userId.equals(userId) &
                w.deletedAt.isNull() &
                w.entryTimestamp.isBiggerOrEqualValue(from) &
                w.entryTimestamp.isSmallerThanValue(to))
            ..orderBy([(w) => OrderingTerm.asc(w.entryTimestamp)]))
          .watch();
}
