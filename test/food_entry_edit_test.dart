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

  // Direct insert (not insertEntries): since Stage 3.1 insertEntries refuses
  // timestamps outside the window, and these tests need old entries.
  Future<String> addEntry(DateTime at, {bool verified = true}) async {
    await db.batch((b) => b.insertAll(db.foodEntries, [
      FoodEntriesCompanion.insert(
        userId: 'u1',
        entryTimestamp: at,
        quantity: 3,
        unit: FoodUnit.oz,
        name: 'chicken breast',
        mealType: MealType.dinner,
        calories: const Value(140),
        isVerified: Value(verified),
      ),
    ]));
    return (await db.select(db.foodEntries).get()).single.id;
  }

  Future<FoodEntry> row(String id) =>
      (db.select(db.foodEntries)..where((e) => e.id.equals(id))).getSingle();

  Future<int> updates(String id) async => (await (db.select(db.outboxEntries)
            ..where((o) =>
                o.entityId.equals(id) &
                o.operation.equalsValue(SyncOperation.update)))
          .get())
      .length;

  final inWindow = DateTime.now().subtract(const Duration(hours: 1));
  final outside = DateTime.now().subtract(const Duration(days: 10));

  test('edit updates in place, verifies, bumps version, enqueues', () async {
    final id = await addEntry(inWindow, verified: false);
    await db.foodEntryDao.editEntry(
        id, const FoodEntriesCompanion(calories: Value(165), quantity: Value(4)));
    final r = await row(id);
    expect(r.calories, 165);
    expect(r.quantity, 4);
    expect(r.isVerified, isTrue);
    expect(r.version, 2);
    expect(r.name, 'chicken breast');
    expect(await updates(id), 1);
  });

  test('Undo of an edit restores prior values; version keeps rising', () async {
    final id = await addEntry(inWindow);
    final u = await db.foodEntryDao
        .editEntry(id, const FoodEntriesCompanion(calories: Value(999)));
    await db.foodEntryDao.restore(u);
    final r = await row(id);
    expect(r.calories, 140);
    expect(r.version, 3);
    expect(await updates(id), 2);
  });

  test('edit of an entry outside the window is refused, nothing written',
      () async {
    final id = await addEntry(outside);
    await expectLater(
      db.foodEntryDao
          .editEntry(id, const FoodEntriesCompanion(calories: Value(1))),
      throwsA(isA<EditWindowException>().having(
          (e) => e.error, 'error', EditWindowError.outsideWindow)),
    );
    expect((await row(id)).calories, 140);
    expect(await updates(id), 0);
  });

  test('moving the time into the future is refused', () async {
    final id = await addEntry(inWindow);
    await expectLater(
      db.foodEntryDao.editEntry(
          id,
          FoodEntriesCompanion(
              entryTimestamp:
                  Value(DateTime.now().add(const Duration(hours: 1))))),
      throwsA(isA<EditWindowException>()
          .having((e) => e.error, 'error', EditWindowError.future)),
    );
  });

  test('delete soft-deletes; Undo clears deleted_at', () async {
    final id = await addEntry(inWindow);
    final u = await db.foodEntryDao.softDelete(id);
    expect((await row(id)).deletedAt, isNotNull);
    await db.foodEntryDao.restore(u);
    final r = await row(id);
    expect(r.deletedAt, isNull);
    expect(r.version, 3);
    expect(await updates(id), 2);
  });

  test('delete outside the window is refused', () async {
    final id = await addEntry(outside);
    await expectLater(db.foodEntryDao.softDelete(id),
        throwsA(isA<EditWindowException>()));
    expect((await row(id)).deletedAt, isNull);
  });
}
