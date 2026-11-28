import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rupeeledger/core/database/app_database.dart';
import 'package:rupeeledger/core/database/database_provider.dart';
import 'package:rupeeledger/core/database/ledger_service.dart';
import 'package:rupeeledger/core/database/tables.dart';
import 'package:rupeeledger/core/utils/date_helpers.dart';
import 'package:uuid/uuid.dart';

/// Represents a recurring rule that is due soon or overdue and needs user reminder.
class DueReminderItem {
  const DueReminderItem({
    required this.rule,
    required this.daysUntilDue,
    required this.isOverdue,
  });

  final RecurringRule rule;
  final int daysUntilDue;
  final bool isOverdue;
}

/// Result returned by [RecurringProcessor.processDueRules].
class RecurringProcessResult {
  const RecurringProcessResult({
    required this.autoPostedCount,
    required this.postedRuleIds,
    required this.reminders,
  });

  final int autoPostedCount;
  final List<String> postedRuleIds;
  final List<DueReminderItem> reminders;
}

/// Background & startup processor for [RecurringRules].
class RecurringProcessor {
  RecurringProcessor._();

  static const int _maxCatchUpPostsPerRule = 60;

  /// Auto-posts overdue/due rules with `autoPost == true` via [LedgerService.postRecurringInstallment]
  /// and returns remaining active rules that fall within their reminder window.
  static Future<RecurringProcessResult> processDueRules(
    AppDatabase db,
    LedgerService ledgerService, {
    DateTime? now,
  }) async {
    final reference = now ?? DateTime.now();
    final referenceEndOfDay = DateHelpers.endOfDay(reference);
    final referenceToday = DateHelpers.startOfDay(reference);

    final activeRules = await (db.select(db.recurringRules)
          ..where((r) => r.isActive.equals(true))
          ..orderBy([(r) => OrderingTerm.asc(r.nextDueAt)]))
        .get();

    final postedRuleIds = <String>[];
    var autoPostedCount = 0;

    for (final rule in activeRules) {
      if (!rule.autoPost) continue;

      var current = rule;
      var guard = 0;
      while (current.isActive &&
          !current.nextDueAt.isAfter(referenceEndOfDay) &&
          guard < _maxCatchUpPostsPerRule) {
        await ledgerService.postRecurringInstallment(
          current.id,
          postedAt: current.nextDueAt,
        );
        autoPostedCount++;
        if (!postedRuleIds.contains(current.id)) {
          postedRuleIds.add(current.id);
        }
        guard++;

        final refreshed = await (db.select(db.recurringRules)
              ..where((r) => r.id.equals(current.id)))
            .getSingleOrNull();
        if (refreshed == null) break;
        current = refreshed;
      }
    }

    // Re-query active rules after auto-posts to collect upcoming/overdue reminders.
    final remainingActive = await (db.select(db.recurringRules)
          ..where((r) => r.isActive.equals(true))
          ..orderBy([(r) => OrderingTerm.asc(r.nextDueAt)]))
        .get();

    final reminders = <DueReminderItem>[];
    for (final rule in remainingActive) {
      final dueDay = DateHelpers.startOfDay(rule.nextDueAt);
      final diffDays = dueDay.difference(referenceToday).inDays;
      final isOverdue = diffDays < 0;
      final withinReminderWindow =
          diffDays >= 0 && diffDays <= rule.reminderDaysBefore;

      if (isOverdue || withinReminderWindow) {
        reminders.add(
          DueReminderItem(
            rule: rule,
            daysUntilDue: diffDays,
            isOverdue: isOverdue,
          ),
        );
      }
    }

    return RecurringProcessResult(
      autoPostedCount: autoPostedCount,
      postedRuleIds: postedRuleIds,
      reminders: reminders,
    );
  }
}

/// Repository for CRUD operations on [RecurringRules].
class RecurringRepository {
  RecurringRepository(this._db, {Uuid? uuid}) : _uuid = uuid ?? const Uuid();

  final AppDatabase _db;
  final Uuid _uuid;

  Stream<List<RecurringRule>> watchRules() {
    return (_db.select(_db.recurringRules)
          ..orderBy([
            (r) => OrderingTerm.desc(r.isActive),
            (r) => OrderingTerm.asc(r.nextDueAt),
            (r) => OrderingTerm.asc(r.title),
          ]))
        .watch();
  }

  Future<String> createRule({
    required String title,
    required String type,
    required int amountPaise,
    required String accountId,
    String? toAccountId,
    String? categoryId,
    required String frequency,
    int intervalCount = 1,
    required DateTime nextDueAt,
    DateTime? endAt,
    int? totalInstallments,
    bool autoPost = false,
    int reminderDaysBefore = 1,
    bool isActive = true,
    String? note,
  }) async {
    final id = _uuid.v4();
    final now = DateTime.now();
    await _db.into(_db.recurringRules).insert(
          RecurringRulesCompanion.insert(
            id: id,
            title: title.trim(),
            type: type,
            amountPaise: amountPaise,
            accountId: accountId,
            toAccountId: Value(
              type == TransactionTypes.transfer ? toAccountId : null,
            ),
            categoryId: Value(
              type == TransactionTypes.transfer ? null : categoryId,
            ),
            frequency: frequency,
            intervalCount: Value(intervalCount < 1 ? 1 : intervalCount),
            nextDueAt: nextDueAt,
            endAt: Value(endAt),
            totalInstallments: Value(totalInstallments),
            autoPost: Value(autoPost),
            reminderDaysBefore: Value(reminderDaysBefore),
            isActive: Value(isActive),
            note: Value(note?.trim().isEmpty == true ? null : note?.trim()),
            createdAt: now,
            updatedAt: now,
          ),
        );
    return id;
  }

  Future<void> updateRule({
    required String id,
    required String title,
    required String type,
    required int amountPaise,
    required String accountId,
    String? toAccountId,
    String? categoryId,
    required String frequency,
    required int intervalCount,
    required DateTime nextDueAt,
    DateTime? endAt,
    int? totalInstallments,
    required bool autoPost,
    required int reminderDaysBefore,
    required bool isActive,
    String? note,
  }) async {
    await (_db.update(_db.recurringRules)..where((r) => r.id.equals(id))).write(
      RecurringRulesCompanion(
        title: Value(title.trim()),
        type: Value(type),
        amountPaise: Value(amountPaise),
        accountId: Value(accountId),
        toAccountId: Value(
          type == TransactionTypes.transfer ? toAccountId : null,
        ),
        categoryId: Value(
          type == TransactionTypes.transfer ? null : categoryId,
        ),
        frequency: Value(frequency),
        intervalCount: Value(intervalCount < 1 ? 1 : intervalCount),
        nextDueAt: Value(nextDueAt),
        endAt: Value(endAt),
        totalInstallments: Value(totalInstallments),
        autoPost: Value(autoPost),
        reminderDaysBefore: Value(reminderDaysBefore),
        isActive: Value(isActive),
        note: Value(note?.trim().isEmpty == true ? null : note?.trim()),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> setActive(String id, bool isActive) async {
    await (_db.update(_db.recurringRules)..where((r) => r.id.equals(id))).write(
      RecurringRulesCompanion(
        isActive: Value(isActive),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> deleteRule(String id) async {
    await (_db.delete(_db.recurringRules)..where((r) => r.id.equals(id))).go();
  }
}

final recurringRepositoryProvider = Provider<RecurringRepository>((ref) {
  return RecurringRepository(ref.watch(appDatabaseProvider));
});

final recurringRulesProvider = StreamProvider<List<RecurringRule>>((ref) {
  return ref.watch(recurringRepositoryProvider).watchRules();
});
