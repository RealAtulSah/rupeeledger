import 'dart:convert';
import 'dart:io';

import 'package:csv/csv.dart';
import 'package:drift/drift.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:rupeeledger/core/database/app_database.dart';
import 'package:rupeeledger/core/database/database_provider.dart';
import 'package:rupeeledger/core/database/tables.dart';
import 'package:rupeeledger/core/utils/currency_formatter.dart';
import 'package:rupeeledger/core/utils/date_helpers.dart';
import 'package:share_plus/share_plus.dart';

/// Summary counts returned after a JSON backup restore.
class BackupImportSummary {
  const BackupImportSummary({
    required this.accountsCount,
    required this.categoriesCount,
    this.subCategoriesCount = 0,
    required this.transactionsCount,
    required this.recurringRulesCount,
    required this.debtsCount,
    required this.budgetsCount,
    required this.savingsGoalsCount,
  });

  final int accountsCount;
  final int categoriesCount;
  final int subCategoriesCount;
  final int transactionsCount;
  final int recurringRulesCount;
  final int debtsCount;
  final int budgetsCount;
  final int savingsGoalsCount;
}

/// Offline backup/restore and CSV/PDF export service for ₹ledger.
class BackupExportService {
  BackupExportService(this._db);

  static const int backupSchemaVersion = 2;
  static const String appIdentifier = '₹ledger';
  static const Set<String> acceptedAppIdentifiers = {
    '₹ledger',
    'RupeeLedger',
  };

  final AppDatabase _db;

  /// Exports all database tables to a JSON string, explicitly excluding
  /// raw PIN/biometric secrets.
  Future<String> buildJsonBackupString() async {
    final accounts = await _db.select(_db.accounts).get();
    final categories = await _db.select(_db.categories).get();
    final subCategories = await _db.select(_db.subCategories).get();
    final transactions = await _db.select(_db.transactions).get();
    final transactionTags = await _db.select(_db.transactionTags).get();
    final recurringRules = await _db.select(_db.recurringRules).get();
    final debts = await _db.select(_db.debts).get();
    final debtSettlements = await _db.select(_db.debtSettlements).get();
    final budgets = await _db.select(_db.budgets).get();
    final savingsGoals = await _db.select(_db.savingsGoals).get();
    final goalContributions = await _db.select(_db.goalContributions).get();
    final smsQueue = await _db.select(_db.smsQueue).get();
    final settings = await _db.select(_db.appSettings).get();

    final sanitizedSettings = [
      for (final s in settings)
        <String, dynamic>{
          'id': s.id,
          'themeMode': s.themeMode,
          'currencyCode': s.currencyCode,
          'defaultAccountId': s.defaultAccountId,
          // Never export/restore PIN or biometric lock flags as active secrets.
          'pinEnabled': false,
          'biometricEnabled': false,
          'autoLockSeconds': s.autoLockSeconds,
          'screenshotProtection': s.screenshotProtection,
          'smsAutoDetectEnabled': s.smsAutoDetectEnabled,
          'budgetAlertsEnabled': s.budgetAlertsEnabled,
          'recurringRemindersEnabled': s.recurringRemindersEnabled,
          'updatedAt': s.updatedAt.toIso8601String(),
        },
    ];

    final payload = <String, dynamic>{
      'app': appIdentifier,
      'schemaVersion': backupSchemaVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'tables': <String, dynamic>{
        'accounts': [for (final a in accounts) _accountToJson(a)],
        'categories': [for (final c in categories) _categoryToJson(c)],
        'subCategories': [
          for (final s in subCategories) _subCategoryToJson(s),
        ],
        'transactions': [for (final t in transactions) _transactionToJson(t)],
        'transactionTags': [
          for (final tag in transactionTags) _tagToJson(tag),
        ],
        'recurringRules': [
          for (final r in recurringRules) _recurringToJson(r),
        ],
        'debts': [for (final d in debts) _debtToJson(d)],
        'debtSettlements': [
          for (final ds in debtSettlements) _debtSettlementToJson(ds),
        ],
        'budgets': [for (final b in budgets) _budgetToJson(b)],
        'savingsGoals': [for (final g in savingsGoals) _goalToJson(g)],
        'goalContributions': [
          for (final gc in goalContributions) _goalContributionToJson(gc),
        ],
        'smsQueue': [for (final sms in smsQueue) _smsToJson(sms)],
        'appSettings': sanitizedSettings,
      },
    };

    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  /// Writes the full JSON backup to a local file and returns it.
  Future<File> exportJsonBackup() async {
    final jsonString = await buildJsonBackupString();
    final dir = await getApplicationDocumentsDirectory();
    final stamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
    final file = File(p.join(dir.path, 'rupeeledger_backup_$stamp.json'));
    await file.writeAsString(jsonString, flush: true);
    return file;
  }

  /// Lets the user select a `.json` backup file and restores it inside
  /// an ACID database transaction. Returns `null` if cancelled.
  Future<BackupImportSummary?> pickAndImportJsonBackup({
    bool replaceExisting = true,
  }) async {
    final files = await FilePicker.pickFiles(
      dialogTitle: 'Select ₹ledger JSON Backup',
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    if (files.isEmpty) return null;

    final picked = files.first;
    final bytes = await picked.readAsBytes();
    final content = utf8.decode(bytes);

    return importJsonBackup(content, replaceExisting: replaceExisting);
  }

  /// Imports a ₹ledger JSON backup inside an ACID `db.transaction`.
  ///
  /// Accepts both legacy `'RupeeLedger'` (v1) and `'₹ledger'` (v2) backups.
  /// When [replaceExisting] is `true`, clears existing rows across all tables
  /// in foreign-key-safe order before inserting restored rows.
  Future<BackupImportSummary> importJsonBackup(
    String jsonString, {
    bool replaceExisting = true,
  }) async {
    final decoded = jsonDecode(jsonString);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid backup JSON root object.');
    }
    final app = decoded['app'];
    if (app is! String || !acceptedAppIdentifiers.contains(app)) {
      throw const FormatException('File is not a ₹ledger backup.');
    }
    final version = decoded['schemaVersion'];
    if (version is! int || version < 1 || version > backupSchemaVersion) {
      throw FormatException('Unsupported backup schema version: $version');
    }
    final tables = decoded['tables'];
    if (tables is! Map<String, dynamic>) {
      throw const FormatException('Backup file is missing "tables" section.');
    }

    List<Map<String, dynamic>> readList(String key) {
      final raw = tables[key];
      if (raw == null) return const <Map<String, dynamic>>[];
      if (raw is! List) {
        throw FormatException('Invalid table format for "$key".');
      }
      return raw.whereType<Map<String, dynamic>>().toList();
    }

    final accountMaps = readList('accounts');
    final categoryMaps = readList('categories');
    final subCategoryMaps = readList('subCategories');
    final transactionMaps = readList('transactions');
    final tagMaps = readList('transactionTags');
    final recurringMaps = readList('recurringRules');
    final debtMaps = readList('debts');
    final settlementMaps = readList('debtSettlements');
    final budgetMaps = readList('budgets');
    final goalMaps = readList('savingsGoals');
    final contributionMaps = readList('goalContributions');
    final smsMaps = readList('smsQueue');
    final settingsMaps = readList('appSettings');

    final insertMode =
        replaceExisting ? InsertMode.insertOrReplace : InsertMode.insertOrIgnore;

    await _db.transaction(() async {
      if (replaceExisting) {
        // Delete children before parents so PRAGMA foreign_keys = ON holds.
        await _db.delete(_db.transactionTags).go();
        await _db.delete(_db.debtSettlements).go();
        await _db.delete(_db.goalContributions).go();
        await _db.delete(_db.smsQueue).go();
        await _db.delete(_db.transactions).go();
        await _db.delete(_db.recurringRules).go();
        await _db.delete(_db.budgets).go();
        await _db.delete(_db.debts).go();
        await _db.delete(_db.savingsGoals).go();
        await _db.delete(_db.subCategories).go();
        await _db.delete(_db.categories).go();
        await _db.delete(_db.accounts).go();
        await _db.delete(_db.appSettings).go();
      }

      await _db.batch((batch) {
        if (accountMaps.isNotEmpty) {
          batch.insertAll(
            _db.accounts,
            [for (final m in accountMaps) _accountFromJson(m)],
            mode: insertMode,
          );
        }
        if (categoryMaps.isNotEmpty) {
          batch.insertAll(
            _db.categories,
            [for (final m in categoryMaps) _categoryFromJson(m)],
            mode: insertMode,
          );
        }
        if (subCategoryMaps.isNotEmpty) {
          batch.insertAll(
            _db.subCategories,
            [for (final m in subCategoryMaps) _subCategoryFromJson(m)],
            mode: insertMode,
          );
        }
        if (transactionMaps.isNotEmpty) {
          batch.insertAll(
            _db.transactions,
            [for (final m in transactionMaps) _transactionFromJson(m)],
            mode: insertMode,
          );
        }
        if (tagMaps.isNotEmpty) {
          batch.insertAll(
            _db.transactionTags,
            [for (final m in tagMaps) _tagFromJson(m)],
            mode: insertMode,
          );
        }
        if (recurringMaps.isNotEmpty) {
          batch.insertAll(
            _db.recurringRules,
            [for (final m in recurringMaps) _recurringFromJson(m)],
            mode: insertMode,
          );
        }
        if (debtMaps.isNotEmpty) {
          batch.insertAll(
            _db.debts,
            [for (final m in debtMaps) _debtFromJson(m)],
            mode: insertMode,
          );
        }
        if (settlementMaps.isNotEmpty) {
          batch.insertAll(
            _db.debtSettlements,
            [for (final m in settlementMaps) _debtSettlementFromJson(m)],
            mode: insertMode,
          );
        }
        if (budgetMaps.isNotEmpty) {
          batch.insertAll(
            _db.budgets,
            [for (final m in budgetMaps) _budgetFromJson(m)],
            mode: insertMode,
          );
        }
        if (goalMaps.isNotEmpty) {
          batch.insertAll(
            _db.savingsGoals,
            [for (final m in goalMaps) _goalFromJson(m)],
            mode: insertMode,
          );
        }
        if (contributionMaps.isNotEmpty) {
          batch.insertAll(
            _db.goalContributions,
            [for (final m in contributionMaps) _goalContributionFromJson(m)],
            mode: insertMode,
          );
        }
        if (smsMaps.isNotEmpty) {
          batch.insertAll(
            _db.smsQueue,
            [for (final m in smsMaps) _smsFromJson(m)],
            mode: insertMode,
          );
        }
        if (settingsMaps.isNotEmpty) {
          batch.insertAll(
            _db.appSettings,
            [for (final m in settingsMaps) _settingsFromJson(m)],
            mode: insertMode,
          );
        }
      });
    });

    return BackupImportSummary(
      accountsCount: accountMaps.length,
      categoriesCount: categoryMaps.length,
      subCategoriesCount: subCategoryMaps.length,
      transactionsCount: transactionMaps.length,
      recurringRulesCount: recurringMaps.length,
      debtsCount: debtMaps.length,
      budgetsCount: budgetMaps.length,
      savingsGoalsCount: goalMaps.length,
    );
  }

  /// Exports filtered transactions as a UTF-8 CSV file and returns the [File].
  Future<File> exportCsv({
    DateTime? startDate,
    DateTime? endDate,
    String? accountId,
  }) async {
    final txs = await _queryFilteredTransactions(
      startDate: startDate,
      endDate: endDate,
      accountId: accountId,
    );
    final accounts = await _db.select(_db.accounts).get();
    final categories = await _db.select(_db.categories).get();
    final tags = await _db.select(_db.transactionTags).get();

    final accountMap = {for (final a in accounts) a.id: a.name};
    final categoryMap = {for (final c in categories) c.id: c.name};
    final tagsByTx = <String, List<String>>{};
    for (final tag in tags) {
      tagsByTx.putIfAbsent(tag.transactionId, () => <String>[]).add(tag.tag);
    }

    final rows = <List<dynamic>>[
      <String>[
        'Date',
        'Time',
        'Type',
        'Title',
        'Category',
        'Account',
        'To Account',
        'Amount (INR)',
        'Amount (Paise)',
        'Merchant',
        'Payment Method',
        'Tags',
        'Note',
      ],
      for (final tx in txs)
        <dynamic>[
          DateFormat('yyyy-MM-dd').format(tx.occurredAt),
          DateFormat('HH:mm').format(tx.occurredAt),
          tx.type,
          tx.title,
          tx.categoryId != null ? (categoryMap[tx.categoryId] ?? '') : '',
          accountMap[tx.accountId] ?? tx.accountId,
          tx.toAccountId != null ? (accountMap[tx.toAccountId] ?? '') : '',
          (tx.amountPaise / 100.0).toStringAsFixed(2),
          tx.amountPaise,
          tx.merchant ?? '',
          tx.paymentMethod ?? '',
          (tagsByTx[tx.id] ?? const <String>[]).join('; '),
          tx.note ?? '',
        ],
    ];

    final encodedCsv = csv.encode(rows);
    final dir = await getApplicationDocumentsDirectory();
    final stamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
    final file = File(p.join(dir.path, 'rupeeledger_export_$stamp.csv'));
    await file.writeAsString(encodedCsv, flush: true);
    return file;
  }

  /// Builds a strictly flat, zero-gradient PDF financial statement as bytes.
  Future<Uint8List> buildPdfReportBytes({
    DateTime? startDate,
    DateTime? endDate,
    String? accountId,
  }) async {
    final txs = await _queryFilteredTransactions(
      startDate: startDate,
      endDate: endDate,
      accountId: accountId,
    );
    final accounts = await (_db.select(_db.accounts)
          ..where((a) => a.isArchived.equals(false))
          ..orderBy([(a) => OrderingTerm.asc(a.sortOrder)]))
        .get();
    final categories = await _db.select(_db.categories).get();

    final accountMap = {for (final a in accounts) a.id: a.name};
    final categoryMap = {for (final c in categories) c.id: c.name};

    var totalIncomePaise = 0;
    var totalExpensePaise = 0;
    final categorySpend = <String, int>{};

    for (final tx in txs) {
      if (tx.type == TransactionTypes.income) {
        totalIncomePaise += tx.amountPaise;
      } else if (tx.type == TransactionTypes.expense) {
        totalExpensePaise += tx.amountPaise;
        final catName =
            tx.categoryId != null ? (categoryMap[tx.categoryId] ?? 'Other') : 'Uncategorized';
        categorySpend[catName] = (categorySpend[catName] ?? 0) + tx.amountPaise;
      }
    }

    final netFlowPaise = totalIncomePaise - totalExpensePaise;
    final netWorthPaise = accounts
        .where((a) => a.includeInNetWorth)
        .fold<int>(0, (sum, a) => sum + a.currentBalancePaise);

    // Strictly flat palette matching RupeeColors light tokens.
    const bgLight = PdfColor.fromInt(0xFFFAFAFA);
    const borderGrey = PdfColor.fromInt(0xFFE5E7EB);
    const inkPrimary = PdfColor.fromInt(0xFF111827);
    const inkSecondary = PdfColor.fromInt(0xFF6B7280);
    const incomeGreen = PdfColor.fromInt(0xFF15803D);
    const expenseRed = PdfColor.fromInt(0xFFB91C1C);
    const transferBlue = PdfColor.fromInt(0xFF1D4ED8);

    final pdfTheme = await _loadPdfTheme();
    final pdf = pw.Document(theme: pdfTheme);

    final periodLabel = _formatPeriodLabel(startDate, endDate);
    final accountFilterLabel = accountId != null
        ? (accountMap[accountId] ?? 'Selected Account')
        : 'All Accounts';

    final topCategories = categorySpend.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        header: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  '₹ledger Financial Report',
                  style: pw.TextStyle(
                    fontSize: 16,
                    fontWeight: pw.FontWeight.bold,
                    color: inkPrimary,
                  ),
                ),
                pw.Text(
                  'Generated ${DateFormat('d MMM yyyy').format(DateTime.now())}',
                  style: const pw.TextStyle(fontSize: 9, color: inkSecondary),
                ),
              ],
            ),
            pw.SizedBox(height: 4),
            pw.Text(
              'Period: $periodLabel   |   Scope: $accountFilterLabel',
              style: const pw.TextStyle(fontSize: 10, color: inkSecondary),
            ),
            pw.SizedBox(height: 8),
            pw.Container(height: 1, color: borderGrey),
            pw.SizedBox(height: 12),
          ],
        ),
        footer: (context) => pw.Container(
          alignment: pw.Alignment.centerRight,
          padding: const pw.EdgeInsets.only(top: 8),
          decoration: const pw.BoxDecoration(
            border: pw.Border(top: pw.BorderSide(color: borderGrey, width: 1)),
          ),
          child: pw.Text(
            'Page ${context.pageNumber} of ${context.pagesCount}',
            style: const pw.TextStyle(fontSize: 9, color: inkSecondary),
          ),
        ),
        build: (context) => [
          pw.Row(
            children: [
              _pdfMetricBox(
                label: 'Total Income',
                value: _pdfInr(totalIncomePaise),
                valueColor: incomeGreen,
                borderColor: borderGrey,
                labelColor: inkSecondary,
              ),
              pw.SizedBox(width: 8),
              _pdfMetricBox(
                label: 'Total Expense',
                value: _pdfInr(totalExpensePaise),
                valueColor: expenseRed,
                borderColor: borderGrey,
                labelColor: inkSecondary,
              ),
              pw.SizedBox(width: 8),
              _pdfMetricBox(
                label: 'Net Cashflow',
                value: _pdfInr(netFlowPaise, showSign: true),
                valueColor: netFlowPaise >= 0 ? incomeGreen : expenseRed,
                borderColor: borderGrey,
                labelColor: inkSecondary,
              ),
              pw.SizedBox(width: 8),
              _pdfMetricBox(
                label: 'Net Worth',
                value: _pdfInr(netWorthPaise),
                valueColor: inkPrimary,
                borderColor: borderGrey,
                labelColor: inkSecondary,
              ),
            ],
          ),
          pw.SizedBox(height: 18),
          pw.Text(
            'Account Balances',
            style: pw.TextStyle(
              fontSize: 12,
              fontWeight: pw.FontWeight.bold,
              color: inkPrimary,
            ),
          ),
          pw.SizedBox(height: 6),
          pw.TableHelper.fromTextArray(
            border: pw.TableBorder.all(color: borderGrey, width: 0.75),
            headerDecoration: const pw.BoxDecoration(color: bgLight),
            headerStyle: pw.TextStyle(
              fontSize: 9,
              fontWeight: pw.FontWeight.bold,
              color: inkPrimary,
            ),
            cellStyle: const pw.TextStyle(fontSize: 9, color: inkPrimary),
            cellAlignment: pw.Alignment.centerLeft,
            headerAlignment: pw.Alignment.centerLeft,
            headers: const ['Account', 'Type', 'Last 4', 'Current Balance'],
            data: [
              for (final acc in accounts)
                [
                  acc.name,
                  acc.type.toUpperCase(),
                  acc.lastFour ?? '-',
                  _pdfInr(acc.currentBalancePaise),
                ],
            ],
          ),
          if (topCategories.isNotEmpty) ...[
            pw.SizedBox(height: 18),
            pw.Text(
              'Expense Breakdown by Category',
              style: pw.TextStyle(
                fontSize: 12,
                fontWeight: pw.FontWeight.bold,
                color: inkPrimary,
              ),
            ),
            pw.SizedBox(height: 6),
            pw.TableHelper.fromTextArray(
              border: pw.TableBorder.all(color: borderGrey, width: 0.75),
              headerDecoration: const pw.BoxDecoration(color: bgLight),
              headerStyle: pw.TextStyle(
                fontSize: 9,
                fontWeight: pw.FontWeight.bold,
                color: inkPrimary,
              ),
              cellStyle: const pw.TextStyle(fontSize: 9, color: inkPrimary),
              headers: const ['Category', 'Spent', 'Share'],
              data: [
                for (final entry in topCategories.take(12))
                  [
                    entry.key,
                    _pdfInr(entry.value),
                    totalExpensePaise > 0
                        ? '${((entry.value * 100) / totalExpensePaise).toStringAsFixed(1)}%'
                        : '0.0%',
                  ],
              ],
            ),
          ],
          pw.SizedBox(height: 18),
          pw.Text(
            'Transactions (${txs.length})',
            style: pw.TextStyle(
              fontSize: 12,
              fontWeight: pw.FontWeight.bold,
              color: inkPrimary,
            ),
          ),
          pw.SizedBox(height: 6),
          if (txs.isEmpty)
            pw.Container(
              padding: const pw.EdgeInsets.all(14),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: borderGrey),
                borderRadius: pw.BorderRadius.circular(6),
              ),
              child: pw.Text(
                'No transactions recorded for the selected filters.',
                style: const pw.TextStyle(fontSize: 10, color: inkSecondary),
              ),
            )
          else
            pw.Table(
              border: pw.TableBorder.all(color: borderGrey, width: 0.75),
              columnWidths: const {
                0: pw.FlexColumnWidth(1.5),
                1: pw.FlexColumnWidth(2.6),
                2: pw.FlexColumnWidth(1.8),
                3: pw.FlexColumnWidth(1.6),
                4: pw.FlexColumnWidth(1.7),
              },
              children: [
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: bgLight),
                  children: [
                    _pdfCell('Date', bold: true, color: inkPrimary),
                    _pdfCell('Title', bold: true, color: inkPrimary),
                    _pdfCell('Category', bold: true, color: inkPrimary),
                    _pdfCell('Account', bold: true, color: inkPrimary),
                    _pdfCell(
                      'Amount',
                      bold: true,
                      color: inkPrimary,
                      alignRight: true,
                    ),
                  ],
                ),
                for (final tx in txs)
                  pw.TableRow(
                    children: [
                      _pdfCell(
                        DateFormat('dd MMM yy').format(tx.occurredAt),
                        color: inkSecondary,
                      ),
                      _pdfCell(tx.title, color: inkPrimary),
                      _pdfCell(
                        tx.type == TransactionTypes.transfer
                            ? 'Transfer'
                            : (categoryMap[tx.categoryId] ?? '-'),
                        color: inkSecondary,
                      ),
                      _pdfCell(
                        accountMap[tx.accountId] ?? '-',
                        color: inkSecondary,
                      ),
                      _pdfCell(
                        _pdfInr(
                          tx.amountPaise,
                          showSign: tx.type != TransactionTypes.transfer,
                          isExpense: tx.type == TransactionTypes.expense,
                        ),
                        bold: true,
                        color: tx.type == TransactionTypes.income
                            ? incomeGreen
                            : (tx.type == TransactionTypes.expense
                                ? expenseRed
                                : transferBlue),
                        alignRight: true,
                      ),
                    ],
                  ),
              ],
            ),
        ],
      ),
    );

    return pdf.save();
  }

  /// Writes the generated PDF statement to a local `.pdf` file and returns it.
  Future<File> exportPdfReport({
    DateTime? startDate,
    DateTime? endDate,
    String? accountId,
  }) async {
    final bytes = await buildPdfReportBytes(
      startDate: startDate,
      endDate: endDate,
      accountId: accountId,
    );
    final dir = await getApplicationDocumentsDirectory();
    final stamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
    final file = File(p.join(dir.path, 'rupeeledger_statement_$stamp.pdf'));
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  /// Opens the system print/preview sheet for the generated PDF statement.
  Future<void> previewPdfReport({
    DateTime? startDate,
    DateTime? endDate,
    String? accountId,
  }) async {
    final bytes = await buildPdfReportBytes(
      startDate: startDate,
      endDate: endDate,
      accountId: accountId,
    );
    await Printing.layoutPdf(
      name: 'RupeeLedger_Statement.pdf',
      onLayout: (_) async => bytes,
    );
  }

  /// Shares any exported file via the native Android share sheet.
  Future<void> shareFile(
    File file, {
    String? subject,
    String? text,
  }) async {
    await SharePlus.instance.share(
      ShareParams(
        files: <XFile>[XFile(file.path)],
        subject: subject,
        text: text,
      ),
    );
  }

  Future<List<Transaction>> _queryFilteredTransactions({
    DateTime? startDate,
    DateTime? endDate,
    String? accountId,
  }) {
    final query = _db.select(_db.transactions);
    query.where((t) {
      Expression<bool> predicate = const Constant(true);
      if (startDate != null) {
        predicate = predicate &
            t.occurredAt.isBiggerOrEqualValue(DateHelpers.startOfDay(startDate));
      }
      if (endDate != null) {
        predicate = predicate &
            t.occurredAt.isSmallerOrEqualValue(DateHelpers.endOfDay(endDate));
      }
      if (accountId != null && accountId.isNotEmpty) {
        predicate = predicate &
            (t.accountId.equals(accountId) | t.toAccountId.equals(accountId));
      }
      return predicate;
    });
    query.orderBy([
      (t) => OrderingTerm.desc(t.occurredAt),
      (t) => OrderingTerm.desc(t.createdAt),
    ]);
    return query.get();
  }

  static pw.Widget _pdfMetricBox({
    required String label,
    required String value,
    required PdfColor valueColor,
    required PdfColor borderColor,
    required PdfColor labelColor,
  }) {
    return pw.Expanded(
      child: pw.Container(
        padding: const pw.EdgeInsets.all(10),
        decoration: pw.BoxDecoration(
          border: pw.Border.all(color: borderColor, width: 1),
          borderRadius: pw.BorderRadius.circular(6),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(label, style: pw.TextStyle(fontSize: 8, color: labelColor)),
            pw.SizedBox(height: 4),
            pw.Text(
              value,
              style: pw.TextStyle(
                fontSize: 11,
                fontWeight: pw.FontWeight.bold,
                color: valueColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static pw.Widget _pdfCell(
    String text, {
    required PdfColor color,
    bool bold = false,
    bool alignRight = false,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      child: pw.Text(
        text,
        textAlign: alignRight ? pw.TextAlign.right : pw.TextAlign.left,
        style: pw.TextStyle(
          fontSize: 8.5,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
          color: color,
        ),
      ),
    );
  }

  static Future<pw.ThemeData> _loadPdfTheme() async {
    try {
      final regularData = await rootBundle.load('assets/fonts/Roboto-Regular.ttf');
      final boldData = await rootBundle.load('assets/fonts/Roboto-Bold.ttf');
      return pw.ThemeData.withFont(
        base: pw.Font.ttf(regularData),
        bold: pw.Font.ttf(boldData),
      );
    } catch (_) {
      return pw.ThemeData.withFont(
        base: pw.Font.helvetica(),
        bold: pw.Font.helveticaBold(),
      );
    }
  }

  /// Formats integer paise with the Unicode ₹ glyph (supported by bundled Roboto).
  static String _pdfInr(
    int amountPaise, {
    bool showSign = false,
    bool isExpense = false,
  }) {
    final effectivePaise = isExpense ? -amountPaise.abs() : amountPaise;
    return CurrencyFormatter.formatPaise(
      effectivePaise,
      showSign: showSign,
    );
  }

  static String _formatPeriodLabel(DateTime? start, DateTime? end) {
    if (start == null && end == null) return 'All Time';
    final fmt = DateFormat('d MMM yyyy');
    final fromStr = start != null ? fmt.format(start) : 'Beginning';
    final toStr = end != null ? fmt.format(end) : 'Today';
    return '$fromStr – $toStr';
  }

  // --- JSON Serialization helpers ---

  Map<String, dynamic> _accountToJson(Account a) => {
        'id': a.id,
        'name': a.name,
        'type': a.type,
        'openingBalancePaise': a.openingBalancePaise,
        'currentBalancePaise': a.currentBalancePaise,
        'institution': a.institution,
        'lastFour': a.lastFour,
        'colorHex': a.colorHex,
        'iconName': a.iconName,
        'includeInNetWorth': a.includeInNetWorth,
        'isArchived': a.isArchived,
        'sortOrder': a.sortOrder,
        'createdAt': a.createdAt.toIso8601String(),
        'updatedAt': a.updatedAt.toIso8601String(),
      };

  AccountsCompanion _accountFromJson(Map<String, dynamic> m) =>
      AccountsCompanion.insert(
        id: m['id'] as String,
        name: m['name'] as String,
        type: m['type'] as String,
        openingBalancePaise: Value((m['openingBalancePaise'] as int?) ?? 0),
        currentBalancePaise: Value((m['currentBalancePaise'] as int?) ?? 0),
        institution: Value(m['institution'] as String?),
        lastFour: Value(m['lastFour'] as String?),
        colorHex: Value(m['colorHex'] as String?),
        iconName: Value(
          (m['iconName'] as String?) ?? 'account_balance_wallet',
        ),
        includeInNetWorth: Value((m['includeInNetWorth'] as bool?) ?? true),
        isArchived: Value((m['isArchived'] as bool?) ?? false),
        sortOrder: Value((m['sortOrder'] as int?) ?? 0),
        createdAt: DateTime.parse(m['createdAt'] as String),
        updatedAt: DateTime.parse(m['updatedAt'] as String),
      );

  Map<String, dynamic> _categoryToJson(Category c) => {
        'id': c.id,
        'name': c.name,
        'type': c.type,
        'iconName': c.iconName,
        'colorHex': c.colorHex,
        'isDefault': c.isDefault,
        'isArchived': c.isArchived,
        'sortOrder': c.sortOrder,
        'createdAt': c.createdAt.toIso8601String(),
      };

  CategoriesCompanion _categoryFromJson(Map<String, dynamic> m) =>
      CategoriesCompanion.insert(
        id: m['id'] as String,
        name: m['name'] as String,
        type: m['type'] as String,
        iconName: Value((m['iconName'] as String?) ?? 'category'),
        colorHex: Value(m['colorHex'] as String?),
        isDefault: Value((m['isDefault'] as bool?) ?? false),
        isArchived: Value((m['isArchived'] as bool?) ?? false),
        sortOrder: Value((m['sortOrder'] as int?) ?? 0),
        createdAt: DateTime.parse(m['createdAt'] as String),
      );

  Map<String, dynamic> _subCategoryToJson(SubCategory s) => {
        'id': s.id,
        'categoryId': s.categoryId,
        'name': s.name,
        'isDefault': s.isDefault,
        'isArchived': s.isArchived,
        'sortOrder': s.sortOrder,
        'createdAt': s.createdAt.toIso8601String(),
      };

  SubCategoriesCompanion _subCategoryFromJson(Map<String, dynamic> m) =>
      SubCategoriesCompanion.insert(
        id: m['id'] as String,
        categoryId: m['categoryId'] as String,
        name: m['name'] as String,
        isDefault: Value((m['isDefault'] as bool?) ?? false),
        isArchived: Value((m['isArchived'] as bool?) ?? false),
        sortOrder: Value((m['sortOrder'] as int?) ?? 0),
        createdAt: DateTime.parse(m['createdAt'] as String),
      );

  Map<String, dynamic> _transactionToJson(Transaction t) => {
        'id': t.id,
        'type': t.type,
        'amountPaise': t.amountPaise,
        'accountId': t.accountId,
        'toAccountId': t.toAccountId,
        'categoryId': t.categoryId,
        'subCategoryId': t.subCategoryId,
        'title': t.title,
        'note': t.note,
        'merchant': t.merchant,
        'paymentMethod': t.paymentMethod,
        'receiptPath': t.receiptPath,
        'occurredAt': t.occurredAt.toIso8601String(),
        'recurringRuleId': t.recurringRuleId,
        'smsQueueId': t.smsQueueId,
        'createdAt': t.createdAt.toIso8601String(),
        'updatedAt': t.updatedAt.toIso8601String(),
      };

  TransactionsCompanion _transactionFromJson(Map<String, dynamic> m) =>
      TransactionsCompanion.insert(
        id: m['id'] as String,
        type: m['type'] as String,
        amountPaise: m['amountPaise'] as int,
        accountId: m['accountId'] as String,
        toAccountId: Value(m['toAccountId'] as String?),
        categoryId: Value(m['categoryId'] as String?),
        subCategoryId: Value(m['subCategoryId'] as String?),
        title: m['title'] as String,
        note: Value(m['note'] as String?),
        merchant: Value(m['merchant'] as String?),
        paymentMethod: Value(m['paymentMethod'] as String?),
        receiptPath: Value(m['receiptPath'] as String?),
        occurredAt: DateTime.parse(m['occurredAt'] as String),
        recurringRuleId: Value(m['recurringRuleId'] as String?),
        smsQueueId: Value(m['smsQueueId'] as String?),
        createdAt: DateTime.parse(m['createdAt'] as String),
        updatedAt: DateTime.parse(m['updatedAt'] as String),
      );

  Map<String, dynamic> _tagToJson(TransactionTag tag) => {
        'id': tag.id,
        'transactionId': tag.transactionId,
        'tag': tag.tag,
      };

  TransactionTagsCompanion _tagFromJson(Map<String, dynamic> m) =>
      TransactionTagsCompanion.insert(
        id: m['id'] as String,
        transactionId: m['transactionId'] as String,
        tag: m['tag'] as String,
      );

  Map<String, dynamic> _recurringToJson(RecurringRule r) => {
        'id': r.id,
        'title': r.title,
        'type': r.type,
        'amountPaise': r.amountPaise,
        'accountId': r.accountId,
        'toAccountId': r.toAccountId,
        'categoryId': r.categoryId,
        'subCategoryId': r.subCategoryId,
        'frequency': r.frequency,
        'intervalCount': r.intervalCount,
        'nextDueAt': r.nextDueAt.toIso8601String(),
        'endAt': r.endAt?.toIso8601String(),
        'totalInstallments': r.totalInstallments,
        'completedInstallments': r.completedInstallments,
        'autoPost': r.autoPost,
        'reminderDaysBefore': r.reminderDaysBefore,
        'isActive': r.isActive,
        'note': r.note,
        'createdAt': r.createdAt.toIso8601String(),
        'updatedAt': r.updatedAt.toIso8601String(),
      };

  RecurringRulesCompanion _recurringFromJson(Map<String, dynamic> m) =>
      RecurringRulesCompanion.insert(
        id: m['id'] as String,
        title: m['title'] as String,
        type: m['type'] as String,
        amountPaise: m['amountPaise'] as int,
        accountId: m['accountId'] as String,
        toAccountId: Value(m['toAccountId'] as String?),
        categoryId: Value(m['categoryId'] as String?),
        subCategoryId: Value(m['subCategoryId'] as String?),
        frequency: m['frequency'] as String,
        intervalCount: Value((m['intervalCount'] as int?) ?? 1),
        nextDueAt: DateTime.parse(m['nextDueAt'] as String),
        endAt: Value(
          m['endAt'] != null ? DateTime.parse(m['endAt'] as String) : null,
        ),
        totalInstallments: Value(m['totalInstallments'] as int?),
        completedInstallments:
            Value((m['completedInstallments'] as int?) ?? 0),
        autoPost: Value((m['autoPost'] as bool?) ?? false),
        reminderDaysBefore: Value((m['reminderDaysBefore'] as int?) ?? 1),
        isActive: Value((m['isActive'] as bool?) ?? true),
        note: Value(m['note'] as String?),
        createdAt: DateTime.parse(m['createdAt'] as String),
        updatedAt: DateTime.parse(m['updatedAt'] as String),
      );

  Map<String, dynamic> _debtToJson(Debt d) => {
        'id': d.id,
        'personName': d.personName,
        'personPhone': d.personPhone,
        'direction': d.direction,
        'principalPaise': d.principalPaise,
        'remainingPaise': d.remainingPaise,
        'accountId': d.accountId,
        'dueAt': d.dueAt?.toIso8601String(),
        'note': d.note,
        'status': d.status,
        'createdAt': d.createdAt.toIso8601String(),
        'updatedAt': d.updatedAt.toIso8601String(),
      };

  DebtsCompanion _debtFromJson(Map<String, dynamic> m) =>
      DebtsCompanion.insert(
        id: m['id'] as String,
        personName: m['personName'] as String,
        personPhone: Value(m['personPhone'] as String?),
        direction: m['direction'] as String,
        principalPaise: m['principalPaise'] as int,
        remainingPaise: m['remainingPaise'] as int,
        accountId: Value(m['accountId'] as String?),
        dueAt: Value(
          m['dueAt'] != null ? DateTime.parse(m['dueAt'] as String) : null,
        ),
        note: Value(m['note'] as String?),
        status: Value((m['status'] as String?) ?? DebtStatuses.open),
        createdAt: DateTime.parse(m['createdAt'] as String),
        updatedAt: DateTime.parse(m['updatedAt'] as String),
      );

  Map<String, dynamic> _debtSettlementToJson(DebtSettlement ds) => {
        'id': ds.id,
        'debtId': ds.debtId,
        'amountPaise': ds.amountPaise,
        'accountId': ds.accountId,
        'transactionId': ds.transactionId,
        'settledAt': ds.settledAt.toIso8601String(),
        'note': ds.note,
        'createdAt': ds.createdAt.toIso8601String(),
      };

  DebtSettlementsCompanion _debtSettlementFromJson(Map<String, dynamic> m) =>
      DebtSettlementsCompanion.insert(
        id: m['id'] as String,
        debtId: m['debtId'] as String,
        amountPaise: m['amountPaise'] as int,
        accountId: m['accountId'] as String,
        transactionId: Value(m['transactionId'] as String?),
        settledAt: DateTime.parse(m['settledAt'] as String),
        note: Value(m['note'] as String?),
        createdAt: DateTime.parse(m['createdAt'] as String),
      );

  Map<String, dynamic> _budgetToJson(Budget b) => {
        'id': b.id,
        'categoryId': b.categoryId,
        'monthKey': b.monthKey,
        'limitPaise': b.limitPaise,
        'alertThresholdPercent': b.alertThresholdPercent,
        'createdAt': b.createdAt.toIso8601String(),
        'updatedAt': b.updatedAt.toIso8601String(),
      };

  BudgetsCompanion _budgetFromJson(Map<String, dynamic> m) =>
      BudgetsCompanion.insert(
        id: m['id'] as String,
        categoryId: m['categoryId'] as String,
        monthKey: m['monthKey'] as String,
        limitPaise: m['limitPaise'] as int,
        alertThresholdPercent:
            Value((m['alertThresholdPercent'] as int?) ?? 80),
        createdAt: DateTime.parse(m['createdAt'] as String),
        updatedAt: DateTime.parse(m['updatedAt'] as String),
      );

  Map<String, dynamic> _goalToJson(SavingsGoal g) => {
        'id': g.id,
        'name': g.name,
        'targetPaise': g.targetPaise,
        'savedPaise': g.savedPaise,
        'linkedAccountId': g.linkedAccountId,
        'targetDate': g.targetDate?.toIso8601String(),
        'iconName': g.iconName,
        'isCompleted': g.isCompleted,
        'createdAt': g.createdAt.toIso8601String(),
        'updatedAt': g.updatedAt.toIso8601String(),
      };

  SavingsGoalsCompanion _goalFromJson(Map<String, dynamic> m) =>
      SavingsGoalsCompanion.insert(
        id: m['id'] as String,
        name: m['name'] as String,
        targetPaise: m['targetPaise'] as int,
        savedPaise: Value((m['savedPaise'] as int?) ?? 0),
        linkedAccountId: Value(m['linkedAccountId'] as String?),
        targetDate: Value(
          m['targetDate'] != null
              ? DateTime.parse(m['targetDate'] as String)
              : null,
        ),
        iconName: Value((m['iconName'] as String?) ?? 'savings'),
        isCompleted: Value((m['isCompleted'] as bool?) ?? false),
        createdAt: DateTime.parse(m['createdAt'] as String),
        updatedAt: DateTime.parse(m['updatedAt'] as String),
      );

  Map<String, dynamic> _goalContributionToJson(GoalContribution gc) => {
        'id': gc.id,
        'goalId': gc.goalId,
        'amountPaise': gc.amountPaise,
        'accountId': gc.accountId,
        'transactionId': gc.transactionId,
        'contributedAt': gc.contributedAt.toIso8601String(),
        'note': gc.note,
        'createdAt': gc.createdAt.toIso8601String(),
      };

  GoalContributionsCompanion _goalContributionFromJson(
    Map<String, dynamic> m,
  ) =>
      GoalContributionsCompanion.insert(
        id: m['id'] as String,
        goalId: m['goalId'] as String,
        amountPaise: m['amountPaise'] as int,
        accountId: m['accountId'] as String,
        transactionId: Value(m['transactionId'] as String?),
        contributedAt: DateTime.parse(m['contributedAt'] as String),
        note: Value(m['note'] as String?),
        createdAt: DateTime.parse(m['createdAt'] as String),
      );

  Map<String, dynamic> _smsToJson(SmsQueueData s) => {
        'id': s.id,
        'sender': s.sender,
        'rawBody': s.rawBody,
        'receivedAt': s.receivedAt.toIso8601String(),
        'parsedType': s.parsedType,
        'parsedAmountPaise': s.parsedAmountPaise,
        'parsedMerchant': s.parsedMerchant,
        'parsedAccountLastFour': s.parsedAccountLastFour,
        'suggestedAccountId': s.suggestedAccountId,
        'suggestedCategoryId': s.suggestedCategoryId,
        'subCategoryId': s.subCategoryId,
        'status': s.status,
        'transactionId': s.transactionId,
        'smsHash': s.smsHash,
        'createdAt': s.createdAt.toIso8601String(),
      };

  SmsQueueCompanion _smsFromJson(Map<String, dynamic> m) =>
      SmsQueueCompanion.insert(
        id: m['id'] as String,
        sender: m['sender'] as String,
        rawBody: m['rawBody'] as String,
        receivedAt: DateTime.parse(m['receivedAt'] as String),
        parsedType: m['parsedType'] as String,
        parsedAmountPaise: m['parsedAmountPaise'] as int,
        parsedMerchant: Value(m['parsedMerchant'] as String?),
        parsedAccountLastFour: Value(m['parsedAccountLastFour'] as String?),
        suggestedAccountId: Value(m['suggestedAccountId'] as String?),
        suggestedCategoryId: Value(m['suggestedCategoryId'] as String?),
        subCategoryId: Value(m['subCategoryId'] as String?),
        status: Value((m['status'] as String?) ?? SmsStatuses.pending),
        transactionId: Value(m['transactionId'] as String?),
        smsHash: m['smsHash'] as String,
        createdAt: DateTime.parse(m['createdAt'] as String),
      );

  AppSettingsCompanion _settingsFromJson(Map<String, dynamic> m) =>
      AppSettingsCompanion.insert(
        id: Value((m['id'] as int?) ?? 1),
        themeMode: Value((m['themeMode'] as String?) ?? 'system'),
        currencyCode: Value((m['currencyCode'] as String?) ?? 'INR'),
        defaultAccountId: Value(m['defaultAccountId'] as String?),
        pinEnabled: const Value(false),
        biometricEnabled: const Value(false),
        autoLockSeconds: Value((m['autoLockSeconds'] as int?) ?? 0),
        screenshotProtection:
            Value((m['screenshotProtection'] as bool?) ?? false),
        smsAutoDetectEnabled:
            Value((m['smsAutoDetectEnabled'] as bool?) ?? true),
        budgetAlertsEnabled:
            Value((m['budgetAlertsEnabled'] as bool?) ?? true),
        recurringRemindersEnabled:
            Value((m['recurringRemindersEnabled'] as bool?) ?? true),
        updatedAt: DateTime.parse(m['updatedAt'] as String),
      );
}

final backupExportServiceProvider = Provider<BackupExportService>((ref) {
  return BackupExportService(ref.watch(appDatabaseProvider));
});
