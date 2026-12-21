import 'package:calorie_tracking_app/data/app_database.dart';
import 'package:calorie_tracking_app/data/enums.dart';
import 'package:calorie_tracking_app/features/editing/edit_window.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  // Direct insert so the timestamp can be set (add() always uses now).
  Future<String> addWater(DateTime at, double oz) async {
    const id = 'w1';
    await db.into(db.waterEntries).insert(WaterEntriesCompanion.insert(
        id: const Value(id), userId: 'u1', entryTimestamp: at, amount: oz));
    return id;
  }

  Future<WaterEntry> row(String id) =>
      (db.select(db.waterEntries)..where((w) => w.id.equals(id))).getSingle();

  Future<int> updates(String id) async => (await (db.select(db.outboxEntries)
            ..where((o) =>
                o.entityId.equals(id) &
                o.operation.equalsValue(SyncOperation.update)))
          .get())
      .length;

  final inWindow = DateTime.now().subtract(const Duration(hours: 1));
  final outside = DateTime.now().subtract(const Duration(days: 10));

  test('edit amount updates in place, bumps version, enqueues', () async {
    final id = await addWater(inWindow, 16);
    await db.waterEntryDao.editAmount(id, 24);
    final r = await row(id);
    expect(r.amount, 24);
    expect(r.version, 2);
    expect(await updates(id), 1);
  });

  test('amount over 100 oz is not blocked in the DAO (UI guard)', () async {
    final id = await addWater(inWindow, 16);
    await db.waterEntryDao.editAmount(id, 120);
    expect((await row(id)).amount, 120);
  });

  test('Undo of an edit restores the prior amount', () async {
    final id = await addWater(inWindow, 16);
    final u = await db.waterEntryDao.editAmount(id, 64);
    await db.waterEntryDao.restore(u);
    final r = await row(id);
    expect(r.amount, 16);
    expect(r.version, 3);
    expect(await updates(id), 2);
  });

  test('edit outside the window is refused, nothing written', () async {
    final id = await addWater(outside, 16);
    await expectLater(
      db.waterEntryDao.editAmount(id, 8),
      throwsA(isA<EditWindowException>().having(
          (e) => e.error, 'error', EditWindowError.outsideWindow)),
    );
    expect((await row(id)).amount, 16);
    expect(await updates(id), 0);
  });

  test('delete soft-deletes; Undo clears deleted_at', () async {
    final id = await addWater(inWindow, 16);
    final u = await db.waterEntryDao.softDelete(id);
    expect((await row(id)).deletedAt, isNotNull);
    await db.waterEntryDao.restore(u);
    expect((await row(id)).deletedAt, isNull);
  });

  test('delete outside the window is refused', () async {
    final id = await addWater(outside, 16);
    await expectLater(
        db.waterEntryDao.softDelete(id), throwsA(isA<EditWindowException>()));
    expect((await row(id)).deletedAt, isNull);
  });
}
