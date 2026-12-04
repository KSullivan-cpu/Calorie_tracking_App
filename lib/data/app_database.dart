import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'enums.dart';
import 'columns.dart';
import 'tables.dart';
import 'daos/user_dao.dart';
import 'daos/per_user_targets_dao.dart';
import 'daos/food_entry_dao.dart';
import 'daos/saved_item_dao.dart';
import 'daos/lookup_cache_dao.dart';
import 'daos/water_entry_dao.dart';
import 'daos/weight_entry_dao.dart';
import 'daos/tracked_supplement_dao.dart';
import 'daos/supplement_entry_dao.dart';
import 'daos/fast_period_dao.dart';

part 'app_database.g.dart';

@DriftDatabase(
  tables: [
    Users, PerUserTargets, FoodEntries,
    WaterEntries, WeightEntries, FastPeriods,
    TrackedSupplements, SupplementEntries,
    SavedItems, LookupCacheEntries,
    OutboxEntries,
  ],
  daos: [
    UserDao, PerUserTargetsDao, FoodEntryDao,
    SavedItemDao, LookupCacheDao,
    WaterEntryDao, WeightEntryDao, TrackedSupplementDao, SupplementEntryDao,
    FastPeriodDao,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
      : super(executor ?? driftDatabase(name: 'calorie_tracking'));

  /// v2 (Slice 4 Stage 6): + fast_periods. First migration since Stage 0.
  @override
  int get schemaVersion => 2;

  Future<void> _createFastPeriodIndex() =>
      customStatement('CREATE INDEX IF NOT EXISTS idx_fast_periods_user_time '
          'ON fast_periods (user_id, entry_timestamp) WHERE deleted_at IS NULL');

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();

          await customStatement('CREATE INDEX idx_food_entries_user_time '
              'ON food_entries (user_id, entry_timestamp) WHERE deleted_at IS NULL');
          await customStatement('CREATE INDEX idx_water_entries_user_time '
              'ON water_entries (user_id, entry_timestamp) WHERE deleted_at IS NULL');
          await customStatement('CREATE INDEX idx_weight_entries_user_time '
              'ON weight_entries (user_id, entry_timestamp) WHERE deleted_at IS NULL');
          await _createFastPeriodIndex();
          await customStatement('CREATE INDEX idx_supp_entries_user_time '
              'ON supplement_entries (user_id, entry_timestamp) WHERE deleted_at IS NULL');
          await customStatement('CREATE INDEX idx_supp_entries_supp_time '
              'ON supplement_entries (supplement_id, entry_timestamp) WHERE deleted_at IS NULL');
          await customStatement('CREATE INDEX idx_saved_items_user_name '
              'ON saved_items (user_id, name) WHERE deleted_at IS NULL');
          await customStatement('CREATE INDEX idx_tracked_supp_user '
              'ON tracked_supplements (user_id) WHERE deleted_at IS NULL');

          await customStatement('CREATE INDEX idx_cache_name '
              'ON lookup_cache_entries (name)');
          await customStatement('CREATE INDEX idx_cache_lfu '
              'ON lookup_cache_entries (use_count, last_used_at)');

          await customStatement('CREATE INDEX idx_outbox_queued '
              'ON outbox_entries (queued_at)');
        },
        // Additive only (Architecture §2.6): each step creates what its
        // version introduced; existing rows are untouched.
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            await m.createTable(fastPeriods);
            await _createFastPeriodIndex();
          }
        },
      );
}
