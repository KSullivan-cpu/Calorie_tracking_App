import 'package:drift/drift.dart';
import '../app_database.dart';
import '../columns.dart' show genUuidV7;
import '../enums.dart';
import '../sync/outbox.dart';
import '../tables.dart';
import '../../features/editing/edit_window.dart';
import 'entry_undo.dart';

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

/// Slice 5 CG-1: moving a reading onto a day that already has one is
/// blocked (one reading per day, W3).
class WeightDayTakenException implements Exception {
  const WeightDayTakenException();
  @override
  String toString() => 'WeightDayTakenException';
}

/// Weight entries (Slice 4 FSD §3.2, §5, §6.1). Weight is **lbs**.
/// One active reading per local day, enforced here (W3). Every write and its
/// outbox entry share ONE transaction (Slice 2 FSD §5.2 invariant).
@DriftAccessor(tables: [WeightEntries])
class WeightEntryDao extends DatabaseAccessor<AppDatabase>
    with _$WeightEntryDaoMixin {
  WeightEntryDao(super.db);

  static DateTime _dayStart(DateTime t) => DateTime(t.year, t.month, t.day);

  /// Quick-log Log: timestamp = now, or [at] (Slice 5 time option / Add to
  /// this day; inside the window, not future). If that day already has an
  /// active reading, update it in place (value + entry_timestamp, bump
  /// updated_at / version) — the Replace rule (G1, Slice 5 CG-1).
  /// Otherwise insert.
  Future<WeightLogResult> log(String userId, double lbs, {DateTime? at}) =>
      transaction(() async {
        if (at != null) {
          final err = checkNewTime(at, DateTime.now());
          if (err != null) throw EditWindowException(err);
        }
        final now = at ?? DateTime.now();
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

  /// Slice 5 weight edit (FSD §3.5): value and / or time. Window: the
  /// reading's current time must be inside it, and a new time inside it and
  /// not in the future (E8–E10). A new time on a different day that already
  /// has a reading is blocked (CG-1, W3). Returns the Undo snapshot.
  Future<EntryUndo<WeightEntry>> editEntry(
    String id, {
    double? lbs,
    DateTime? newTime,
  }) =>
      transaction(() async {
        final now = DateTime.now();
        final prior = await _liveRow(id);
        final err = checkEditable(prior.entryTimestamp, now) ??
            (newTime != null ? checkNewTime(newTime, now) : null);
        if (err != null) throw EditWindowException(err);
        if (newTime != null) {
          final dayStart = _dayStart(newTime);
          final other = await (select(weightEntries)
                ..where((w) =>
                    w.userId.equals(prior.userId) &
                    w.deletedAt.isNull() &
                    w.id.equals(id).not() &
                    w.entryTimestamp.isBiggerOrEqualValue(dayStart) &
                    w.entryTimestamp.isSmallerThanValue(
                        dayStart.add(const Duration(days: 1))))
                ..limit(1))
              .getSingleOrNull();
          if (other != null) throw const WeightDayTakenException();
        }
        await (update(weightEntries)..where((w) => w.id.equals(id))).write(
          WeightEntriesCompanion(
            weight: lbs != null ? Value(lbs) : const Value.absent(),
            entryTimestamp:
                newTime != null ? Value(newTime) : const Value.absent(),
            updatedAt: Value(now),
            version: Value(prior.version + 1),
          ),
        );
        await enqueue(
            attachedDatabase, 'weight_entries', id, SyncOperation.update);
        return EntryUndo('weight_entries', id, prior);
      });

  /// Slice 5 delete (FSD §3.7): soft delete + outbox, inside the window.
  Future<EntryUndo<WeightEntry>> softDelete(String id) =>
      transaction(() async {
        final now = DateTime.now();
        final prior = await _liveRow(id);
        final err = checkEditable(prior.entryTimestamp, now);
        if (err != null) throw EditWindowException(err);
        await (update(weightEntries)..where((w) => w.id.equals(id))).write(
          WeightEntriesCompanion(
            deletedAt: Value(now),
            updatedAt: Value(now),
            version: Value(prior.version + 1),
          ),
        );
        await enqueue(
            attachedDatabase, 'weight_entries', id, SyncOperation.update);
        return EntryUndo('weight_entries', id, prior);
      });

  /// Undo for [editEntry] / [softDelete] (shared pattern, entry_undo.dart).
  Future<void> restore(EntryUndo<WeightEntry> u) => restoreSnapshot(
        attachedDatabase,
        weightEntries,
        u,
        (p, version, now) =>
            p.copyWith(version: version, updatedAt: now).toCompanion(false),
      );

  Future<WeightEntry> _liveRow(String id) async {
    final row = await (select(weightEntries)
          ..where((w) => w.id.equals(id) & w.deletedAt.isNull()))
        .getSingleOrNull();
    if (row == null) throw StateError('weight entry $id not found or deleted');
    return row;
  }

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
