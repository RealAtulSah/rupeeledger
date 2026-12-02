import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:rupeeledger/core/database/app_database.dart';
import 'package:rupeeledger/core/database/database_provider.dart';
import 'package:rupeeledger/core/database/tables.dart';
import 'package:rupeeledger/core/router/app_router.dart';
import 'package:rupeeledger/core/theme/app_theme.dart';
import 'package:rupeeledger/core/theme/rupee_colors.dart';
import 'package:rupeeledger/core/utils/date_helpers.dart';
import 'package:rupeeledger/core/widgets/widgets.dart';
import 'package:rupeeledger/features/categories/presentation/category_icons.dart';

/// Flat, reusable list tile for a transaction row across Dashboard, Ledger,
/// and Account Detail screens.
class TransactionListTile extends StatelessWidget {
  const TransactionListTile({
    super.key,
    required this.transaction,
    required this.accountsById,
    required this.categoriesById,
    this.subCategoriesById = const <String, SubCategory>{},
    this.tags = const <String>[],
    this.perspectiveAccountId,
    this.onTap,
  });

  final Transaction transaction;
  final Map<String, Account> accountsById;
  final Map<String, Category> categoriesById;
  final Map<String, SubCategory> subCategoriesById;
  final List<String> tags;

  /// When non-null (e.g. inside AccountDetailScreen), transfers display `+`
  /// when incoming to this account and `-` when outgoing from this account.
  final String? perspectiveAccountId;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;
    final category = transaction.categoryId != null
        ? categoriesById[transaction.categoryId]
        : null;
    final subCategory = transaction.subCategoryId != null
        ? subCategoriesById[transaction.subCategoryId]
        : null;
    final account = accountsById[transaction.accountId];
    final toAccount = transaction.toAccountId != null
        ? accountsById[transaction.toAccountId]
        : null;

    final isIncome = transaction.type == TransactionTypes.income;
    final isTransfer = transaction.type == TransactionTypes.transfer;

    final SemanticTone tone;
    final Color iconFg;
    final Color iconBg;
    final IconData iconData;
    final int signedPaise;
    final bool showSign;

    if (isTransfer) {
      tone = SemanticTone.transfer;
      iconFg = colors.transfer;
      iconBg = colors.transferBg;
      iconData = Icons.swap_horiz_rounded;
      if (perspectiveAccountId != null) {
        final incoming = transaction.toAccountId == perspectiveAccountId;
        signedPaise =
            incoming ? transaction.amountPaise : -transaction.amountPaise;
        showSign = true;
      } else {
        signedPaise = transaction.amountPaise;
        showSign = false;
      }
    } else if (isIncome) {
      tone = SemanticTone.income;
      iconFg = colors.income;
      iconBg = colors.incomeBg;
      iconData = AppIconRegistry.resolve(
        category?.iconName,
        fallback: Icons.arrow_downward_rounded,
      );
      signedPaise = transaction.amountPaise;
      showSign = true;
    } else {
      tone = SemanticTone.expense;
      iconFg = colors.expense;
      iconBg = colors.expenseBg;
      iconData = AppIconRegistry.resolve(
        category?.iconName,
        fallback: Icons.receipt_long_outlined,
      );
      signedPaise = -transaction.amountPaise;
      showSign = true;
    }

    final subtitleParts = <String>[];
    if (isTransfer) {
      subtitleParts.add(
        '${account?.name ?? 'Account'} → ${toAccount?.name ?? 'Account'}',
      );
    } else {
      if (category != null) {
        subtitleParts.add(
          subCategory != null
              ? '${category.name} · ${subCategory.name}'
              : category.name,
        );
      } else if (subCategory != null) {
        subtitleParts.add(subCategory.name);
      }
      if (account != null && perspectiveAccountId == null) {
        subtitleParts.add(account.name);
      }
    }
    if (transaction.merchant != null &&
        transaction.merchant!.trim().isNotEmpty &&
        transaction.merchant!.trim() != transaction.title.trim()) {
      subtitleParts.add(transaction.merchant!.trim());
    }
    subtitleParts.add(DateHelpers.formatTime(transaction.occurredAt));

    return FlatCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: iconBg,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(iconData, size: 20, color: iconFg),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        transaction.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    if (transaction.receiptPath != null) ...[
                      const SizedBox(width: 6),
                      Icon(
                        Icons.receipt_outlined,
                        size: 14,
                        color: colors.textSecondary,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  subtitleParts.join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (tags.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final tag in tags.take(3))
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: colors.background,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: colors.border),
                          ),
                          child: Text(
                            '#$tag',
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                        ),
                      if (tags.length > 3)
                        Text(
                          '+${tags.length - 3}',
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          MoneyText(
            signedPaise,
            tone: tone,
            showSign: showSign,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
        ],
      ),
    );
  }
}

/// Opens a flat detail bottom sheet with edit, receipt viewer, and delete actions.
Future<void> showTransactionDetailSheet(
  BuildContext context,
  WidgetRef ref, {
  required Transaction transaction,
  List<String> tags = const <String>[],
  Map<String, Account>? accountsById,
  Map<String, Category>? categoriesById,
  Map<String, SubCategory>? subCategoriesById,
}) async {
  final accounts = accountsById ??
      {for (final a in ref.read(allAccountsProvider).value ?? const <Account>[]) a.id: a};
  final categories = categoriesById ??
      {for (final c in ref.read(categoriesProvider).value ?? const <Category>[]) c.id: c};
  final subCategories = subCategoriesById ??
      {
        for (final s in ref.read(allSubCategoriesProvider).value ?? const <SubCategory>[])
          s.id: s,
      };

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) {
      final colors = sheetContext.rupeeColors;
      final account = accounts[transaction.accountId];
      final toAccount = transaction.toAccountId != null
          ? accounts[transaction.toAccountId]
          : null;
      final category = transaction.categoryId != null
          ? categories[transaction.categoryId]
          : null;
      final subCategory = transaction.subCategoryId != null
          ? subCategories[transaction.subCategoryId]
          : null;

      final SemanticTone tone;
      final String typeLabel;
      switch (transaction.type) {
        case TransactionTypes.income:
          tone = SemanticTone.income;
          typeLabel = 'Income';
        case TransactionTypes.transfer:
          tone = SemanticTone.transfer;
          typeLabel = 'Transfer';
        default:
          tone = SemanticTone.expense;
          typeLabel = 'Expense';
      }

      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    SemanticBadge(label: typeLabel, tone: tone),
                    const Spacer(),
                    IconButton(
                      onPressed: () => Navigator.of(sheetContext).pop(),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  transaction.title,
                  style: Theme.of(sheetContext).textTheme.titleLarge,
                ),
                const SizedBox(height: 6),
                MoneyText(
                  transaction.type == TransactionTypes.expense
                      ? -transaction.amountPaise
                      : transaction.amountPaise,
                  tone: tone,
                  showSign: transaction.type != TransactionTypes.transfer,
                  style: Theme.of(sheetContext).textTheme.headlineSmall,
                ),
                const SizedBox(height: 16),
                FlatCard(
                  padding: const EdgeInsets.all(14),
                  backgroundColor: colors.background,
                  child: Column(
                    children: [
                      _DetailRow(
                        label: transaction.type == TransactionTypes.transfer
                            ? 'From Account'
                            : 'Account',
                        value: account?.name ?? 'Unknown',
                      ),
                      if (toAccount != null) ...[
                        const Divider(height: 18),
                        _DetailRow(label: 'To Account', value: toAccount.name),
                      ],
                      if (category != null) ...[
                        const Divider(height: 18),
                        _DetailRow(
                          label: 'Category',
                          value: subCategory != null
                              ? '${category.name} · ${subCategory.name}'
                              : category.name,
                        ),
                      ],
                      const Divider(height: 18),
                      _DetailRow(
                        label: 'Date & Time',
                        value:
                            '${DateHelpers.formatFullDate(transaction.occurredAt)} · ${DateHelpers.formatTime(transaction.occurredAt)}',
                      ),
                      if (transaction.merchant != null &&
                          transaction.merchant!.trim().isNotEmpty) ...[
                        const Divider(height: 18),
                        _DetailRow(
                          label: 'Merchant',
                          value: transaction.merchant!.trim(),
                        ),
                      ],
                      if (transaction.paymentMethod != null &&
                          transaction.paymentMethod!.trim().isNotEmpty) ...[
                        const Divider(height: 18),
                        _DetailRow(
                          label: 'Payment Method',
                          value: transaction.paymentMethod!.trim().toUpperCase(),
                        ),
                      ],
                      if (transaction.note != null &&
                          transaction.note!.trim().isNotEmpty) ...[
                        const Divider(height: 18),
                        _DetailRow(
                          label: 'Note',
                          value: transaction.note!.trim(),
                        ),
                      ],
                    ],
                  ),
                ),
                if (tags.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final tag in tags)
                        SemanticBadge(
                          label: '#$tag',
                          tone: SemanticTone.neutral,
                          compact: true,
                        ),
                    ],
                  ),
                ],
                if (transaction.receiptPath != null &&
                    transaction.receiptPath!.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text(
                    'Receipt Attachment',
                    style: Theme.of(sheetContext).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  _ReceiptThumbnail(
                    path: transaction.receiptPath!,
                    onTap: () {
                      Navigator.of(sheetContext).push(
                        MaterialPageRoute<void>(
                          builder: (_) => ReceiptViewerScreen(
                            imagePath: transaction.receiptPath!,
                          ),
                        ),
                      );
                    },
                  ),
                ],
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final confirmed = await showDialog<bool>(
                            context: sheetContext,
                            builder: (dialogContext) => AlertDialog(
                              title: const Text('Delete Transaction?'),
                              content: const Text(
                                'This will remove the transaction and reverse its balance impact.',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () =>
                                      Navigator.of(dialogContext).pop(false),
                                  child: const Text('Cancel'),
                                ),
                                FilledButton(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: colors.expense,
                                    foregroundColor: Colors.white,
                                  ),
                                  onPressed: () =>
                                      Navigator.of(dialogContext).pop(true),
                                  child: const Text('Delete'),
                                ),
                              ],
                            ),
                          );
                          if (confirmed != true) return;
                          await ref
                              .read(ledgerServiceProvider)
                              .deleteTransaction(transaction.id);
                          if (sheetContext.mounted) {
                            Navigator.of(sheetContext).pop();
                          }
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: colors.expense,
                          side: BorderSide(color: colors.expense),
                        ),
                        icon: const Icon(Icons.delete_outline, size: 18),
                        label: const Text('Delete'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () {
                          Navigator.of(sheetContext).pop();
                          context.push(
                            '${AppRoutes.quickAdd}?txId=${Uri.encodeComponent(transaction.id)}',
                          );
                        },
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        label: const Text('Edit'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 2,
          child: Text(label, style: Theme.of(context).textTheme.bodySmall),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 3,
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w500,
                ),
          ),
        ),
      ],
    );
  }
}

class _ReceiptThumbnail extends StatelessWidget {
  const _ReceiptThumbnail({required this.path, required this.onTap});

  final String path;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;
    final file = File(path);
    final exists = file.existsSync();

    return FlatCard(
      padding: EdgeInsets.zero,
      onTap: exists ? onTap : null,
      child: exists
          ? Stack(
              alignment: Alignment.bottomRight,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppTheme.cardRadius - 1),
                  child: Image.file(
                    file,
                    height: 150,
                    width: double.infinity,
                    fit: BoxFit.cover,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: colors.border),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.fullscreen, size: 16),
                        SizedBox(width: 4),
                        Text('View', style: TextStyle(fontSize: 12)),
                      ],
                    ),
                  ),
                ),
              ],
            )
          : Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Icon(Icons.broken_image_outlined, color: colors.textSecondary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Receipt file unavailable on device',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

/// Full-screen pinch-to-zoom receipt viewer.
class ReceiptViewerScreen extends StatelessWidget {
  const ReceiptViewerScreen({super.key, required this.imagePath});

  final String imagePath;

  @override
  Widget build(BuildContext context) {
    final file = File(imagePath);

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Receipt'),
      ),
      body: Center(
        child: file.existsSync()
            ? InteractiveViewer(
                minScale: 0.75,
                maxScale: 4.0,
                child: Image.file(file, fit: BoxFit.contain),
              )
            : const Text(
                'Receipt image file not found',
                style: TextStyle(color: Colors.white70),
              ),
      ),
    );
  }
}
