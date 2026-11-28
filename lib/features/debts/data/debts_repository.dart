import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rupeeledger/core/database/app_database.dart';
import 'package:rupeeledger/core/database/database_provider.dart';
import 'package:rupeeledger/core/database/tables.dart';
import 'package:uuid/uuid.dart';

/// Repository for CRUD on [Debts] and reactive queries on [DebtSettlements].
class DebtsRepository {
  DebtsRepository(this._db, {Uuid? uuid}) : _uuid = uuid ?? const Uuid();

  final AppDatabase _db;
  final Uuid _uuid;

  Stream<List<Debt>> watchDebts() {
    return (_db.select(_db.debts)
          ..orderBy([
            (d) => OrderingTerm.desc(d.updatedAt),
            (d) => OrderingTerm.asc(d.personName),
          ]))
        .watch()
        .map((rows) {
        final copy = [...rows];
        copy.sort((a, b) {
          final aSettled = a.status == DebtStatuses.settled ? 1 : 0;
          final bSettled = b.status == DebtStatuses.settled ? 1 : 0;
          if (aSettled != bSettled) return aSettled.compareTo(bSettled);
          return b.updatedAt.compareTo(a.updatedAt);
        });
        return copy;
      });
  }

  Stream<List<DebtSettlement>> watchSettlements(String debtId) {
    return (_db.select(_db.debtSettlements)
          ..where((s) => s.debtId.equals(debtId))
          ..orderBy([
            (s) => OrderingTerm.desc(s.settledAt),
            (s) => OrderingTerm.desc(s.createdAt),
          ]))
        .watch();
  }

  Future<String> createDebt({
    required String personName,
    String? personPhone,
    required String direction,
    required int principalPaise,
    String? accountId,
    DateTime? dueAt,
    String? note,
  }) async {
    final id = _uuid.v4();
    final now = DateTime.now();
    await _db.into(_db.debts).insert(
          DebtsCompanion.insert(
            id: id,
            personName: personName.trim(),
            personPhone: Value(
              personPhone?.trim().isEmpty == true ? null : personPhone?.trim(),
            ),
            direction: direction,
            principalPaise: principalPaise,
            remainingPaise: principalPaise,
            accountId: Value(accountId),
            dueAt: Value(dueAt),
            note: Value(note?.trim().isEmpty == true ? null : note?.trim()),
            status: const Value(DebtStatuses.open),
            createdAt: now,
            updatedAt: now,
          ),
        );
    return id;
  }

  Future<void> updateDebt({
    required Debt existing,
    required String personName,
    String? personPhone,
    required String direction,
    required int principalPaise,
    String? accountId,
    DateTime? dueAt,
    String? note,
  }) async {
    final settledSoFar =
        (existing.principalPaise - existing.remainingPaise).clamp(0, existing.principalPaise);
    final newRemaining = (principalPaise - settledSoFar).clamp(0, principalPaise);
    final newStatus = newRemaining == 0
        ? DebtStatuses.settled
        : (settledSoFar > 0 ? DebtStatuses.partial : DebtStatuses.open);

    await (_db.update(_db.debts)..where((d) => d.id.equals(existing.id))).write(
      DebtsCompanion(
        personName: Value(personName.trim()),
        personPhone: Value(
          personPhone?.trim().isEmpty == true ? null : personPhone?.trim(),
        ),
        direction: Value(direction),
        principalPaise: Value(principalPaise),
        remainingPaise: Value(newRemaining),
        accountId: Value(accountId),
        dueAt: Value(dueAt),
        note: Value(note?.trim().isEmpty == true ? null : note?.trim()),
        status: Value(newStatus),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> deleteDebt(String id) async {
    await (_db.delete(_db.debts)..where((d) => d.id.equals(id))).go();
  }
}

final debtsRepositoryProvider = Provider<DebtsRepository>((ref) {
  return DebtsRepository(ref.watch(appDatabaseProvider));
});

final debtsProvider = StreamProvider<List<Debt>>((ref) {
  return ref.watch(debtsRepositoryProvider).watchDebts();
});

final debtSettlementsProvider =
    StreamProvider.family<List<DebtSettlement>, String>((ref, debtId) {
  return ref.watch(debtsRepositoryProvider).watchSettlements(debtId);
});
