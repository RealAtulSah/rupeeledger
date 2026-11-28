import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:rupeeledger/core/database/app_database.dart';
import 'package:rupeeledger/core/database/database_provider.dart';
import 'package:rupeeledger/core/database/tables.dart';
import 'package:rupeeledger/core/theme/app_theme.dart';
import 'package:rupeeledger/core/theme/rupee_colors.dart';
import 'package:rupeeledger/core/utils/currency_formatter.dart';
import 'package:rupeeledger/core/utils/date_helpers.dart';
import 'package:rupeeledger/core/widgets/widgets.dart';
import 'package:rupeeledger/features/categories/presentation/category_icons.dart';
import 'package:rupeeledger/features/transactions/data/transactions_providers.dart';
import 'package:rupeeledger/features/transactions/presentation/transaction_widgets.dart';
import 'package:uuid/uuid.dart';

/// Fast add/edit screen for Income, Expense, and Transfer transactions.
class QuickAddScreen extends ConsumerStatefulWidget {
  const QuickAddScreen({
    super.key,
    this.initialType,
    this.transactionId,
    this.initialAccountId,
  });

  final String? initialType;
  final String? transactionId;
  final String? initialAccountId;

  @override
  ConsumerState<QuickAddScreen> createState() => _QuickAddScreenState();
}

class _QuickAddScreenState extends ConsumerState<QuickAddScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _titleController = TextEditingController();
  final _merchantController = TextEditingController();
  final _noteController = TextEditingController();
  final _tagController = TextEditingController();

  late String _type;
  String? _accountId;
  String? _toAccountId;
  String? _categoryId;
  String? _paymentMethod;
  DateTime _occurredAt = DateTime.now();
  final List<String> _tags = [];
  String? _receiptPath;

  bool _initialized = false;
  bool _loadingExisting = false;
  bool _saving = false;

  static const _paymentMethods = ['upi', 'card', 'cash', 'netbanking', 'wallet'];

  bool get _isEditing =>
      widget.transactionId != null && widget.transactionId!.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _type = _normalizeType(widget.initialType);
    _accountId = widget.initialAccountId;
    if (_isEditing) {
      _loadingExisting = true;
      _loadExistingTransaction();
    } else {
      _initialized = true;
    }
  }

  String _normalizeType(String? raw) {
    if (raw == TransactionTypes.income ||
        raw == TransactionTypes.expense ||
        raw == TransactionTypes.transfer) {
      return raw!;
    }
    return TransactionTypes.expense;
  }

  Future<void> _loadExistingTransaction() async {
    final bundled = await ref.read(
      transactionWithTagsProvider(widget.transactionId!).future,
    );
    if (!mounted) return;
    if (bundled != null) {
      final tx = bundled.transaction;
      _type = tx.type;
      _amountController.text = formatPaiseForInput(tx.amountPaise);
      _titleController.text = tx.title;
      _merchantController.text = tx.merchant ?? '';
      _noteController.text = tx.note ?? '';
      _accountId = tx.accountId;
      _toAccountId = tx.toAccountId;
      _categoryId = tx.categoryId;
      _paymentMethod = tx.paymentMethod;
      _occurredAt = tx.occurredAt;
      _receiptPath = tx.receiptPath;
      _tags
        ..clear()
        ..addAll(bundled.tags);
    }
    setState(() {
      _loadingExisting = false;
      _initialized = true;
    });
  }

  @override
  void dispose() {
    _amountController.dispose();
    _titleController.dispose();
    _merchantController.dispose();
    _noteController.dispose();
    _tagController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;
    final accountsAsync = ref.watch(accountsProvider);
    final categoriesAsync = ref.watch(categoriesProvider);
    final settingsAsync = ref.watch(appSettingsProvider);
    final existingTags =
        ref.watch(allTransactionTagsProvider).value ?? const <String>[];

    final accounts = accountsAsync.value ?? const <Account>[];
    final categories = categoriesAsync.value ?? const <Category>[];
    final defaultAccountId = settingsAsync.value?.defaultAccountId;

    // Resolve sensible initial account & category selections once data arrives.
    if (_initialized && accounts.isNotEmpty) {
      if (_accountId == null || !accounts.any((a) => a.id == _accountId)) {
        _accountId = accounts.any((a) => a.id == defaultAccountId)
            ? defaultAccountId
            : accounts.first.id;
      }
      if (_type == TransactionTypes.transfer) {
        if (_toAccountId == null ||
            _toAccountId == _accountId ||
            !accounts.any((a) => a.id == _toAccountId)) {
          final other = accounts.where((a) => a.id != _accountId).toList();
          _toAccountId = other.isNotEmpty ? other.first.id : null;
        }
      }
    }

    final typeCategories = categories
        .where((c) => c.type == _type)
        .toList(growable: false);
    if (_type != TransactionTypes.transfer &&
        _categoryId != null &&
        !typeCategories.any((c) => c.id == _categoryId)) {
      _categoryId = null;
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'Edit Transaction' : 'Quick Add'),
        actions: [
          if (_isEditing)
            IconButton(
              tooltip: 'Delete transaction',
              onPressed: _saving ? null : _confirmDelete,
              icon: Icon(Icons.delete_outline, color: colors.expense),
            ),
        ],
      ),
      body: _loadingExisting || accountsAsync.isLoading
          ? const Center(child: CircularProgressIndicator())
          : accounts.isEmpty
              ? const Padding(
                  padding: AppTheme.pagePadding,
                  child: EmptyStateCard(
                    icon: Icons.account_balance_wallet_outlined,
                    title: 'No accounts available',
                    subtitle: 'Create an account first before adding entries.',
                  ),
                )
              : Form(
                  key: _formKey,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(
                      AppTheme.pageHorizontalPadding,
                      8,
                      AppTheme.pageHorizontalPadding,
                      32,
                    ),
                    children: [
                      _TypeSelector(
                        selected: _type,
                        onChanged: (next) {
                          setState(() {
                            _type = next;
                            if (_type == TransactionTypes.transfer) {
                              _categoryId = null;
                              final other =
                                  accounts.where((a) => a.id != _accountId).toList();
                              _toAccountId =
                                  other.isNotEmpty ? other.first.id : null;
                            }
                          });
                        },
                      ),
                      const SizedBox(height: 16),
                      FlatCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Amount',
                              style: Theme.of(context).textTheme.labelMedium,
                            ),
                            const SizedBox(height: 6),
                            TextFormField(
                              controller: _amountController,
                              autofocus: !_isEditing,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(
                                  RegExp(r'[0-9.,]'),
                                ),
                              ],
                              style: CurrencyFormatter.tabularFigures(
                                Theme.of(context).textTheme.headlineSmall?.copyWith(
                                      fontSize: 28,
                                      fontWeight: FontWeight.w700,
                                    ),
                              ),
                              decoration: const InputDecoration(
                                prefixText: '₹ ',
                                hintText: '0.00',
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                filled: false,
                                contentPadding: EdgeInsets.zero,
                              ),
                              validator: (v) {
                                final paise =
                                    parseRupeesToPaiseStrict(v ?? '');
                                if (paise == null || paise <= 0) {
                                  return 'Enter an amount greater than ₹0';
                                }
                                return null;
                              },
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      DropdownButtonFormField<String>(
                        initialValue: _accountId,
                        decoration: InputDecoration(
                          labelText: _type == TransactionTypes.transfer
                              ? 'From Account'
                              : 'Account',
                        ),
                        items: [
                          for (final acc in accounts)
                            DropdownMenuItem(
                              value: acc.id,
                              child: Text(acc.name),
                            ),
                        ],
                        onChanged: (value) {
                          if (value == null) return;
                          setState(() {
                            _accountId = value;
                            if (_toAccountId == value) {
                              final other = accounts
                                  .where((a) => a.id != value)
                                  .toList();
                              _toAccountId =
                                  other.isNotEmpty ? other.first.id : null;
                            }
                          });
                        },
                      ),
                      if (_type == TransactionTypes.transfer) ...[
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String>(
                          initialValue: _toAccountId,
                          decoration: const InputDecoration(
                            labelText: 'To Account',
                          ),
                          items: [
                            for (final acc in accounts.where((a) => a.id != _accountId))
                              DropdownMenuItem(
                                value: acc.id,
                                child: Text(acc.name),
                              ),
                          ],
                          validator: (v) {
                            if (_type != TransactionTypes.transfer) return null;
                            if (v == null || v.isEmpty) {
                              return 'Add a second account to transfer funds';
                            }
                            if (v == _accountId) {
                              return 'Destination must differ from source';
                            }
                            return null;
                          },
                          onChanged: (value) =>
                              setState(() => _toAccountId = value),
                        ),
                      ],
                      if (_type != TransactionTypes.transfer) ...[
                        const SizedBox(height: 16),
                        Text(
                          'Category',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final cat in typeCategories)
                              ChoiceChip(
                                avatar: Icon(
                                  AppIconRegistry.resolve(cat.iconName),
                                  size: 16,
                                  color: _categoryId == cat.id
                                      ? colors.textPrimary
                                      : colors.textSecondary,
                                ),
                                label: Text(cat.name),
                                selected: _categoryId == cat.id,
                                onSelected: (selected) {
                                  setState(() {
                                    _categoryId = selected ? cat.id : null;
                                  });
                                },
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _titleController,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: InputDecoration(
                          labelText: 'Title',
                          hintText: _type == TransactionTypes.transfer
                              ? 'e.g. Credit Card Bill / Self Transfer'
                              : 'e.g. Lunch, Metro, Salary (optional)',
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (_type != TransactionTypes.transfer) ...[
                        TextFormField(
                          controller: _merchantController,
                          textCapitalization: TextCapitalization.words,
                          decoration: const InputDecoration(
                            labelText: 'Merchant / Payee (optional)',
                            hintText: 'e.g. Swiggy, DMart, Airtel',
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      Text(
                        'Payment Method',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final method in _paymentMethods)
                            ChoiceChip(
                              label: Text(_formatPaymentMethod(method)),
                              selected: _paymentMethod == method,
                              onSelected: (selected) {
                                setState(() {
                                  _paymentMethod = selected ? method : null;
                                });
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _pickDate,
                              icon: const Icon(Icons.calendar_today_outlined, size: 18),
                              label: Text(DateHelpers.formatFullDate(_occurredAt)),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _pickTime,
                              icon: const Icon(Icons.access_time_outlined, size: 18),
                              label: Text(DateHelpers.formatTime(_occurredAt)),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _noteController,
                        maxLines: 2,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: const InputDecoration(
                          labelText: 'Note (optional)',
                          hintText: 'Add context or bill reference...',
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text('Tags', style: Theme.of(context).textTheme.titleSmall),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _tagController,
                              decoration: const InputDecoration(
                                hintText: 'Add tag (e.g. reimbursable)',
                              ),
                              onSubmitted: (_) => _addTagFromInput(),
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton(
                            onPressed: _addTagFromInput,
                            child: const Text('Add'),
                          ),
                        ],
                      ),
                      if (_tags.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            for (final tag in _tags)
                              InputChip(
                                label: Text('#$tag'),
                                onDeleted: () =>
                                    setState(() => _tags.remove(tag)),
                              ),
                          ],
                        ),
                      ],
                      if (existingTags.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final suggested in existingTags
                                .where((t) => !_tags.contains(t))
                                .take(8))
                              ActionChip(
                                label: Text('+$suggested'),
                                onPressed: () {
                                  setState(() {
                                    if (!_tags.contains(suggested)) {
                                      _tags.add(suggested);
                                    }
                                  });
                                },
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 16),
                      Text(
                        'Receipt Photo',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 8),
                      _buildReceiptSection(colors),
                      const SizedBox(height: 24),
                      FilledButton(
                        onPressed: _saving ? null : _save,
                        child: Text(
                          _saving
                              ? 'Saving...'
                              : (_isEditing
                                  ? 'Update Transaction'
                                  : 'Save Transaction'),
                        ),
                      ),
                    ],
                  ),
                ),
    );
  }

  Widget _buildReceiptSection(RupeeColors colors) {
    if (_receiptPath != null && _receiptPath!.isNotEmpty) {
      final file = File(_receiptPath!);
      return FlatCard(
        padding: const EdgeInsets.all(10),
        child: Row(
          children: [
            GestureDetector(
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ReceiptViewerScreen(imagePath: _receiptPath!),
                  ),
                );
              },
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: file.existsSync()
                    ? Image.file(
                        file,
                        width: 64,
                        height: 64,
                        fit: BoxFit.cover,
                      )
                    : Container(
                        width: 64,
                        height: 64,
                        color: colors.background,
                        child: Icon(
                          Icons.broken_image_outlined,
                          color: colors.textSecondary,
                        ),
                      ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Receipt attached',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Tap thumbnail to view full screen',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Remove receipt',
              onPressed: () => setState(() => _receiptPath = null),
              icon: Icon(Icons.close, color: colors.expense),
            ),
          ],
        ),
      );
    }

    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => _pickReceipt(ImageSource.camera),
            icon: const Icon(Icons.camera_alt_outlined, size: 18),
            label: const Text('Camera'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => _pickReceipt(ImageSource.gallery),
            icon: const Icon(Icons.photo_library_outlined, size: 18),
            label: const Text('Gallery'),
          ),
        ),
      ],
    );
  }

  Future<void> _pickReceipt(ImageSource source) async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: source,
        imageQuality: 85,
        maxWidth: 1600,
      );
      if (picked == null) return;

      final docsDir = await getApplicationDocumentsDirectory();
      final receiptsDir = Directory(p.join(docsDir.path, 'receipts'));
      if (!await receiptsDir.exists()) {
        await receiptsDir.create(recursive: true);
      }

      final ext = p.extension(picked.path).isEmpty ? '.jpg' : p.extension(picked.path);
      final targetPath = p.join(receiptsDir.path, '${const Uuid().v4()}$ext');
      await File(picked.path).copy(targetPath);

      if (!mounted) return;
      setState(() => _receiptPath = targetPath);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not attach receipt: $e')),
      );
    }
  }

  void _addTagFromInput() {
    final normalized = _tagController.text.trim().replaceAll('#', '');
    if (normalized.isEmpty) return;
    if (!_tags.contains(normalized)) {
      setState(() => _tags.add(normalized));
    }
    _tagController.clear();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _occurredAt,
      firstDate: DateTime(2010),
      lastDate: DateTime.now().add(const Duration(days: 365 * 5)),
    );
    if (picked == null) return;
    setState(() {
      _occurredAt = DateTime(
        picked.year,
        picked.month,
        picked.day,
        _occurredAt.hour,
        _occurredAt.minute,
      );
    });
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_occurredAt),
    );
    if (picked == null) return;
    setState(() {
      _occurredAt = DateTime(
        _occurredAt.year,
        _occurredAt.month,
        _occurredAt.day,
        picked.hour,
        picked.minute,
      );
    });
  }

  String _resolveDefaultTitle() {
    final typed = _titleController.text.trim();
    if (typed.isNotEmpty) return typed;
    final merchant = _merchantController.text.trim();
    if (merchant.isNotEmpty) return merchant;
    if (_categoryId != null) {
      final cats = ref.read(categoriesProvider).value ?? const <Category>[];
      final match = cats.where((c) => c.id == _categoryId).firstOrNull;
      if (match != null) return match.name;
    }
    switch (_type) {
      case TransactionTypes.income:
        return 'Income';
      case TransactionTypes.transfer:
        return 'Transfer';
      default:
        return 'Expense';
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_accountId == null) return;

    final amountPaise = parseRupeesToPaiseStrict(_amountController.text);
    if (amountPaise == null || amountPaise <= 0) return;

    final title = _resolveDefaultTitle();
    final merchant = _merchantController.text.trim();
    final note = _noteController.text.trim();

    setState(() => _saving = true);
    try {
      final ledger = ref.read(ledgerServiceProvider);
      if (_isEditing) {
        await ledger.updateTransaction(
          transactionId: widget.transactionId!,
          type: _type,
          amountPaise: amountPaise,
          accountId: _accountId!,
          toAccountId: _type == TransactionTypes.transfer ? _toAccountId : null,
          categoryId: _type == TransactionTypes.transfer ? null : _categoryId,
          title: title,
          note: note.isEmpty ? null : note,
          merchant:
              _type == TransactionTypes.transfer || merchant.isEmpty ? null : merchant,
          paymentMethod: _paymentMethod,
          receiptPath: _receiptPath,
          occurredAt: _occurredAt,
          tags: _tags,
        );
      } else {
        await ledger.createTransaction(
          type: _type,
          amountPaise: amountPaise,
          accountId: _accountId!,
          toAccountId: _type == TransactionTypes.transfer ? _toAccountId : null,
          categoryId: _type == TransactionTypes.transfer ? null : _categoryId,
          title: title,
          note: note.isEmpty ? null : note,
          merchant:
              _type == TransactionTypes.transfer || merchant.isEmpty ? null : merchant,
          paymentMethod: _paymentMethod,
          receiptPath: _receiptPath,
          occurredAt: _occurredAt,
          tags: _tags,
        );
      }

      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not save transaction: $e')),
      );
      setState(() => _saving = false);
    }
  }

  Future<void> _confirmDelete() async {
    final colors = context.rupeeColors;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete Transaction?'),
        content: const Text(
          'This removes the transaction and restores the affected account balance.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colors.expense,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(ledgerServiceProvider).deleteTransaction(widget.transactionId!);
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  String _formatPaymentMethod(String method) {
    switch (method) {
      case 'upi':
        return 'UPI';
      case 'card':
        return 'Card';
      case 'cash':
        return 'Cash';
      case 'netbanking':
        return 'NetBanking';
      case 'wallet':
        return 'Wallet';
      default:
        return method;
    }
  }
}

class _TypeSelector extends StatelessWidget {
  const _TypeSelector({
    required this.selected,
    required this.onChanged,
  });

  final String selected;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;

    return Row(
      children: [
        Expanded(
          child: _TypeOption(
            label: 'Expense',
            isSelected: selected == TransactionTypes.expense,
            activeColor: colors.expense,
            activeBg: colors.expenseBg,
            onTap: () => onChanged(TransactionTypes.expense),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _TypeOption(
            label: 'Income',
            isSelected: selected == TransactionTypes.income,
            activeColor: colors.income,
            activeBg: colors.incomeBg,
            onTap: () => onChanged(TransactionTypes.income),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _TypeOption(
            label: 'Transfer',
            isSelected: selected == TransactionTypes.transfer,
            activeColor: colors.transfer,
            activeBg: colors.transferBg,
            onTap: () => onChanged(TransactionTypes.transfer),
          ),
        ),
      ],
    );
  }
}

class _TypeOption extends StatelessWidget {
  const _TypeOption({
    required this.label,
    required this.isSelected,
    required this.activeColor,
    required this.activeBg,
    required this.onTap,
  });

  final String label;
  final bool isSelected;
  final Color activeColor;
  final Color activeBg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;

    return InkWell(
      borderRadius: BorderRadius.circular(AppTheme.controlRadius),
      onTap: onTap,
      child: Container(
        height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isSelected ? activeBg : colors.surface,
          borderRadius: BorderRadius.circular(AppTheme.controlRadius),
          border: Border.all(
            color: isSelected ? activeColor : colors.border,
            width: isSelected ? 1.5 : 1,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected ? activeColor : colors.textSecondary,
            fontWeight: FontWeight.w600,
            fontSize: 14,
          ),
        ),
      ),
    );
  }
}
