import 'package:drift/drift.dart';
import '../app_database.dart';
import '../columns.dart' show genUuidV7;
import '../enums.dart';
import '../sync/outbox.dart';
import '../tables.dart';
import '../../features/editing/edit_window.dart';
import 'entry_undo.dart';

part 'water_entry_dao.g.dart';

/// Water entries (Slice 3 FSD §4, §6.1). Amounts are **oz** (MARD v1.0.3
/// §5.5.4). Every write and its outbox entry share ONE transaction
/// (Slice 2 FSD §5.2 invariant).
@DriftAccessor(tables: [WaterEntries])
class WaterEntryDao extends DatabaseAccessor<AppDatabase>
    with _$WaterEntryDaoMixin {
  WaterEntryDao(super.db);

  /// Quick-log Add: one row, timestamp = now, or [at] (Slice 5 Add to this
  /// day — the current clock time on that day, §3.2). [at] must be inside
  /// the window and not in the future. Returns the new id so the
  /// confirmation's Undo can reverse exactly this action.
  Future<String> add(String userId, double amountOz, {DateTime? at}) =>
      transaction(() async {
        final now = DateTime.now();
        if (at != null) {
          final err = checkNewTime(at, now);
          if (err != null) throw EditWindowException(err);
        }
        final id = genUuidV7();
        await into(waterEntries).insert(WaterEntriesCompanion.insert(
          id: Value(id),
          userId: userId,
          entryTimestamp: at ?? now,
          amount: amountOz,
        ));
        await enqueue(
            attachedDatabase, 'water_entries', id, SyncOperation.insert);
        return id;
      });

  /// Undo (Slice 3 FSD §3.1, D4) — the ONE post-commit change in Slice 3.
  /// Not a general delete path: soft-deletes only the rows the last action
  /// wrote. Bumps updated_at + version and enqueues each, in one transaction.
  Future<void> undo(List<String> ids) => transaction(() async {
        final now = DateTime.now();
        for (final id in ids) {
          final row = await (select(waterEntries)
                ..where((w) => w.id.equals(id)))
              .getSingleOrNull();
          if (row == null || row.deletedAt != null) continue;
          await (update(waterEntries)..where((w) => w.id.equals(id))).write(
            WaterEntriesCompanion(
              deletedAt: Value(now),
              updatedAt: Value(now),
              version: Value(row.version + 1),
            ),
          );
          await enqueue(
              attachedDatabase, 'water_entries', id, SyncOperation.update);
        }
      });

  /// Slice 5 water edit (FSD §3.5): amount only — water has no time option
  /// (E5). The > 100 oz guard stays a UI confirmation, as on add (decided
  /// 2026-12-21). Window: the entry must be inside it (E8). Returns the
  /// Undo snapshot.
  Future<EntryUndo<WaterEntry>> editAmount(String id, double amountOz) =>
      transaction(() async {
        final now = DateTime.now();
        final prior = await _liveRow(id);
        final err = checkEditable(prior.entryTimestamp, now);
        if (err != null) throw EditWindowException(err);
        await (update(waterEntries)..where((w) => w.id.equals(id))).write(
          WaterEntriesCompanion(
            amount: Value(amountOz),
            updatedAt: Value(now),
            version: Value(prior.version + 1),
          ),
        );
        await enqueue(attachedDatabase, 'water_entries', id, SyncOperation.update);
        return EntryUndo('water_entries', id, prior);
      });

  /// Slice 5 delete (FSD §3.7): soft delete + outbox, inside the window.
  Future<EntryUndo<WaterEntry>> softDelete(String id) => transaction(() async {
        final now = DateTime.now();
        final prior = await _liveRow(id);
        final err = checkEditable(prior.entryTimestamp, now);
        if (err != null) throw EditWindowException(err);
        await (update(waterEntries)..where((w) => w.id.equals(id))).write(
          WaterEntriesCompanion(
            deletedAt: Value(now),
            updatedAt: Value(now),
            version: Value(prior.version + 1),
          ),
        );
        await enqueue(attachedDatabase, 'water_entries', id, SyncOperation.update);
        return EntryUndo('water_entries', id, prior);
      });

  /// Undo for [editAmount] / [softDelete] (shared pattern, entry_undo.dart).
  Future<void> restore(EntryUndo<WaterEntry> u) => restoreSnapshot(
        attachedDatabase,
        waterEntries,
        u,
        (p, version, now) =>
            p.copyWith(version: version, updatedAt: now).toCompanion(false),
      );

  Future<WaterEntry> _liveRow(String id) async {
    final row = await (select(waterEntries)
          ..where((w) => w.id.equals(id) & w.deletedAt.isNull()))
        .getSingleOrNull();
    if (row == null) throw StateError('water entry $id not found or deleted');
    return row;
  }

  /// Live total (oz) for a local-midnight day bucket; soft-deleted excluded.
  Stream<double> watchDayTotal(String userId, DateTime dayStart) {
    final dayEnd = dayStart.add(const Duration(days: 1));
    final total = waterEntries.amount.sum();
    final q = selectOnly(waterEntries)
      ..addColumns([total])
      ..where(waterEntries.userId.equals(userId) &
          waterEntries.deletedAt.isNull() &
          waterEntries.entryTimestamp.isBiggerOrEqualValue(dayStart) &
          waterEntries.entryTimestamp.isSmallerThanValue(dayEnd));
    return q.map((r) => r.read(total) ?? 0.0).watchSingle();
  }

  /// Live active entries with entry_timestamp in [from, to), oldest first
  /// (Slice 4: History, Trends, rolling averages).
  Stream<List<WaterEntry>> watchEntriesInRange(
          String userId, DateTime from, DateTime to) =>
      (select(waterEntries)
            ..where((w) =>
                w.userId.equals(userId) &
                w.deletedAt.isNull() &
                w.entryTimestamp.isBiggerOrEqualValue(from) &
                w.entryTimestamp.isSmallerThanValue(to))
            ..orderBy([(w) => OrderingTerm.asc(w.entryTimestamp)]))
          .watch();
}
