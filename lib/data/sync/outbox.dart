import '../app_database.dart';
import '../enums.dart';

/// Outbox enqueue invariant (Slice 2 FSD §5.2).
///
/// Call INSIDE the same transaction as the write it records: a synced row
/// without its outbox entry is a silently un-backed-up row. Never call for
/// the lookup cache (local-only, Architecture §1.6).
///
/// `entityType` = the table name (== the cloud table name the drain targets).
Future<void> enqueue(
  AppDatabase db,
  String entityType,
  String entityId,
  SyncOperation op,
) =>
    db.into(db.outboxEntries).insert(OutboxEntriesCompanion.insert(
          entityType: entityType,
          entityId: entityId,
          operation: op,
        ));

/// Entity ids with an outbox row still waiting to drain — History's
/// per-entry cloud-off marker (Slice 4 FSD §3.5 H5, §10; Slice 2 G2).
/// One live query over the whole outbox: it is usually empty or tiny, and
/// the set shrinks as the drain deletes rows, so markers clear on their own.
Stream<Set<String>> watchPendingEntityIds(AppDatabase db) =>
    db.select(db.outboxEntries).watch().map(
        (rows) => {for (final r in rows) r.entityId});
