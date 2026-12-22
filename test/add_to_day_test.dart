import 'package:calorie_tracking_app/data/app_database.dart';
import 'package:calorie_tracking_app/data/enums.dart';
import 'package:calorie_tracking_app/features/editing/edit_window.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// Slice 5 Stage 3.1 — logging with a chosen time (§3.2–§3.3, CG-1).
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

  final now = DateTime.now();
  DateTime day(int back, int hour) =>
      DateTime(now.year, now.month, now.day - back, hour);
  final future = DateTime.now().add(const Duration(hours: 1));

  Matcher window(EditWindowError e) =>
      throwsA(isA<EditWindowException>().having((x) => x.error, 'error', e));

  group('water', () {
    test('add at a past time inside the window', () async {
      final id = await db.waterEntryDao.add('u1', 16, at: day(2, 9));
      final r = await (db.select(db.waterEntries)..where((w) => w.id.equals(id)))
          .getSingle();
      expect(r.entryTimestamp, day(2, 9));
    });
    test('add without a time is still now', () async {
      final id = await db.waterEntryDao.add('u1', 16);
      final r = await (db.select(db.waterEntries)..where((w) => w.id.equals(id)))
          .getSingle();
      expect(r.entryTimestamp.difference(DateTime.now()).inMinutes.abs(),
          lessThan(1));
    });
    test('outside the window / future refused', () async {
      await expectLater(db.waterEntryDao.add('u1', 16, at: day(10, 9)),
          window(EditWindowError.outsideWindow));
      await expectLater(db.waterEntryDao.add('u1', 16, at: future),
          window(EditWindowError.future));
    });
  });

  group('supplements', () {
    test('logBatch at a past time', () async {
      final ids = await db.supplementEntryDao.logBatch('u1', ['s1'], at: day(1, 8));
      final r = await (db.select(db.supplementEntries)
            ..where((e) => e.id.equals(ids.single)))
          .getSingle();
      expect(r.entryTimestamp, day(1, 8));
    });
    test('outside the window refused, nothing written', () async {
      await expectLater(
          db.supplementEntryDao.logBatch('u1', ['s1'], at: day(10, 8)),
          window(EditWindowError.outsideWindow));
      expect(await db.select(db.supplementEntries).get(), isEmpty);
    });
  });

  group('weight', () {
    test('log on an empty past day inserts', () async {
      final r = await db.weightEntryDao.log('u1', 180, at: day(3, 7));
      expect(r.replaced, isFalse);
      final row = await (db.select(db.weightEntries)
            ..where((w) => w.id.equals(r.id)))
          .getSingle();
      expect(row.entryTimestamp, day(3, 7));
    });
    test('log on a past day with a reading replaces it (CG-1)', () async {
      final first = await db.weightEntryDao.log('u1', 180, at: day(3, 7));
      final second = await db.weightEntryDao.log('u1', 178, at: day(3, 9));
      expect(second.replaced, isTrue);
      expect(second.id, first.id);
      expect(second.previousWeight, 180);
      final rows = await db.select(db.weightEntries).get();
      expect(rows.single.weight, 178);
      expect(rows.single.entryTimestamp, day(3, 9));
    });
    test('Undo of a past-day Replace restores value and time', () async {
      await db.weightEntryDao.log('u1', 180, at: day(3, 7));
      final r = await db.weightEntryDao.log('u1', 178, at: day(3, 9));
      await db.weightEntryDao.undo(r);
      final row = (await db.select(db.weightEntries).get()).single;
      expect(row.weight, 180);
      expect(row.entryTimestamp, day(3, 7));
    });
    test('a past-day log does not touch today', () async {
      final today = await db.weightEntryDao.log('u1', 181);
      final past = await db.weightEntryDao.log('u1', 182, at: day(2, 7));
      expect(past.replaced, isFalse);
      expect(past.id, isNot(today.id));
    });
    test('future refused', () async {
      await expectLater(db.weightEntryDao.log('u1', 180, at: future),
          window(EditWindowError.future));
    });
  });

  group('food', () {
    FoodEntriesCompanion entry(DateTime at) => FoodEntriesCompanion.insert(
          userId: 'u1',
          entryTimestamp: at,
          quantity: 1,
          unit: FoodUnit.item,
          name: 'banana',
          mealType: MealType.snack,
        );
    test('insert at a past time inside the window', () async {
      await db.foodEntryDao.insertEntries([entry(day(4, 15))]);
      expect((await db.select(db.foodEntries).get()).single.entryTimestamp,
          day(4, 15));
    });
    test('batch with one entry outside the window writes nothing', () async {
      await expectLater(
          db.foodEntryDao.insertEntries([entry(day(1, 12)), entry(day(10, 12))]),
          window(EditWindowError.outsideWindow));
      expect(await db.select(db.foodEntries).get(), isEmpty);
      expect(await db.select(db.outboxEntries).get(), isEmpty);
    });
  });
}
