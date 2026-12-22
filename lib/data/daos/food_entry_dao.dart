import 'package:drift/drift.dart';
import '../app_database.dart';
import '../columns.dart' show genUuidV7;
import '../enums.dart';
import '../sync/outbox.dart';
import '../tables.dart';
import '../../features/editing/edit_window.dart';
import 'entry_undo.dart';

part 'food_entry_dao.g.dart';

@DriftAccessor(tables: [FoodEntries])
class FoodEntryDao extends DatabaseAccessor<AppDatabase> with _$FoodEntryDaoMixin {
  FoodEntryDao(super.db);

  /// Commit. One row per item; caller shares meal_type + entry_timestamp across a batch.
  /// Each row and its outbox entry are written in ONE transaction (FSD §5.2).
  /// The id is assigned here so the outbox entry can reference it.
  /// Slice 5: each entry_timestamp must be inside the editable window and
  /// not in the future (E8–E10) — checked before anything is written.
  Future<void> insertEntries(List<FoodEntriesCompanion> entries) =>
      transaction(() async {
        final now = DateTime.now();
        for (final e in entries) {
          final err = checkNewTime(e.entryTimestamp.value, now);
          if (err != null) throw EditWindowException(err);
        }
        for (final e in entries) {
          final row = e.id.present ? e : e.copyWith(id: Value(genUuidV7()));
          await into(foodEntries).insert(row);
          await enqueue(
              attachedDatabase, 'food_entries', row.id.value, SyncOperation.insert);
        }
      });

  /// Verification review (Slice 2 FSD §3.4, G8) — the ONE post-commit change
  /// allowed in Slice 2 (FSD §2.3 exception). Not a general edit path: it
  /// only ever sets `is_verified=true`, optionally filling the 8 values when
  /// the caller is inside the 7-day window. Bumps `updated_at` + `version` and
  /// enqueues the update in the same transaction (§5.2 invariant).
  Future<void> verify(
    FoodEntry entry, {
    FoodEntriesCompanion? values,
  }) =>
      transaction(() async {
        final now = DateTime.now();
        final base = values ?? const FoodEntriesCompanion();
        await (update(foodEntries)..where((e) => e.id.equals(entry.id)))
            .write(base.copyWith(
          isVerified: const Value(true),
          updatedAt: Value(now),
          version: Value(entry.version + 1),
        ));
        await enqueue(
            attachedDatabase, 'food_entries', entry.id, SyncOperation.update);
      });

  /// Slice 5 food edit (FSD §3.4, §5, §6). Updates the row in place from
  /// [values] (the review card's fields). Window: the entry's current time
  /// must be inside it, and a changed time must be inside it and not in the
  /// future (E8–E10). Saving an edit verifies the entry (CG-2). Returns the
  /// Undo snapshot. Cache / library side effects stay with the caller (step 4).
  Future<EntryUndo<FoodEntry>> editEntry(
    String id,
    FoodEntriesCompanion values,
  ) =>
      transaction(() async {
        final now = DateTime.now();
        final prior = await _liveRow(id);
        final err = checkEditable(prior.entryTimestamp, now) ??
            (values.entryTimestamp.present
                ? checkNewTime(values.entryTimestamp.value, now)
                : null);
        if (err != null) throw EditWindowException(err);
        await (update(foodEntries)..where((e) => e.id.equals(id)))
            .write(values.copyWith(
          id: const Value.absent(),
          userId: const Value.absent(),
          createdAt: const Value.absent(),
          deletedAt: const Value.absent(),
          isVerified: const Value(true),
          updatedAt: Value(now),
          version: Value(prior.version + 1),
        ));
        await enqueue(attachedDatabase, 'food_entries', id, SyncOperation.update);
        return EntryUndo('food_entries', id, prior);
      });

  /// Slice 5 delete (FSD §3.7): soft delete + outbox, inside the window.
  Future<EntryUndo<FoodEntry>> softDelete(String id) => transaction(() async {
        final now = DateTime.now();
        final prior = await _liveRow(id);
        final err = checkEditable(prior.entryTimestamp, now);
        if (err != null) throw EditWindowException(err);
        await (update(foodEntries)..where((e) => e.id.equals(id)))
            .write(FoodEntriesCompanion(
          deletedAt: Value(now),
          updatedAt: Value(now),
          version: Value(prior.version + 1),
        ));
        await enqueue(attachedDatabase, 'food_entries', id, SyncOperation.update);
        return EntryUndo('food_entries', id, prior);
      });

  /// Undo for [editEntry] / [softDelete] (shared pattern, entry_undo.dart).
  Future<void> restore(EntryUndo<FoodEntry> u) => restoreSnapshot(
        attachedDatabase,
        foodEntries,
        u,
        (p, version, now) =>
            p.copyWith(version: version, updatedAt: now).toCompanion(false),
      );

  Future<FoodEntry> _liveRow(String id) async {
    final row = await (select(foodEntries)
          ..where((e) => e.id.equals(id) & e.deletedAt.isNull()))
        .getSingleOrNull();
    if (row == null) throw StateError('food entry $id not found or deleted');
    return row;
  }

  /// Live unverified (soft-committed) entries, oldest first — the
  /// Needs-attention queue's item type 1 (Slice 2 FSD §3.4; Stage 5c).
  Stream<List<FoodEntry>> watchUnverified(String userId) =>
      (select(foodEntries)
            ..where((e) =>
                e.userId.equals(userId) &
                e.deletedAt.isNull() &
                e.isVerified.equals(false))
            ..orderBy([(e) => OrderingTerm.asc(e.entryTimestamp)]))
          .watch();

  /// Live committed entries for a local-midnight day bucket (dashboard totals, §3.4).
  Stream<List<FoodEntry>> watchEntriesForDay(String userId, DateTime dayStart) {
    final dayEnd = dayStart.add(const Duration(days: 1));
    return (select(foodEntries)
          ..where((e) =>
              e.userId.equals(userId) &
              e.deletedAt.isNull() &
              e.entryTimestamp.isBiggerOrEqualValue(dayStart) &
              e.entryTimestamp.isSmallerThanValue(dayEnd)))
        .watch();
  }

  /// Live active entries with entry_timestamp in [from, to), oldest first
  /// (Slice 4: History, Trends, rolling averages). Unverified rows included —
  /// the stats layer counts them as zero but they still make a day count.
  Stream<List<FoodEntry>> watchEntriesInRange(
          String userId, DateTime from, DateTime to) =>
      (select(foodEntries)
            ..where((e) =>
                e.userId.equals(userId) &
                e.deletedAt.isNull() &
                e.entryTimestamp.isBiggerOrEqualValue(from) &
                e.entryTimestamp.isSmallerThanValue(to))
            ..orderBy([(e) => OrderingTerm.asc(e.entryTimestamp)]))
          .watch();
}
