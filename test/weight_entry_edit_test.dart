import 'package:calorie_tracking_app/data/app_database.dart';
import 'package:calorie_tracking_app/data/daos/weight_entry_dao.dart';
import 'package:calorie_tracking_app/data/enums.dart';
import 'package:calorie_tracking_app/features/editing/edit_window.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<String> addReading(String id, DateTime at, double lbs) async {
    await db.into(db.weightEntries).insert(WeightEntriesCompanion.insert(
        id: Value(id), userId: 'u1', entryTimestamp: at, weight: lbs));
    return id;
  }

  Future<WeightEntry> row(String id) =>
      (db.select(db.weightEntries)..where((w) => w.id.equals(id))).getSingle();

  Future<int> updates(String id) async => (await (db.select(db.outboxEntries)
            ..where((o) =>
                o.entityId.equals(id) &
                o.operation.equalsValue(SyncOperation.update)))
          .get())
      .length;

  // Timestamps are stored as whole seconds — round test times to match.
  DateTime secs(DateTime t) => DateTime.fromMillisecondsSinceEpoch(
      t.millisecondsSinceEpoch ~/ 1000 * 1000);
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  // Mid-morning two and three days ago: inside the window, never future.
  final twoDaysAgo = DateTime(today.year, today.month, today.day - 2, 8);
  final threeDaysAgo = DateTime(today.year, today.month, today.day - 3, 8);
  final outside = DateTime(today.year, today.month, today.day - 10, 8);

  test('edit value only keeps the time; bumps version, enqueues', () async {
    final id = await addReading('w1', twoDaysAgo, 180);
    await db.weightEntryDao.editEntry(id, lbs: 178.4);
    final r = await row(id);
    expect(r.weight, 178.4);
    expect(r.entryTimestamp, twoDaysAgo);
    expect(r.version, 2);
    expect(await updates(id), 1);
  });

  test('edit time within the same day is allowed', () async {
    final id = await addReading('w1', twoDaysAgo, 180);
    final later = secs(twoDaysAgo.add(const Duration(hours: 2)));
    await db.weightEntryDao.editEntry(id, newTime: later);
    expect((await row(id)).entryTimestamp, later);
  });

  test('move to an empty day is allowed', () async {
    final id = await addReading('w1', twoDaysAgo, 180);
    await db.weightEntryDao.editEntry(id, newTime: threeDaysAgo);
    expect((await row(id)).entryTimestamp, threeDaysAgo);
  });

  test('move onto a day with a reading is blocked (CG-1)', () async {
    final id = await addReading('w1', twoDaysAgo, 180);
    await addReading('w2', threeDaysAgo.add(const Duration(hours: 4)), 181);
    await expectLater(
      db.weightEntryDao.editEntry(id, newTime: threeDaysAgo),
      throwsA(isA<WeightDayTakenException>()),
    );
    expect((await row(id)).entryTimestamp, twoDaysAgo);
    expect(await updates(id), 0);
  });

  test('a deleted reading does not block a move', () async {
    final id = await addReading('w1', twoDaysAgo, 180);
    await addReading('w2', threeDaysAgo, 181);
    await db.weightEntryDao.softDelete('w2');
    await db.weightEntryDao.editEntry(id, newTime: threeDaysAgo);
    expect((await row(id)).entryTimestamp, threeDaysAgo);
  });

  test('Undo of an edit restores value and time', () async {
    final id = await addReading('w1', twoDaysAgo, 180);
    final u = await db.weightEntryDao
        .editEntry(id, lbs: 175, newTime: threeDaysAgo);
    await db.weightEntryDao.restore(u);
    final r = await row(id);
    expect(r.weight, 180);
    expect(r.entryTimestamp, twoDaysAgo);
    expect(r.version, 3);
  });

  test('edit outside the window is refused', () async {
    final id = await addReading('w1', outside, 180);
    await expectLater(
      db.weightEntryDao.editEntry(id, lbs: 179),
      throwsA(isA<EditWindowException>().having(
          (e) => e.error, 'error', EditWindowError.outsideWindow)),
    );
  });

  test('delete soft-deletes; Undo clears deleted_at', () async {
    final id = await addReading('w1', twoDaysAgo, 180);
    final u = await db.weightEntryDao.softDelete(id);
    expect((await row(id)).deletedAt, isNotNull);
    await db.weightEntryDao.restore(u);
    expect((await row(id)).deletedAt, isNull);
  });
}
