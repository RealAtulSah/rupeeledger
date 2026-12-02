import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:rupeeledger/core/database/app_database.dart';
import 'package:rupeeledger/core/theme/app_theme.dart';
import 'package:rupeeledger/core/theme/rupee_colors.dart';
import 'package:rupeeledger/core/utils/currency_formatter.dart';
import 'package:rupeeledger/core/utils/date_helpers.dart';
import 'package:rupeeledger/features/transactions/domain/receipt_ocr_parser.dart';
import 'package:rupeeledger/features/transactions/presentation/transaction_widgets.dart';

/// User selection returned by [showReceiptOcrPreviewSheet].
@immutable
class ReceiptOcrPreviewSelection {
  const ReceiptOcrPreviewSelection({
    required this.applyExtractedFields,
    this.amountPaise,
    this.title,
    this.merchant,
    this.occurredAt,
    this.categoryId,
  });

  final bool applyExtractedFields;
  final int? amountPaise;
  final String? title;
  final String? merchant;
  final DateTime? occurredAt;
  final String? categoryId;
}

/// Shows a flat minimalist bottom sheet previewing extracted receipt fields
/// and letting the user edit & apply them, attach the photo only, or cancel.
Future<ReceiptOcrPreviewSelection?> showReceiptOcrPreviewSheet({
  required BuildContext context,
  required String imagePath,
  required ReceiptOcrResult ocrResult,
  required List<Category> expenseCategories,
}) {
  return showModalBottomSheet<ReceiptOcrPreviewSelection>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) => _ReceiptOcrPreviewSheet(
      imagePath: imagePath,
      ocrResult: ocrResult,
      expenseCategories: expenseCategories,
    ),
  );
}

class _ReceiptOcrPreviewSheet extends StatefulWidget {
  const _ReceiptOcrPreviewSheet({
    required this.imagePath,
    required this.ocrResult,
    required this.expenseCategories,
  });

  final String imagePath;
  final ReceiptOcrResult ocrResult;
  final List<Category> expenseCategories;

  @override
  State<_ReceiptOcrPreviewSheet> createState() =>
      _ReceiptOcrPreviewSheetState();
}

class _ReceiptOcrPreviewSheetState extends State<_ReceiptOcrPreviewSheet> {
  late final TextEditingController _amountController;
  late final TextEditingController _merchantController;
  DateTime? _selectedDate;
  String? _selectedCategoryId;
  bool _showRawText = false;

  @override
  void initState() {
    super.initState();
    final paise = widget.ocrResult.amountPaise;
    _amountController = TextEditingController(
      text: paise != null && paise > 0 ? (paise / 100.0).toStringAsFixed(2) : '',
    );
    _merchantController = TextEditingController(
      text: widget.ocrResult.merchant ?? '',
    );
    _selectedDate = widget.ocrResult.occurredAt;

    final suggested = widget.ocrResult.suggestedCategoryId;
    if (suggested != null &&
        widget.expenseCategories.any((c) => c.id == suggested)) {
      _selectedCategoryId = suggested;
    }
  }

  @override
  void dispose() {
    _amountController.dispose();
    _merchantController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final initial = _selectedDate ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked == null || !mounted) return;
    setState(() => _selectedDate = picked);
  }

  void _applyExtracted() {
    final parsedPaise = CurrencyFormatter.parseRupeesToPaise(
      _amountController.text,
    );
    final amountPaise =
        parsedPaise != null && parsedPaise > 0 ? parsedPaise : null;
    final merchantText = _merchantController.text.trim();

    Navigator.of(context).pop(
      ReceiptOcrPreviewSelection(
        applyExtractedFields: true,
        amountPaise: amountPaise,
        title: merchantText.isEmpty ? null : merchantText,
        merchant: merchantText.isEmpty ? null : merchantText,
        occurredAt: _selectedDate,
        categoryId: _selectedCategoryId,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;
    final textTheme = Theme.of(context).textTheme;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final file = File(widget.imagePath);
    final hasFile = file.existsSync();
    final rawText = widget.ocrResult.rawText.trim();

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + bottomInset),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Receipt Scan Preview', style: textTheme.titleLarge),
                        const SizedBox(height: 2),
                        Text(
                          '100% on-device OCR · Review & edit before applying',
                          style: textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cancel',
                    onPressed: () => Navigator.of(context).pop(null),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colors.background,
                  borderRadius: BorderRadius.circular(AppTheme.cardRadius),
                  border: Border.all(color: colors.border),
                ),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: hasFile
                          ? () {
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => ReceiptViewerScreen(
                                    imagePath: widget.imagePath,
                                  ),
                                ),
                              );
                            }
                          : null,
                      child: Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: colors.border),
                          color: colors.surface,
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: hasFile
                            ? Image.file(file, fit: BoxFit.cover)
                            : Icon(
                                Icons.broken_image_outlined,
                                color: colors.textSecondary,
                              ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Receipt Photo', style: textTheme.titleSmall),
                          const SizedBox(height: 2),
                          Text(
                            hasFile
                                ? 'Tap thumbnail for full-screen zoom'
                                : 'Receipt image unavailable',
                            style: textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _amountController,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                ],
                style: CurrencyFormatter.tabularFigures(
                  textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                decoration: const InputDecoration(
                  labelText: 'Amount (₹)',
                  prefixText: '₹ ',
                  hintText: '0.00',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _merchantController,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Merchant / Title',
                  hintText: 'e.g. Swiggy, DMart, Apollo Pharmacy',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _pickDate,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 48),
                        alignment: Alignment.centerLeft,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      icon: const Icon(Icons.calendar_today_outlined, size: 17),
                      label: Text(
                        _selectedDate != null
                            ? DateHelpers.formatFullDate(_selectedDate!)
                            : 'Select Date',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<String?>(
                      initialValue: _selectedCategoryId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Category',
                        isDense: true,
                      ),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('None'),
                        ),
                        for (final cat in widget.expenseCategories)
                          DropdownMenuItem<String?>(
                            value: cat.id,
                            child: Text(
                              cat.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (val) =>
                          setState(() => _selectedCategoryId = val),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              InkWell(
                onTap: () => setState(() => _showRawText = !_showRawText),
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Icon(
                        _showRawText
                            ? Icons.keyboard_arrow_up
                            : Icons.keyboard_arrow_down,
                        size: 18,
                        color: colors.textSecondary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        _showRawText
                            ? 'Hide Detected Raw Text'
                            : 'Detected Raw Text',
                        style: textTheme.labelMedium,
                      ),
                    ],
                  ),
                ),
              ),
              if (_showRawText) ...[
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  constraints: const BoxConstraints(maxHeight: 140),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colors.background,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: colors.border),
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      rawText.isEmpty ? 'No text detected on receipt.' : rawText,
                      style: textTheme.bodySmall?.copyWith(height: 1.4),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _applyExtracted,
                child: const Text('Apply to Expense'),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(
                        const ReceiptOcrPreviewSelection(
                          applyExtractedFields: false,
                        ),
                      ),
                      child: const Text('Photo Only'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextButton(
                      onPressed: () => Navigator.of(context).pop(null),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, 48),
                      ),
                      child: const Text('Cancel'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
