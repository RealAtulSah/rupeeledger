import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rupeeledger/core/database/app_database.dart';
import 'package:rupeeledger/core/database/database_provider.dart';
import 'package:uuid/uuid.dart';

export 'package:rupeeledger/core/database/database_provider.dart'
    show allSubCategoriesProvider, subCategoriesProvider;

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

  /// Creates a new sub-category under [categoryId] and returns its ID.
  Future<String> createSubCategory({
    required String categoryId,
    required String name,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Sub-category name cannot be empty');
    }

    final existing = await (_db.select(_db.subCategories)
          ..where((s) => s.categoryId.equals(categoryId)))
        .get();
    final id = 'sub_${_uuid.v4()}';

    await _db.into(_db.subCategories).insert(
          SubCategoriesCompanion.insert(
            id: id,
            categoryId: categoryId,
            name: trimmed,
            isDefault: const Value(false),
            isArchived: const Value(false),
            sortOrder: Value(existing.length),
            createdAt: DateTime.now(),
          ),
        );
    return id;
  }

  /// Renames an existing sub-category.
  Future<void> updateSubCategory({
    required String id,
    required String name,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Sub-category name cannot be empty');
    }

    await (_db.update(_db.subCategories)..where((s) => s.id.equals(id))).write(
      SubCategoriesCompanion(name: Value(trimmed)),
    );
  }

  /// Deletes a sub-category safely with foreign keys enabled by clearing
  /// references on transactions, recurring rules, and SMS queue items first.
  Future<void> deleteSubCategory(String id) async {
    await _db.transaction(() async {
      await (_db.update(_db.transactions)
            ..where((t) => t.subCategoryId.equals(id)))
          .write(const TransactionsCompanion(subCategoryId: Value(null)));

      await (_db.update(_db.recurringRules)
            ..where((r) => r.subCategoryId.equals(id)))
          .write(const RecurringRulesCompanion(subCategoryId: Value(null)));

      await (_db.update(_db.smsQueue)
            ..where((s) => s.subCategoryId.equals(id)))
          .write(const SmsQueueCompanion(subCategoryId: Value(null)));

      await (_db.delete(_db.subCategories)..where((s) => s.id.equals(id))).go();
    });
  }

  /// Deletes a category safely with foreign keys enabled by clearing
  /// category/sub-category references and removing dependent budgets & sub-categories.
  Future<void> deleteCategory(String id) async {
    await _db.transaction(() async {
      final subRows = await (_db.select(_db.subCategories)
            ..where((s) => s.categoryId.equals(id)))
          .get();
      final subIds = [for (final s in subRows) s.id];

      await (_db.update(_db.transactions)
            ..where((t) => t.categoryId.equals(id)))
          .write(
        const TransactionsCompanion(
          categoryId: Value(null),
          subCategoryId: Value(null),
        ),
      );

      await (_db.update(_db.recurringRules)
            ..where((r) => r.categoryId.equals(id)))
          .write(
        const RecurringRulesCompanion(
          categoryId: Value(null),
          subCategoryId: Value(null),
        ),
      );

      await (_db.update(_db.smsQueue)
            ..where((s) => s.suggestedCategoryId.equals(id)))
          .write(
        const SmsQueueCompanion(
          suggestedCategoryId: Value(null),
          subCategoryId: Value(null),
        ),
      );

      if (subIds.isNotEmpty) {
        await (_db.update(_db.transactions)
              ..where((t) => t.subCategoryId.isIn(subIds)))
            .write(const TransactionsCompanion(subCategoryId: Value(null)));

        await (_db.update(_db.recurringRules)
              ..where((r) => r.subCategoryId.isIn(subIds)))
            .write(const RecurringRulesCompanion(subCategoryId: Value(null)));

        await (_db.update(_db.smsQueue)
              ..where((s) => s.subCategoryId.isIn(subIds)))
            .write(const SmsQueueCompanion(subCategoryId: Value(null)));
      }

      await (_db.delete(_db.budgets)..where((b) => b.categoryId.equals(id)))
          .go();

      await (_db.delete(_db.subCategories)
            ..where((s) => s.categoryId.equals(id)))
          .go();

      await (_db.delete(_db.categories)..where((c) => c.id.equals(id))).go();
    });
  }
}

final categoriesRepositoryProvider = Provider<CategoriesRepository>((ref) {
  return CategoriesRepository(ref.watch(appDatabaseProvider));
});
