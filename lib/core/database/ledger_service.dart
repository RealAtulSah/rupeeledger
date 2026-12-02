import 'package:drift/drift.dart';
import 'package:rupeeledger/core/database/app_database.dart';
import 'package:rupeeledger/core/database/tables.dart';
import 'package:uuid/uuid.dart';

/// ACID transactional service ensuring all monetary writes and account balances
/// stay strictly consistent inside SQLite transactions.
class LedgerService {
  LedgerService(this._db, {Uuid? uuid}) : _uuid = uuid ?? const Uuid();

  final AppDatabase _db;
  final Uuid _uuid;

  /// Creates a transaction (income, expense, or transfer) and atomically updates
  /// affected account balances. Returns the created transaction ID.
  Future<String> createTransaction({
    required String type,
    required int amountPaise,
    required String accountId,
    String? toAccountId,
    String? categoryId,
    String? subCategoryId,
    required String title,
    String? note,
    String? merchant,
    String? paymentMethod,
    String? receiptPath,
    DateTime? occurredAt,
    List<String> tags = const <String>[],
    String? recurringRuleId,
    String? smsQueueId,
  }) {
    return _db.transaction(() async {
      return _insertTransactionAndAdjustBalances(
        type: type,
        amountPaise: amountPaise,
        accountId: accountId,
        toAccountId: toAccountId,
        categoryId: categoryId,
        subCategoryId: subCategoryId,
        title: title,
        note: note,
        merchant: merchant,
        paymentMethod: paymentMethod,
        receiptPath: receiptPath,
        occurredAt: occurredAt ?? DateTime.now(),
        tags: tags,
        recurringRuleId: recurringRuleId,
        smsQueueId: smsQueueId,
      );
    });
  }

  /// Updates an existing transaction by reversing its prior balance impact,
  /// updating the row/tags, and applying the new balance impact atomically.
  Future<void> updateTransaction({
    required String transactionId,
    required String type,
    required int amountPaise,
    required String accountId,
    String? toAccountId,
    String? categoryId,
    String? subCategoryId,
    required String title,
    String? note,
    String? merchant,
    String? paymentMethod,
    String? receiptPath,
    required DateTime occurredAt,
    List<String>? tags,
  }) {
    _validateTransactionInput(
      type: type,
      amountPaise: amountPaise,
      accountId: accountId,
      toAccountId: toAccountId,
    );

    return _db.transaction(() async {
      final existing = await (_db.select(_db.transactions)
            ..where((t) => t.id.equals(transactionId)))
          .getSingleOrNull();
      if (existing == null) {
        throw StateError('Transaction $transactionId not found');
      }

      // Reverse old account balance effects.
      await _applyBalanceEffects(
        type: existing.type,
        amountPaise: -existing.amountPaise,
        accountId: existing.accountId,
        toAccountId: existing.toAccountId,
      );

      final now = DateTime.now();
      await (_db.update(_db.transactions)
            ..where((t) => t.id.equals(transactionId)))
          .write(
        TransactionsCompanion(
          type: Value(type),
          amountPaise: Value(amountPaise),
          accountId: Value(accountId),
          toAccountId: Value(toAccountId),
          categoryId: Value(categoryId),
          subCategoryId: Value(subCategoryId),
          title: Value(title),
          note: Value(note),
          merchant: Value(merchant),
          paymentMethod: Value(paymentMethod),
          receiptPath: Value(receiptPath),
          occurredAt: Value(occurredAt),
          updatedAt: Value(now),
        ),
      );

      if (tags != null) {
        await (_db.delete(_db.transactionTags)
              ..where((t) => t.transactionId.equals(transactionId)))
            .go();
        await _insertTags(transactionId, tags);
      }

      // Apply new account balance effects.
      await _applyBalanceEffects(
        type: type,
        amountPaise: amountPaise,
        accountId: accountId,
        toAccountId: toAccountId,
      );
    });
  }

  /// Deletes a transaction and atomically reverses its impact on account balances.
  Future<void> deleteTransaction(String transactionId) {
    return _db.transaction(() async {
      final existing = await (_db.select(_db.transactions)
            ..where((t) => t.id.equals(transactionId)))
          .getSingleOrNull();
      if (existing == null) return;

      await _applyBalanceEffects(
        type: existing.type,
        amountPaise: -existing.amountPaise,
        accountId: existing.accountId,
        toAccountId: existing.toAccountId,
      );

      await (_db.delete(_db.transactions)
            ..where((t) => t.id.equals(transactionId)))
          .go();
    });
  }

  /// Posts one installment for [ruleId], creates the transaction, adjusts balances,
  /// increments completed installments, and advances [RecurringRules.nextDueAt].
  Future<String> postRecurringInstallment(
    String ruleId, {
    DateTime? postedAt,
  }) {
    return _db.transaction(() async {
      final rule = await (_db.select(_db.recurringRules)
            ..where((r) => r.id.equals(ruleId)))
          .getSingleOrNull();
      if (rule == null) {
        throw StateError('Recurring rule $ruleId not found');
      }

      final occurredAt = postedAt ?? rule.nextDueAt;
      final txId = await _insertTransactionAndAdjustBalances(
        type: rule.type,
        amountPaise: rule.amountPaise,
        accountId: rule.accountId,
        toAccountId: rule.toAccountId,
        categoryId: rule.categoryId,
        subCategoryId: rule.subCategoryId,
        title: rule.title,
        note: rule.note,
        occurredAt: occurredAt,
        recurringRuleId: rule.id,
      );

      final nextCompleted = rule.completedInstallments + 1;
      final nextDue = _advanceDate(
        rule.nextDueAt,
        frequency: rule.frequency,
        intervalCount: rule.intervalCount,
      );

      var stillActive = rule.isActive;
      if (rule.totalInstallments != null &&
          nextCompleted >= rule.totalInstallments!) {
        stillActive = false;
      }
      if (rule.endAt != null && nextDue.isAfter(rule.endAt!)) {
        stillActive = false;
      }

      await (_db.update(_db.recurringRules)
            ..where((r) => r.id.equals(ruleId)))
          .write(
        RecurringRulesCompanion(
          completedInstallments: Value(nextCompleted),
          nextDueAt: Value(nextDue),
          isActive: Value(stillActive),
          updatedAt: Value(DateTime.now()),
        ),
      );

      return txId;
    });
  }

  /// Records a partial or full debt settlement, creates the corresponding ledger
  /// transaction, adjusts the account balance, and updates the debt status.
  Future<String> recordDebtSettlement({
    required String debtId,
    required int amountPaise,
    required String accountId,
    DateTime? settledAt,
    String? note,
  }) {
    if (amountPaise <= 0) {
      throw ArgumentError.value(
        amountPaise,
        'amountPaise',
        'Settlement amount must be positive',
      );
    }

    return _db.transaction(() async {
      final debt = await (_db.select(_db.debts)
            ..where((d) => d.id.equals(debtId)))
          .getSingleOrNull();
      if (debt == null) {
        throw StateError('Debt $debtId not found');
      }
      if (amountPaise > debt.remainingPaise) {
        throw ArgumentError(
          'Settlement amount ($amountPaise) exceeds remaining (${debt.remainingPaise})',
        );
      }

      final when = settledAt ?? DateTime.now();
      final txType = debt.direction == DebtDirections.lent
          ? TransactionTypes.income
          : TransactionTypes.expense;
      final txTitle = debt.direction == DebtDirections.lent
          ? 'Debt received from ${debt.personName}'
          : 'Debt repaid to ${debt.personName}';

      final txId = await _insertTransactionAndAdjustBalances(
        type: txType,
        amountPaise: amountPaise,
        accountId: accountId,
        title: txTitle,
        note: note,
        occurredAt: when,
      );

      final settlementId = _uuid.v4();
      final now = DateTime.now();
      await _db.into(_db.debtSettlements).insert(
            DebtSettlementsCompanion.insert(
              id: settlementId,
              debtId: debtId,
              amountPaise: amountPaise,
              accountId: accountId,
              transactionId: Value(txId),
              settledAt: when,
              note: Value(note),
              createdAt: now,
            ),
          );

      final newRemaining = debt.remainingPaise - amountPaise;
      final newStatus =
          newRemaining == 0 ? DebtStatuses.settled : DebtStatuses.partial;

      await (_db.update(_db.debts)..where((d) => d.id.equals(debtId))).write(
        DebtsCompanion(
          remainingPaise: Value(newRemaining),
          status: Value(newStatus),
          updatedAt: Value(now),
        ),
      );

      return settlementId;
    });
  }

  /// Contributes to a savings goal, creates a ledger transfer (if linked to a
  /// distinct account) or expense (if earmarked from [accountId]), and updates
  /// the goal progress atomically.
  Future<String> contributeToSavingsGoal({
    required String goalId,
    required int amountPaise,
    required String accountId,
    DateTime? contributedAt,
    String? note,
    bool recordLedgerTransaction = true,
  }) {
    if (amountPaise <= 0) {
      throw ArgumentError.value(
        amountPaise,
        'amountPaise',
        'Contribution amount must be positive',
      );
    }

    return _db.transaction(() async {
      final goal = await (_db.select(_db.savingsGoals)
            ..where((g) => g.id.equals(goalId)))
          .getSingleOrNull();
      if (goal == null) {
        throw StateError('Savings goal $goalId not found');
      }

      final when = contributedAt ?? DateTime.now();
      String? txId;

      if (recordLedgerTransaction) {
        final hasDistinctLinkedAccount =
            goal.linkedAccountId != null && goal.linkedAccountId != accountId;
        txId = await _insertTransactionAndAdjustBalances(
          type: hasDistinctLinkedAccount
              ? TransactionTypes.transfer
              : TransactionTypes.expense,
          amountPaise: amountPaise,
          accountId: accountId,
          toAccountId: hasDistinctLinkedAccount ? goal.linkedAccountId : null,
          title: 'Goal: ${goal.name}',
          note: note,
          occurredAt: when,
        );
      }

      final contributionId = _uuid.v4();
      final now = DateTime.now();
      await _db.into(_db.goalContributions).insert(
            GoalContributionsCompanion.insert(
              id: contributionId,
              goalId: goalId,
              amountPaise: amountPaise,
              accountId: accountId,
              transactionId: Value(txId),
              contributedAt: when,
              note: Value(note),
              createdAt: now,
            ),
          );

      final newSaved = goal.savedPaise + amountPaise;
      await (_db.update(_db.savingsGoals)
            ..where((g) => g.id.equals(goalId)))
          .write(
        SavingsGoalsCompanion(
          savedPaise: Value(newSaved),
          isCompleted: Value(newSaved >= goal.targetPaise),
          updatedAt: Value(now),
        ),
      );

      return contributionId;
    });
  }

  /// Approves a pending SMS item into a real ledger transaction and marks the
  /// SMS queue item as approved atomically.
  Future<String> approveSmsItem({
    required String smsQueueId,
    String? accountId,
    String? categoryId,
    String? subCategoryId,
    String? title,
    String? note,
    String? paymentMethod,
  }) {
    return _db.transaction(() async {
      final item = await (_db.select(_db.smsQueue)
            ..where((s) => s.id.equals(smsQueueId)))
          .getSingleOrNull();
      if (item == null) {
        throw StateError('SMS queue item $smsQueueId not found');
      }
      if (item.status != SmsStatuses.pending) {
        throw StateError('SMS queue item $smsQueueId is already ${item.status}');
      }

      var resolvedAccountId = accountId ?? item.suggestedAccountId;
      if (resolvedAccountId == null) {
        final settings = await (_db.select(_db.appSettings)
              ..where((s) => s.id.equals(1)))
            .getSingleOrNull();
        resolvedAccountId = settings?.defaultAccountId;
      }
      if (resolvedAccountId == null) {
        final fallbackAccount = await (_db.select(_db.accounts)
              ..where((a) => a.isArchived.equals(false))
              ..orderBy([(a) => OrderingTerm.asc(a.sortOrder)])
              ..limit(1))
            .getSingleOrNull();
        resolvedAccountId = fallbackAccount?.id;
      }
      if (resolvedAccountId == null) {
        throw StateError('No active account available to post SMS transaction');
      }

      final txId = await _insertTransactionAndAdjustBalances(
        type: item.parsedType,
        amountPaise: item.parsedAmountPaise,
        accountId: resolvedAccountId,
        categoryId: categoryId ?? item.suggestedCategoryId,
        subCategoryId: subCategoryId ?? item.subCategoryId,
        title: title ?? item.parsedMerchant ?? 'Bank / UPI SMS',
        note: note,
        merchant: item.parsedMerchant,
        paymentMethod: paymentMethod ?? 'upi',
        occurredAt: item.receivedAt,
        smsQueueId: item.id,
      );

      await (_db.update(_db.smsQueue)..where((s) => s.id.equals(smsQueueId)))
          .write(
        SmsQueueCompanion(
          status: const Value(SmsStatuses.approved),
          transactionId: Value(txId),
        ),
      );

      return txId;
    });
  }

  Future<String> _insertTransactionAndAdjustBalances({
    required String type,
    required int amountPaise,
    required String accountId,
    String? toAccountId,
    String? categoryId,
    String? subCategoryId,
    required String title,
    String? note,
    String? merchant,
    String? paymentMethod,
    String? receiptPath,
    required DateTime occurredAt,
    List<String> tags = const <String>[],
    String? recurringRuleId,
    String? smsQueueId,
  }) async {
    _validateTransactionInput(
      type: type,
      amountPaise: amountPaise,
      accountId: accountId,
      toAccountId: toAccountId,
    );

    final id = _uuid.v4();
    final now = DateTime.now();

    await _db.into(_db.transactions).insert(
          TransactionsCompanion.insert(
            id: id,
            type: type,
            amountPaise: amountPaise,
            accountId: accountId,
            toAccountId: Value(toAccountId),
            categoryId: Value(categoryId),
            subCategoryId: Value(subCategoryId),
            title: title,
            note: Value(note),
            merchant: Value(merchant),
            paymentMethod: Value(paymentMethod),
            receiptPath: Value(receiptPath),
            occurredAt: occurredAt,
            recurringRuleId: Value(recurringRuleId),
            smsQueueId: Value(smsQueueId),
            createdAt: now,
            updatedAt: now,
          ),
        );

    await _insertTags(id, tags);
    await _applyBalanceEffects(
      type: type,
      amountPaise: amountPaise,
      accountId: accountId,
      toAccountId: toAccountId,
    );

    return id;
  }

  Future<void> _insertTags(String transactionId, List<String> tags) async {
    final normalized = tags
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .toSet()
        .toList();
    if (normalized.isEmpty) return;

    await _db.batch((batch) {
      batch.insertAll(
        _db.transactionTags,
        [
          for (final tag in normalized)
            TransactionTagsCompanion.insert(
              id: _uuid.v4(),
              transactionId: transactionId,
              tag: tag,
            ),
        ],
      );
    });
  }

  Future<void> _applyBalanceEffects({
    required String type,
    required int amountPaise,
    required String accountId,
    String? toAccountId,
  }) async {
    switch (type) {
      case TransactionTypes.income:
        await _adjustAccountBalance(accountId, amountPaise);
      case TransactionTypes.expense:
        await _adjustAccountBalance(accountId, -amountPaise);
      case TransactionTypes.transfer:
        await _adjustAccountBalance(accountId, -amountPaise);
        if (toAccountId != null) {
          await _adjustAccountBalance(toAccountId, amountPaise);
        }
      default:
        throw ArgumentError.value(type, 'type', 'Unknown transaction type');
    }
  }

  Future<void> _adjustAccountBalance(String accountId, int deltaPaise) async {
    final account = await (_db.select(_db.accounts)
          ..where((a) => a.id.equals(accountId)))
        .getSingleOrNull();
    if (account == null) {
      throw StateError('Account $accountId not found');
    }
    await (_db.update(_db.accounts)..where((a) => a.id.equals(accountId)))
        .write(
      AccountsCompanion(
        currentBalancePaise: Value(account.currentBalancePaise + deltaPaise),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  void _validateTransactionInput({
    required String type,
    required int amountPaise,
    required String accountId,
    String? toAccountId,
  }) {
    if (amountPaise <= 0) {
      throw ArgumentError.value(
        amountPaise,
        'amountPaise',
        'Transaction amount must be greater than zero',
      );
    }
    if (type != TransactionTypes.income &&
        type != TransactionTypes.expense &&
        type != TransactionTypes.transfer) {
      throw ArgumentError.value(type, 'type', 'Invalid transaction type');
    }
    if (type == TransactionTypes.transfer) {
      if (toAccountId == null || toAccountId.isEmpty) {
        throw ArgumentError('Transfer requires a destination account');
      }
      if (toAccountId == accountId) {
        throw ArgumentError('Transfer source and destination must differ');
      }
    }
  }

  DateTime _advanceDate(
    DateTime from, {
    required String frequency,
    required int intervalCount,
  }) {
    final step = intervalCount < 1 ? 1 : intervalCount;
    switch (frequency) {
      case RecurringFrequencies.daily:
        return DateTime(from.year, from.month, from.day + step, from.hour, from.minute);
      case RecurringFrequencies.weekly:
        return DateTime(from.year, from.month, from.day + (7 * step), from.hour, from.minute);
      case RecurringFrequencies.monthly:
        final targetMonth = from.month + step;
        final targetYear = from.year + ((targetMonth - 1) ~/ 12);
        final normalizedMonth = ((targetMonth - 1) % 12) + 1;
        final daysInMonth = DateTime(targetYear, normalizedMonth + 1, 0).day;
        final clampedDay = from.day > daysInMonth ? daysInMonth : from.day;
        return DateTime(targetYear, normalizedMonth, clampedDay, from.hour, from.minute);
      case RecurringFrequencies.yearly:
        final targetYear = from.year + step;
        final daysInMonth = DateTime(targetYear, from.month + 1, 0).day;
        final clampedDay = from.day > daysInMonth ? daysInMonth : from.day;
        return DateTime(targetYear, from.month, clampedDay, from.hour, from.minute);
      default:
        return DateTime(from.year, from.month + step, from.day, from.hour, from.minute);
    }
  }
}
