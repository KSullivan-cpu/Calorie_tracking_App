import 'package:calorie_tracking_app/data/app_database.dart';
import 'package:calorie_tracking_app/data/enums.dart';
import 'package:calorie_tracking_app/features/editing/edit_window.dart';
import 'package:calorie_tracking_app/features/fasting/fast_rules.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  final now = DateTime.now();
  DateTime day(int back, int hour) =>
      DateTime(now.year, now.month, now.day - back, hour);

  Future<String> addFast(String id, DateTime start, DateTime? end) async {
    await db.into(db.fastPeriods).insert(FastPeriodsCompanion.insert(
        id: Value(id),
        userId: 'u1',
        entryTimestamp: start,
        endTimestamp: Value(end)));
    return id;
  }

  Future<FastPeriod> row(String id) =>
      (db.select(db.fastPeriods)..where((f) => f.id.equals(id))).getSingle();

  Future<int> updates(String id) async => (await (db.select(db.outboxEntries)
            ..where((o) =>
                o.entityId.equals(id) &
                o.operation.equalsValue(SyncOperation.update)))
          .get())
      .length;

  Matcher rule(FastRuleError e) =>
      throwsA(isA<FastRuleException>().having((x) => x.error, 'error', e));

  test('edit start and end of an ended fast; bumps version, enqueues',
      () async {
    final id = await addFast('f1', day(3, 20), day(2, 8));
    await db.fastPeriodDao.editFast(id, start: day(3, 19), end: day(2, 10));
    final r = await row(id);
    expect(r.entryTimestamp, day(3, 19));
    expect(r.endTimestamp, day(2, 10));
    expect(r.version, 2);
    expect(await updates(id), 1);
  });

  test('running fast: start editable, end refused', () async {
    final id = await addFast('f1', day(1, 20), null);
    await db.fastPeriodDao.editFast(id, start: day(1, 18));
    expect((await row(id)).entryTimestamp, day(1, 18));
    expect((await row(id)).endTimestamp, isNull);
    await expectLater(db.fastPeriodDao.editFast(id, end: day(0, 0)),
        rule(FastRuleError.endOnRunning));
  });

  test('IC-2: start before the window start is locked', () async {
    final id = await addFast('f1', day(8, 20), day(5, 8));
    await expectLater(db.fastPeriodDao.editFast(id, start: day(6, 1)),
        rule(FastRuleError.startLocked));
    // ...but its end (inside the window) can still change.
    await db.fastPeriodDao.editFast(id, end: day(5, 9));
    expect((await row(id)).endTimestamp, day(5, 9));
  });

  test('fast whose end is outside the window is not editable', () async {
    final id = await addFast('f1', day(10, 20), day(9, 8));
    await expectLater(db.fastPeriodDao.editFast(id, end: day(9, 9)),
        throwsA(isA<EditWindowException>()));
    await expectLater(
        db.fastPeriodDao.softDelete(id), throwsA(isA<EditWindowException>()));
  });

  test('end must be after start', () async {
    final id = await addFast('f1', day(3, 20), day(2, 8));
    await expectLater(db.fastPeriodDao.editFast(id, end: day(3, 19)),
        rule(FastRuleError.endNotAfterStart));
  });

  test('edit that overlaps another fast is refused, nothing written',
      () async {
    await addFast('f0', day(5, 20), day(4, 8));
    final id = await addFast('f1', day(3, 20), day(2, 8));
    await expectLater(db.fastPeriodDao.editFast(id, start: day(4, 6)),
        rule(FastRuleError.overlaps));
    expect((await row(id)).entryTimestamp, day(3, 20));
    expect(await updates(id), 0);
  });

  test('ended fast may not extend into a running fast', () async {
    final id = await addFast('f1', day(3, 20), day(2, 8));
    await addFast('f2', day(1, 20), null);
    await expectLater(db.fastPeriodDao.editFast(id, end: day(1, 21)),
        rule(FastRuleError.overlaps));
  });

  test('a deleted fast does not count as an overlap', () async {
    await addFast('f0', day(5, 20), day(4, 8));
    final id = await addFast('f1', day(3, 20), day(2, 8));
    await db.fastPeriodDao.softDelete('f0');
    await db.fastPeriodDao.editFast(id, start: day(4, 6));
    expect((await row(id)).entryTimestamp, day(4, 6));
  });

  test('Undo of an edit restores start and end', () async {
    final id = await addFast('f1', day(3, 20), day(2, 8));
    final u =
        await db.fastPeriodDao.editFast(id, start: day(3, 18), end: day(2, 9));
    await db.fastPeriodDao.restore(u);
    final r = await row(id);
    expect(r.entryTimestamp, day(3, 20));
    expect(r.endTimestamp, day(2, 8));
    expect(r.version, 3);
  });

  test('delete soft-deletes (running fast included); Undo clears it',
      () async {
    final id = await addFast('f1', day(1, 20), null);
    final u = await db.fastPeriodDao.softDelete(id);
    expect((await row(id)).deletedAt, isNotNull);
    await db.fastPeriodDao.restore(u);
    final r = await row(id);
    expect(r.deletedAt, isNull);
    expect(r.endTimestamp, isNull);
  });
}
