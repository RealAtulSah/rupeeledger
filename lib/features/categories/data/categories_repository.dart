import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rupeeledger/core/database/app_database.dart';
import 'package:rupeeledger/core/database/database_provider.dart';
import 'package:uuid/uuid.dart';

/// Reactive stream of all categories (active and archived).
final allCategoriesProvider = StreamProvider<List<Category>>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return (db.select(db.categories)
        ..orderBy([
          (c) => OrderingTerm.asc(c.type),
          (c) => OrderingTerm.asc(c.isArchived),
          (c) => OrderingTerm.asc(c.sortOrder),
          (c) => OrderingTerm.asc(c.name),
        ]))
      .watch();
});

/// Repository for creating, updating, and archiving categories.
class CategoriesRepository {
  CategoriesRepository(this._db, {Uuid? uuid}) : _uuid = uuid ?? const Uuid();

  final AppDatabase _db;
  final Uuid _uuid;

  Future<String> createCategory({
    required String name,
    required String type,
    required String iconName,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Category name cannot be empty');
    }

    final existingOfType = await (_db.select(_db.categories)
          ..where((c) => c.type.equals(type)))
        .get();
    final id = 'cat_${_uuid.v4()}';

    await _db.into(_db.categories).insert(
          CategoriesCompanion.insert(
            id: id,
            name: trimmed,
            type: type,
            iconName: Value(iconName),
            isDefault: const Value(false),
            isArchived: const Value(false),
            sortOrder: Value(existingOfType.length),
            createdAt: DateTime.now(),
          ),
        );
    return id;
  }

  Future<void> updateCategory({
    required String id,
    required String name,
    required String iconName,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Category name cannot be empty');
    }

    await (_db.update(_db.categories)..where((c) => c.id.equals(id))).write(
      CategoriesCompanion(
        name: Value(trimmed),
        iconName: Value(iconName),
      ),
    );
  }

  Future<void> setArchived(String id, bool archived) async {
    await (_db.update(_db.categories)..where((c) => c.id.equals(id))).write(
      CategoriesCompanion(isArchived: Value(archived)),
    );
  }
}

final categoriesRepositoryProvider = Provider<CategoriesRepository>((ref) {
  return CategoriesRepository(ref.watch(appDatabaseProvider));
});
