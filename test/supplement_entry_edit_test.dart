import 'package:calorie_tracking_app/data/app_database.dart';
import 'package:calorie_tracking_app/data/enums.dart';
import 'package:calorie_tracking_app/features/editing/edit_window.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.into(db.trackedSupplements).insert(
        TrackedSupplementsCompanion.insert(
            id: const Value('s1'),
            userId: 'u1',
            name: 'Vitamin D',
            type: SupplementType.asNeeded));
  });
  tearDown(() => db.close());

  // Direct insert so the timestamp can be set (logBatch always uses now).
  Future<String> addTaking(DateTime at) async {
    const id = 'e1';
    await db.into(db.supplementEntries).insert(
        SupplementEntriesCompanion.insert(
            id: const Value(id),
            userId: 'u1',
            entryTimestamp: at,
            supplementId: 's1'));
    return id;
  }

  Future<SupplementEntry> row(String id) =>
      (db.select(db.supplementEntries)..where((e) => e.id.equals(id)))
          .getSingle();

  Future<int> updates(String id) async => (await (db.select(db.outboxEntries)
            ..where((o) =>
                o.entityId.equals(id) &
                o.operation.equalsValue(SyncOperation.update)))
          .get())
      .length;

  // Timestamps are stored as whole seconds — round test times to match.
  DateTime secs(DateTime t) => DateTime.fromMillisecondsSinceEpoch(
      t.millisecondsSinceEpoch ~/ 1000 * 1000);
  final now = secs(DateTime.now());
  final inWindow = now.subtract(const Duration(hours: 2));
  final earlier = now.subtract(const Duration(hours: 3));
  final outside = now.subtract(const Duration(days: 10));

  test('edit time updates in place, bumps version, enqueues', () async {
    final id = await addTaking(inWindow);
    await db.supplementEntryDao.editTime(id, earlier);
    final r = await row(id);
    expect(r.entryTimestamp, earlier);
    expect(r.version, 2);
    expect(r.supplementId, 's1');
    expect(await updates(id), 1);
  });

  test('Undo of an edit restores the prior time', () async {
    final id = await addTaking(inWindow);
    final u = await db.supplementEntryDao.editTime(id, earlier);
    await db.supplementEntryDao.restore(u);
    final r = await row(id);
    expect(r.entryTimestamp, inWindow);
    expect(r.version, 3);
  });

  test('moving to a time outside the window is refused', () async {
    final id = await addTaking(inWindow);
    await expectLater(
      db.supplementEntryDao.editTime(id, outside),
      throwsA(isA<EditWindowException>().having(
          (e) => e.error, 'error', EditWindowError.outsideWindow)),
    );
    expect((await row(id)).entryTimestamp, inWindow);
    expect(await updates(id), 0);
  });

  test('moving to a future time is refused', () async {
    final id = await addTaking(inWindow);
    await expectLater(
      db.supplementEntryDao
          .editTime(id, DateTime.now().add(const Duration(hours: 1))),
      throwsA(isA<EditWindowException>()
          .having((e) => e.error, 'error', EditWindowError.future)),
    );
  });

  test('editing an entry already outside the window is refused', () async {
    final id = await addTaking(outside);
    await expectLater(db.supplementEntryDao.editTime(id, inWindow),
        throwsA(isA<EditWindowException>()));
  });

  test('delete soft-deletes; Undo clears deleted_at', () async {
    final id = await addTaking(inWindow);
    final u = await db.supplementEntryDao.softDelete(id);
    expect((await row(id)).deletedAt, isNotNull);
    await db.supplementEntryDao.restore(u);
    expect((await row(id)).deletedAt, isNull);
  });
}
