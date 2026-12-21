import 'package:drift/drift.dart';
import '../app_database.dart';
import '../columns.dart' show genUuidV7;
import '../enums.dart';
import '../sync/outbox.dart';
import '../tables.dart';
import '../../features/editing/edit_window.dart';
import 'entry_undo.dart';
import '../../features/fasting/fast_rules.dart';

part 'fast_period_dao.g.dart';

/// What a Start / End / resume did, so its Undo reverses exactly that
/// (Slice 4 FSD §3.2 G2).
enum FastActionKind { start, end, resume }

class FastUndo {
  final String id;
  final FastActionKind kind;

  /// resume only: the end_timestamp the fast had before it was reopened.
  final DateTime? previousEnd;

  const FastUndo(this.id, this.kind, {this.previousEnd});
}

/// Start's outcome: a new fast was written, or the picked time overlaps the
/// most recent fast and nothing was written (UI confirms resume — LG-3).
sealed class FastStartResult {
  const FastStartResult();
}

class FastStarted extends FastStartResult {
  final FastUndo undo;
  const FastStarted(this.undo);
}

class FastOverlapsLast extends FastStartResult {
  final FastPeriod last;
  const FastOverlapsLast(this.last);
}

/// Fast periods (Slice 4 FSD §3.2, §5, §6.5; Architecture v1.0.4).
/// DAO-enforced: at most one running fast; no two active fasts overlap.
/// Every write + its outbox row share ONE transaction (Slice 2 FSD §5.2).
/// Rule violations throw [FastRuleException]; the UI keeps the picker open.
@DriftAccessor(tables: [FastPeriods])
class FastPeriodDao extends DatabaseAccessor<AppDatabase>
    with _$FastPeriodDaoMixin {
  FastPeriodDao(super.db);

  static const _table = 'fast_periods';

  /// drift stores whole seconds. Compare in whole seconds too, or an End in
  /// the same second as its Start could pass here, store as equal, and then
  /// fail the cloud CHECK (end > start) and stall the drain.
  static DateTime _sec(DateTime t) => DateTime.fromMillisecondsSinceEpoch(
      t.millisecondsSinceEpoch ~/ 1000 * 1000);

  // ------------------------------------------------------------------ reads

  Future<FastPeriod?> _running(String userId) => (select(fastPeriods)
        ..where((f) =>
            f.userId.equals(userId) &
            f.deletedAt.isNull() &
            f.endTimestamp.isNull())
        ..limit(1))
      .getSingleOrNull();

  /// Most recent active fast (running or ended). Fasts never overlap, so the
  /// latest start is also the latest end.
  Future<FastPeriod?> _latest(String userId) => (select(fastPeriods)
        ..where((f) => f.userId.equals(userId) & f.deletedAt.isNull())
        ..orderBy([(f) => OrderingTerm.desc(f.entryTimestamp)])
        ..limit(1))
      .getSingleOrNull();

  /// The running fast, or null — Quick log section + Today chip.
  Stream<FastPeriod?> watchRunning(String userId) => (select(fastPeriods)
        ..where((f) =>
            f.userId.equals(userId) &
            f.deletedAt.isNull() &
            f.endTimestamp.isNull())
        ..limit(1))
      .watchSingleOrNull();

  /// Active fasts overlapping [from, to), oldest first (FSD §4.5: a running
  /// fast overlaps through now). History / Trends / Today averages.
  Stream<List<FastPeriod>> watchOverlapping(
          String userId, DateTime from, DateTime to) =>
      (select(fastPeriods)
            ..where((f) =>
                f.userId.equals(userId) &
                f.deletedAt.isNull() &
                f.entryTimestamp.isSmallerThanValue(to) &
                (f.endTimestamp.isNull() |
                    f.endTimestamp.isBiggerThanValue(from)))
            ..orderBy([(f) => OrderingTerm.asc(f.entryTimestamp)]))
          .watch();

  // ----------------------------------------------------------------- writes

  /// Start a fast at [at] (default-now picker, inside the editable window — Slice 5 XR-2).
  Future<FastStartResult> start(String userId, DateTime picked) =>
      transaction(() async {
        final at = _sec(picked);
        final err = checkPickedTime(at, DateTime.now());
        if (err != null) throw FastRuleException(err);
        if (await _running(userId) != null) {
          throw const FastRuleException(FastRuleError.alreadyRunning);
        }
        final last = await _latest(userId);
        if (last != null && overlapsLast(at, last.endTimestamp)) {
          return FastOverlapsLast(last);
        }
        final id = genUuidV7();
        await into(fastPeriods).insert(FastPeriodsCompanion.insert(
          id: Value(id),
          userId: userId,
          entryTimestamp: at,
        ));
        await enqueue(attachedDatabase, _table, id, SyncOperation.insert);
        return FastStarted(FastUndo(id, FastActionKind.start));
      });

  /// Resume (LG-3): reopen the most recent fast — end_timestamp → null.
  Future<FastUndo> resume(String userId, String fastId) =>
      transaction(() async {
        final last = await _latest(userId);
        if (last == null ||
            last.id != fastId ||
            last.endTimestamp == null) {
          throw const FastRuleException(FastRuleError.cannotResume);
        }
        await _write(last, const Value(null));
        return FastUndo(last.id, FastActionKind.resume,
            previousEnd: last.endTimestamp);
      });

  /// End the running fast at [at] (> start, ≤ now, inside the editable window).
  Future<FastUndo> end(String userId, DateTime picked) =>
      transaction(() async {
        final at = _sec(picked);
        final running = await _running(userId);
        if (running == null) {
          throw const FastRuleException(FastRuleError.notRunning);
        }
        final err = checkEnd(at, running.entryTimestamp, DateTime.now());
        if (err != null) throw FastRuleException(err);
        await _write(running, Value(at));
        return FastUndo(running.id, FastActionKind.end);
      });

  /// Undo (G2) — narrow, not a general edit path. Start → soft-delete;
  /// End → running again; resume → previous end restored.
  Future<void> undo(FastUndo u) => transaction(() async {
        final row = await (select(fastPeriods)
              ..where((f) => f.id.equals(u.id)))
            .getSingleOrNull();
        if (row == null || row.deletedAt != null) return;
        final now = DateTime.now();
        switch (u.kind) {
          case FastActionKind.start:
            await (update(fastPeriods)..where((f) => f.id.equals(u.id)))
                .write(FastPeriodsCompanion(
              deletedAt: Value(now),
              updatedAt: Value(now),
              version: Value(row.version + 1),
            ));
            await enqueue(
                attachedDatabase, _table, u.id, SyncOperation.update);
          case FastActionKind.end:
            await _write(row, const Value(null));
          case FastActionKind.resume:
            await _write(row, Value(u.previousEnd));
        }
      });

  /// Slice 5 fast edit (FSD §3.6): start and / or end. Editable while
  /// running or when its end is inside the window. Start follows IC-2
  /// ([checkStartEdit]); a new end must be after the start, not future and
  /// inside the window; a running fast's end can't be set here (use [end]).
  /// The new span must not overlap another fast (F2–F3, XR-1). Returns the
  /// Undo snapshot.
  Future<EntryUndo<FastPeriod>> editFast(
    String id, {
    DateTime? start,
    DateTime? end,
  }) =>
      transaction(() async {
        final now = DateTime.now();
        final prior = await _liveRow(id);
        if (!fastEditable(prior.endTimestamp, now)) {
          throw const EditWindowException(EditWindowError.outsideWindow);
        }
        if (end != null && prior.endTimestamp == null) {
          throw const FastRuleException(FastRuleError.endOnRunning);
        }
        final newStart = start != null ? _sec(start) : prior.entryTimestamp;
        final newEnd = end != null ? _sec(end) : prior.endTimestamp;

        final err = checkStartEdit(
                prior.entryTimestamp, newStart, newEnd ?? now, now) ??
            (end != null ? checkEnd(newEnd!, newStart, now) : null);
        if (err != null) throw FastRuleException(err);

        // Overlap with any other active fast: other.start < newEnd (running
        // = open-ended) AND (other running OR other.end > newStart).
        final clash = await (select(fastPeriods)
              ..where((f) {
                var c = f.userId.equals(prior.userId) &
                    f.deletedAt.isNull() &
                    f.id.equals(id).not() &
                    (f.endTimestamp.isNull() |
                        f.endTimestamp.isBiggerThanValue(newStart));
                if (newEnd != null) {
                  c = c & f.entryTimestamp.isSmallerThanValue(newEnd);
                }
                return c;
              })
              ..limit(1))
            .getSingleOrNull();
        if (clash != null) {
          throw const FastRuleException(FastRuleError.overlaps);
        }

        await (update(fastPeriods)..where((f) => f.id.equals(id)))
            .write(FastPeriodsCompanion(
          entryTimestamp: Value(newStart),
          endTimestamp: Value(newEnd),
          updatedAt: Value(now),
          version: Value(prior.version + 1),
        ));
        await enqueue(attachedDatabase, _table, id, SyncOperation.update);
        return EntryUndo(_table, id, prior);
      });

  /// Slice 5 delete (FSD §3.7): soft delete + outbox; same editable rule.
  Future<EntryUndo<FastPeriod>> softDelete(String id) =>
      transaction(() async {
        final now = DateTime.now();
        final prior = await _liveRow(id);
        if (!fastEditable(prior.endTimestamp, now)) {
          throw const EditWindowException(EditWindowError.outsideWindow);
        }
        await (update(fastPeriods)..where((f) => f.id.equals(id)))
            .write(FastPeriodsCompanion(
          deletedAt: Value(now),
          updatedAt: Value(now),
          version: Value(prior.version + 1),
        ));
        await enqueue(attachedDatabase, _table, id, SyncOperation.update);
        return EntryUndo(_table, id, prior);
      });

  /// Undo for [editFast] / [softDelete] (shared pattern, entry_undo.dart).
  Future<void> restore(EntryUndo<FastPeriod> u) => restoreSnapshot(
        attachedDatabase,
        fastPeriods,
        u,
        (p, version, now) =>
            p.copyWith(version: version, updatedAt: now).toCompanion(false),
      );

  Future<FastPeriod> _liveRow(String id) async {
    final row = await (select(fastPeriods)
          ..where((f) => f.id.equals(id) & f.deletedAt.isNull()))
        .getSingleOrNull();
    if (row == null) throw StateError('fast $id not found or deleted');
    return row;
  }

  /// Set end_timestamp, bump updated_at / version, enqueue.
  Future<void> _write(FastPeriod row, Value<DateTime?> end) async {
    await (update(fastPeriods)..where((f) => f.id.equals(row.id)))
        .write(FastPeriodsCompanion(
      endTimestamp: end,
      updatedAt: Value(DateTime.now()),
      version: Value(row.version + 1),
    ));
    await enqueue(attachedDatabase, _table, row.id, SyncOperation.update);
  }
}
