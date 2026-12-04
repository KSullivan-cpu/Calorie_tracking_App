// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'fast_period_dao.dart';

// ignore_for_file: type=lint
mixin _$FastPeriodDaoMixin on DatabaseAccessor<AppDatabase> {
  $FastPeriodsTable get fastPeriods => attachedDatabase.fastPeriods;
  FastPeriodDaoManager get managers => FastPeriodDaoManager(this);
}

class FastPeriodDaoManager {
  final _$FastPeriodDaoMixin _db;
  FastPeriodDaoManager(this._db);
  $$FastPeriodsTableTableManager get fastPeriods =>
      $$FastPeriodsTableTableManager(_db.attachedDatabase, _db.fastPeriods);
}
