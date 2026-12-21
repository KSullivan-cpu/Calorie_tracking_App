import 'package:drift/drift.dart';
import '../app_database.dart';
import '../enums.dart';
import '../sync/outbox.dart';

/// Slice 5 shared Undo for edit and delete (FSD §3.4–§3.7, §6).
///
/// Holds the row exactly as it was BEFORE the change. Restoring writes the
/// snapshot back, which reverses both an edit (old values) and a delete
/// (the snapshot's `deleted_at` is null). `version` is never rolled back:
/// the restore sets it to the current value + 1.
///
/// Undo deliberately skips the editable-window check — it restores a state
/// that was already valid seconds ago (decided 2026-12-21).
class EntryUndo<D extends DataClass> {
  /// Table name == outbox entity type == cloud table.
  final String tableName;
  final String id;
  final D prior;
  const EntryUndo(this.tableName, this.id, this.prior);
}

/// Writes [u.prior] back over the live row, bumps `version` / `updated_at`
/// and enqueues the update — one transaction (Slice 2 FSD §5.2 invariant).
///
/// [toRow] builds the full replacement row from the snapshot. It must use
/// `toCompanion(false)` so a null `deleted_at` is written as NULL rather
/// than left absent.
Future<void> restoreSnapshot<T extends Table, D extends DataClass>(
  AppDatabase db,
  TableInfo<T, D> table,
  EntryUndo<D> u,
  Insertable<D> Function(D prior, int version, DateTime now) toRow,
) =>
    db.transaction(() async {
      final current = await db
          .customSelect(
            'SELECT version FROM ${u.tableName} WHERE id = ?',
            variables: [Variable<String>(u.id)],
            readsFrom: {table},
          )
          .getSingleOrNull();
      if (current == null) throw StateError('restore: ${u.id} not found');
      final version = current.read<int>('version') + 1;
      await db.update(table).replace(toRow(u.prior, version, DateTime.now()));
      await enqueue(db, u.tableName, u.id, SyncOperation.update);
    });
