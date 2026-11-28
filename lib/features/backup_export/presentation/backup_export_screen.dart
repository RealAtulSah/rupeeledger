import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:rupeeledger/core/database/app_database.dart';
import 'package:rupeeledger/core/database/database_provider.dart';
import 'package:rupeeledger/core/theme/app_theme.dart';
import 'package:rupeeledger/core/theme/rupee_colors.dart';
import 'package:rupeeledger/core/utils/date_helpers.dart';
import 'package:rupeeledger/core/widgets/widgets.dart';
import 'package:rupeeledger/features/backup_export/data/backup_export_service.dart';

enum _ExportRangePreset {
  thisMonth('This Month'),
  lastMonth('Last Month'),
  last90Days('Last 90 Days'),
  allTime('All Time'),
  custom('Custom');

  const _ExportRangePreset(this.label);
  final String label;
}

/// Backup & Export screen for JSON full backup/restore, CSV ledger export,
/// and flat PDF financial statement preview/export.
class BackupExportScreen extends ConsumerStatefulWidget {
  const BackupExportScreen({super.key});

  @override
  ConsumerState<BackupExportScreen> createState() => _BackupExportScreenState();
}

class _BackupExportScreenState extends ConsumerState<BackupExportScreen> {
  _ExportRangePreset _rangePreset = _ExportRangePreset.thisMonth;
  DateTimeRange? _customRange;
  String? _selectedAccountId;
  bool _isBusy = false;

  (DateTime?, DateTime?) _resolveDateRange() {
    final now = DateTime.now();
    switch (_rangePreset) {
      case _ExportRangePreset.thisMonth:
        return (DateHelpers.startOfMonth(now), DateHelpers.endOfMonth(now));
      case _ExportRangePreset.lastMonth:
        final prev = DateTime(now.year, now.month - 1, 1);
        return (DateHelpers.startOfMonth(prev), DateHelpers.endOfMonth(prev));
      case _ExportRangePreset.last90Days:
        return (now.subtract(const Duration(days: 90)), now);
      case _ExportRangePreset.allTime:
        return (null, null);
      case _ExportRangePreset.custom:
        return (_customRange?.start, _customRange?.end);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;
    final textTheme = Theme.of(context).textTheme;
    final accounts = ref.watch(accountsProvider).value ?? const <Account>[];
    final (startDate, endDate) = _resolveDateRange();

    return Scaffold(
      appBar: AppBar(title: const Text('Backup & Export')),
      body: ListView(
        padding: AppTheme.pagePadding,
        children: [
          // 1. JSON Full Backup & Restore
          FlatCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.data_object,
                      size: 20,
                      color: colors.textPrimary,
                    ),
                    const SizedBox(width: 8),
                    Text('Full JSON Backup', style: textTheme.titleMedium),
                    const Spacer(),
                    const SemanticBadge(
                      label: 'Offline',
                      tone: SemanticTone.neutral,
                      compact: true,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Exports all accounts, transactions, recurring bills, debts, budgets, goals, and SMS queue. PIN secrets are never exported.',
                  style: textTheme.bodySmall,
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _isBusy ? null : _exportJson,
                        icon: const Icon(Icons.upload_file_outlined, size: 18),
                        label: const Text('Export JSON'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _isBusy ? null : _confirmAndImportJson,
                        icon: const Icon(Icons.restore_outlined, size: 18),
                        label: const Text('Restore JSON'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Filter card shared by CSV & PDF exports
          FlatCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Export Filters (CSV & PDF)', style: textTheme.titleMedium),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final preset in _ExportRangePreset.values)
                      ChoiceChip(
                        label: Text(preset.label),
                        selected: _rangePreset == preset,
                        onSelected: (_) async {
                          if (preset == _ExportRangePreset.custom) {
                            await _pickCustomRange();
                          } else {
                            setState(() => _rangePreset = preset);
                          }
                        },
                      ),
                  ],
                ),
                if (startDate != null || endDate != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Range: ${startDate != null ? DateFormat('d MMM yyyy').format(startDate) : 'Start'} – ${endDate != null ? DateFormat('d MMM yyyy').format(endDate) : 'Today'}',
                    style: textTheme.bodySmall,
                  ),
                ],
                const SizedBox(height: 12),
                DropdownButtonFormField<String?>(
                  initialValue: _selectedAccountId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Account Scope',
                    isDense: true,
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('All Accounts'),
                    ),
                    for (final acc in accounts)
                      DropdownMenuItem<String?>(
                        value: acc.id,
                        child: Text(acc.name),
                      ),
                  ],
                  onChanged: (val) => setState(() => _selectedAccountId = val),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // 2. CSV Ledger Export
          FlatCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.table_chart_outlined,
                      size: 20,
                      color: colors.textPrimary,
                    ),
                    const SizedBox(width: 8),
                    Text('CSV Ledger Export', style: textTheme.titleMedium),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Spreadsheet-ready ledger with date, type, category, account, INR amount, tags, and notes.',
                  style: textTheme.bodySmall,
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _isBusy ? null : _exportCsv,
                    icon: const Icon(Icons.download_outlined, size: 18),
                    label: const Text('Export & Share CSV'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // 3. PDF Financial Statement
          FlatCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.picture_as_pdf_outlined,
                      size: 20,
                      color: colors.textPrimary,
                    ),
                    const SizedBox(width: 8),
                    Text('PDF Financial Statement', style: textTheme.titleMedium),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Clean flat statement with net worth summary, account balances, category breakdown, and transaction ledger.',
                  style: textTheme.bodySmall,
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _isBusy ? null : _previewPdf,
                        icon: const Icon(Icons.visibility_outlined, size: 18),
                        label: const Text('Preview PDF'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _isBusy ? null : _exportAndSharePdf,
                        icon: const Icon(Icons.share_outlined, size: 18),
                        label: const Text('Export PDF'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pickCustomRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2015),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange: _customRange ??
          DateTimeRange(
            start: DateHelpers.startOfMonth(now),
            end: now,
          ),
    );
    if (picked != null && mounted) {
      setState(() {
        _customRange = picked;
        _rangePreset = _ExportRangePreset.custom;
      });
    }
  }

  Future<void> _exportJson() async {
    setState(() => _isBusy = true);
    try {
      final service = ref.read(backupExportServiceProvider);
      final file = await service.exportJsonBackup();
      await service.shareFile(
        file,
        subject: 'RupeeLedger Backup',
        text: 'RupeeLedger offline JSON backup',
      );
      if (mounted) _showSnack('Backup saved to ${file.path}');
    } catch (e) {
      if (mounted) _showSnack('Backup failed: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _confirmAndImportJson() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Restore JSON Backup?'),
        content: const Text(
          'Restoring in replace mode will overwrite your current local accounts, transactions, budgets, goals, and debts with the selected backup file.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Choose Backup File'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _isBusy = true);
    try {
      final summary = await ref
          .read(backupExportServiceProvider)
          .pickAndImportJsonBackup(replaceExisting: true);
      if (summary != null && mounted) {
        _showSnack(
          'Restored ${summary.transactionsCount} transactions across ${summary.accountsCount} accounts.',
        );
      }
    } catch (e) {
      if (mounted) _showSnack('Restore failed: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _exportCsv() async {
    final (startDate, endDate) = _resolveDateRange();
    setState(() => _isBusy = true);
    try {
      final service = ref.read(backupExportServiceProvider);
      final file = await service.exportCsv(
        startDate: startDate,
        endDate: endDate,
        accountId: _selectedAccountId,
      );
      await service.shareFile(
        file,
        subject: 'RupeeLedger CSV Export',
        text: 'RupeeLedger transactions CSV export',
      );
      if (mounted) _showSnack('CSV exported to ${file.path}');
    } catch (e) {
      if (mounted) _showSnack('CSV export failed: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _previewPdf() async {
    final (startDate, endDate) = _resolveDateRange();
    setState(() => _isBusy = true);
    try {
      await ref.read(backupExportServiceProvider).previewPdfReport(
            startDate: startDate,
            endDate: endDate,
            accountId: _selectedAccountId,
          );
    } catch (e) {
      if (mounted) _showSnack('PDF preview failed: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _exportAndSharePdf() async {
    final (startDate, endDate) = _resolveDateRange();
    setState(() => _isBusy = true);
    try {
      final service = ref.read(backupExportServiceProvider);
      final file = await service.exportPdfReport(
        startDate: startDate,
        endDate: endDate,
        accountId: _selectedAccountId,
      );
      await service.shareFile(
        file,
        subject: 'RupeeLedger Financial Statement',
        text: 'RupeeLedger PDF financial statement',
      );
      if (mounted) _showSnack('PDF saved to ${file.path}');
    } catch (e) {
      if (mounted) _showSnack('PDF export failed: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}
