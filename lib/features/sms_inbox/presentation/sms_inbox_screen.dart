import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rupeeledger/core/database/app_database.dart';
import 'package:rupeeledger/core/database/database_provider.dart';
import 'package:rupeeledger/core/database/tables.dart';
import 'package:rupeeledger/core/theme/app_theme.dart';
import 'package:rupeeledger/core/theme/rupee_colors.dart';
import 'package:rupeeledger/core/utils/date_helpers.dart';
import 'package:rupeeledger/core/widgets/widgets.dart';
import 'package:rupeeledger/features/sms_inbox/data/sms_platform_service.dart';

/// On-device Indian bank & UPI SMS detection queue with 1-tap approval.
class SmsInboxScreen extends ConsumerStatefulWidget {
  const SmsInboxScreen({
    super.key,
    this.initialAction,
    this.focusSmsId,
  });

  final String? initialAction;
  final String? focusSmsId;

  @override
  ConsumerState<SmsInboxScreen> createState() => _SmsInboxScreenState();
}

class _SmsInboxScreenState extends ConsumerState<SmsInboxScreen> {
  int _selectedTab = 0; // 0 = Pending, 1 = History
  bool _bufferDrainComplete = true;
  bool _handledInitialRouteIntent = false;
  bool _sheetOpen = false;
  String? _highlightedSmsId;

  bool get _hasRouteIntent =>
      (widget.initialAction != null && widget.initialAction!.isNotEmpty) ||
      (widget.focusSmsId != null && widget.focusSmsId!.isNotEmpty);

  @override
  void initState() {
    super.initState();
    _highlightedSmsId = widget.focusSmsId;
    if (_hasRouteIntent) {
      _bufferDrainComplete = false;
      Future.microtask(_drainOnEntry);
    }
  }

  @override
  void didUpdateWidget(covariant SmsInboxScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialAction != widget.initialAction ||
        oldWidget.focusSmsId != widget.focusSmsId) {
      _highlightedSmsId = widget.focusSmsId;
      _handledInitialRouteIntent = false;
      if (_hasRouteIntent) {
        _bufferDrainComplete = false;
        Future.microtask(_drainOnEntry);
      }
    }
  }

  Future<void> _drainOnEntry() async {
    try {
      await ref.read(smsInboxControllerProvider.notifier).drainBackgroundBuffer();
    } finally {
      if (mounted) {
        setState(() => _bufferDrainComplete = true);
      }
    }
  }

  void _maybeHandleInitialIntent({
    required List<SmsQueueData> pendingItems,
    required List<Account> accounts,
    required List<Category> categories,
    required List<SubCategory> subCategories,
  }) {
    if (!_hasRouteIntent || !_bufferDrainComplete || _handledInitialRouteIntent) {
      return;
    }

    if (pendingItems.isEmpty) {
      return;
    }

    SmsQueueData? target;
    if (widget.focusSmsId != null && widget.focusSmsId!.isNotEmpty) {
      target =
          pendingItems.where((i) => i.id == widget.focusSmsId).firstOrNull;
    }

    final shouldApproveLatest = widget.initialAction == 'approveLatest';
    if (shouldApproveLatest) {
      target ??= pendingItems.first;
    }

    if (target == null) return;

    final resolvedTarget = target;
    _handledInitialRouteIntent = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _highlightedSmsId = resolvedTarget.id);
      if (shouldApproveLatest && !_sheetOpen) {
        _openApproveSheet(
          item: resolvedTarget,
          accounts: accounts,
          categories: categories,
          subCategories: subCategories,
        );
      }
    });
  }

  Future<void> _openApproveSheet({
    required SmsQueueData item,
    required List<Account> accounts,
    required List<Category> categories,
    required List<SubCategory> subCategories,
  }) async {
    if (_sheetOpen || !mounted) return;
    _sheetOpen = true;
    try {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (sheetContext) => _SmsApproveSheet(
          item: item,
          accounts: accounts,
          categories: categories,
          subCategories: subCategories,
          onApprove: ({
            required String? accountId,
            required String? categoryId,
            required String? subCategoryId,
            required String title,
          }) =>
              _approveItem(
            item: item,
            accountId: accountId,
            categoryId: categoryId,
            subCategoryId: subCategoryId,
            title: title,
          ),
          onDismiss: () => _dismissItem(item),
        ),
      );
    } finally {
      _sheetOpen = false;
    }
  }

  Future<bool> _approveItem({
    required SmsQueueData item,
    required String? accountId,
    required String? categoryId,
    required String? subCategoryId,
    required String title,
  }) async {
    try {
      await ref.read(ledgerServiceProvider).approveSmsItem(
            smsQueueId: item.id,
            accountId: accountId,
            categoryId: categoryId,
            subCategoryId: subCategoryId,
            title: title,
          );
      if (mounted) {
        _showSnack(context, 'Added "$title" to ledger.');
      }
      return true;
    } catch (e) {
      if (mounted) {
        _showSnack(context, 'Failed to approve: $e');
      }
      return false;
    }
  }

  Future<void> _dismissItem(SmsQueueData item) async {
    await ref.read(smsPlatformServiceProvider).dismissSmsItem(item.id);
    if (mounted) {
      _showSnack(context, 'SMS alert dismissed.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;
    final smsState = ref.watch(smsInboxControllerProvider);
    final pendingAsync = ref.watch(pendingSmsQueueProvider);
    final processedAsync = ref.watch(processedSmsQueueProvider);
    final accounts = ref.watch(accountsProvider).value ?? const <Account>[];
    final categories =
        ref.watch(categoriesProvider).value ?? const <Category>[];
    final subCategories =
        ref.watch(subCategoriesProvider).value ?? const <SubCategory>[];

    final pendingItems = pendingAsync.value;
    if (pendingItems != null) {
      _maybeHandleInitialIntent(
        pendingItems: pendingItems,
        accounts: accounts,
        categories: categories,
        subCategories: subCategories,
      );
    }

    final pendingCount = pendingItems?.length ?? 0;

    return Scaffold(
      appBar: AppBar(
        title: const Text('SMS Inbox'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: OutlinedButton.icon(
              onPressed: smsState.isScanning
                  ? null
                  : () async {
                      final ctrl = ref.read(smsInboxControllerProvider.notifier);
                      if (!smsState.hasPermission) {
                        final granted = await ctrl.requestPermission();
                        if (!granted && context.mounted) {
                          _showSnack(
                            context,
                            'SMS permission denied. Grant permission in Android settings.',
                          );
                          return;
                        }
                      } else {
                        final count = await ctrl.scanInbox();
                        if (context.mounted) {
                          _showSnack(
                            context,
                            count == 0
                                ? 'No new bank or UPI transactions found.'
                                : 'Detected $count new transaction${count == 1 ? '' : 's'}.',
                          );
                        }
                      }
                    },
              icon: smsState.isScanning
                  ? SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colors.textPrimary,
                      ),
                    )
                  : const Icon(Icons.sync, size: 16),
              label: Text(smsState.isScanning ? 'Scanning...' : 'Scan Inbox'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 36),
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: AppTheme.horizontalPagePadding,
            child: Column(
              children: [
                if (!smsState.isCheckingPermission && !smsState.hasPermission) ...[
                  const SizedBox(height: 8),
                  _PermissionBanner(
                    onGrantTap: () async {
                      final granted = await ref
                          .read(smsInboxControllerProvider.notifier)
                          .requestPermission();
                      if (!granted && context.mounted) {
                        _showSnack(
                          context,
                          'SMS permission was not granted.',
                        );
                      }
                    },
                  ),
                ],
                if (smsState.errorMessage != null) ...[
                  const SizedBox(height: 8),
                  FlatCard(
                    backgroundColor: colors.warningBg,
                    borderColor: colors.warning,
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        Icon(
                          Icons.info_outline,
                          size: 18,
                          color: colors.warning,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            smsState.errorMessage!,
                            style: TextStyle(
                              color: colors.warning,
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                _SegmentedTabBar(
                  selectedIndex: _selectedTab,
                  pendingCount: pendingCount,
                  onChanged: (idx) => setState(() => _selectedTab = idx),
                ),
                const SizedBox(height: 10),
              ],
            ),
          ),
          Expanded(
            child: _selectedTab == 0
                ? pendingAsync.when(
                    data: (items) {
                      if (items.isEmpty) {
                        return ListView(
                          padding: AppTheme.pagePadding,
                          children: [
                            EmptyStateCard(
                              icon: Icons.sms_outlined,
                              title: 'No pending SMS alerts',
                              subtitle:
                                  'All detected Indian bank & UPI SMS alerts are parsed 100% locally on your device.',
                              actionLabel: 'Scan Inbox (30 days)',
                              onAction: () => ref
                                  .read(smsInboxControllerProvider.notifier)
                                  .scanInbox(),
                            ),
                          ],
                        );
                      }
                      return ListView.separated(
                        padding: const EdgeInsets.fromLTRB(
                          AppTheme.pageHorizontalPadding,
                          4,
                          AppTheme.pageHorizontalPadding,
                          24,
                        ),
                        itemCount: items.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final item = items[index];
                          final isHighlighted = _highlightedSmsId == item.id;
                          return _PendingSmsCard(
                            key: ValueKey(item.id),
                            item: item,
                            accounts: accounts,
                            categories: categories,
                            subCategories: subCategories,
                            isHighlighted: isHighlighted,
                            onOpenSheet: () => _openApproveSheet(
                              item: item,
                              accounts: accounts,
                              categories: categories,
                              subCategories: subCategories,
                            ),
                            onApprove: ({
                              required String? accountId,
                              required String? categoryId,
                              required String? subCategoryId,
                              required String title,
                            }) =>
                                _approveItem(
                              item: item,
                              accountId: accountId,
                              categoryId: categoryId,
                              subCategoryId: subCategoryId,
                              title: title,
                            ),
                            onDismiss: () => _dismissItem(item),
                          );
                        },
                      );
                    },
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (err, _) => Center(child: Text('Error: $err')),
                  )
                : processedAsync.when(
                    data: (items) {
                      if (items.isEmpty) {
                        return ListView(
                          padding: AppTheme.pagePadding,
                          children: const [
                            EmptyStateCard(
                              icon: Icons.history,
                              title: 'No processed SMS history',
                              subtitle:
                                  'Approved and dismissed bank SMS alerts will appear here.',
                            ),
                          ],
                        );
                      }
                      return ListView.separated(
                        padding: const EdgeInsets.fromLTRB(
                          AppTheme.pageHorizontalPadding,
                          4,
                          AppTheme.pageHorizontalPadding,
                          24,
                        ),
                        itemCount: items.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final item = items[index];
                          return _ProcessedSmsCard(
                            item: item,
                            onRestore: item.status == SmsStatuses.dismissed
                                ? () => ref
                                    .read(smsPlatformServiceProvider)
                                    .restoreSmsItem(item.id)
                                : null,
                          );
                        },
                      );
                    },
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (err, _) => Center(child: Text('Error: $err')),
                  ),
          ),
        ],
      ),
    );
  }

  void _showSnack(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

class _PermissionBanner extends StatelessWidget {
  const _PermissionBanner({required this.onGrantTap});

  final VoidCallback onGrantTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;
    final textTheme = Theme.of(context).textTheme;

    return FlatCard(
      padding: const EdgeInsets.all(14),
      borderColor: colors.border,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: colors.transferBg,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(Icons.lock_outline, size: 18, color: colors.transfer),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'On-Device SMS Detection',
                  style: textTheme.titleSmall,
                ),
                const SizedBox(height: 3),
                Text(
                  'Allow SMS access to detect Indian bank & UPI alerts locally. Zero data ever leaves your phone.',
                  style: textTheme.bodySmall,
                ),
                const SizedBox(height: 10),
                FilledButton(
                  onPressed: onGrantTap,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 38),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                  child: const Text('Grant SMS Permission'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SegmentedTabBar extends StatelessWidget {
  const _SegmentedTabBar({
    required this.selectedIndex,
    required this.pendingCount,
    required this.onChanged,
  });

  final int selectedIndex;
  final int pendingCount;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppTheme.controlRadius),
        border: Border.all(color: colors.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: _TabButton(
              label: pendingCount > 0 ? 'Pending ($pendingCount)' : 'Pending',
              selected: selectedIndex == 0,
              onTap: () => onChanged(0),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: _TabButton(
              label: 'Processed History',
              selected: selectedIndex == 1,
              onTap: () => onChanged(1),
            ),
          ),
        ],
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(7),
      child: Container(
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? colors.accent : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: selected
                ? (Theme.of(context).brightness == Brightness.dark
                    ? const Color(0xFF0E1013)
                    : const Color(0xFFFFFFFF))
                : colors.textSecondary,
          ),
        ),
      ),
    );
  }
}

typedef _SmsApproveCallback = Future<bool> Function({
  required String? accountId,
  required String? categoryId,
  required String? subCategoryId,
  required String title,
});

class _PendingSmsCard extends StatefulWidget {
  const _PendingSmsCard({
    super.key,
    required this.item,
    required this.accounts,
    required this.categories,
    required this.subCategories,
    required this.isHighlighted,
    required this.onOpenSheet,
    required this.onApprove,
    required this.onDismiss,
  });

  final SmsQueueData item;
  final List<Account> accounts;
  final List<Category> categories;
  final List<SubCategory> subCategories;
  final bool isHighlighted;
  final VoidCallback onOpenSheet;
  final _SmsApproveCallback onApprove;
  final Future<void> Function() onDismiss;

  @override
  State<_PendingSmsCard> createState() => _PendingSmsCardState();
}

class _PendingSmsCardState extends State<_PendingSmsCard> {
  late final TextEditingController _titleController;
  String? _selectedAccountId;
  String? _selectedCategoryId;
  String? _selectedSubCategoryId;
  bool _showRawBody = false;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(
      text: widget.item.parsedMerchant ?? 'Bank / UPI Transaction',
    );
    _selectedAccountId = widget.item.suggestedAccountId;
    _selectedCategoryId = widget.item.suggestedCategoryId;
    _selectedSubCategoryId = widget.item.subCategoryId;
  }

  @override
  void didUpdateWidget(covariant _PendingSmsCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_selectedAccountId == null && widget.accounts.isNotEmpty) {
      _selectedAccountId = widget.accounts.first.id;
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;
    final textTheme = Theme.of(context).textTheme;
    final isIncome = widget.item.parsedType == TransactionTypes.income;

    return FlatCard(
      padding: const EdgeInsets.all(14),
      borderColor: widget.isHighlighted ? colors.accent : colors.border,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SemanticBadge(
                label: isIncome ? 'Income' : 'Expense',
                tone: isIncome ? SemanticTone.income : SemanticTone.expense,
                compact: true,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  [
                    widget.item.sender,
                    if (widget.item.parsedAccountLastFour != null)
                      '••${widget.item.parsedAccountLastFour}',
                  ].join('  ·  '),
                  style: textTheme.labelMedium,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              MoneyText(
                widget.item.parsedAmountPaise,
                tone: isIncome ? SemanticTone.income : SemanticTone.expense,
                showSign: true,
                style:
                    textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'Open review sheet',
                visualDensity: VisualDensity.compact,
                onPressed: widget.onOpenSheet,
                icon: Icon(
                  Icons.open_in_new,
                  size: 16,
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${DateHelpers.friendlyDateLabel(widget.item.receivedAt)} at ${DateHelpers.formatTime(widget.item.receivedAt)}',
            style: textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          _SmsApprovalFormFields(
            item: widget.item,
            titleController: _titleController,
            accounts: widget.accounts,
            categories: widget.categories,
            subCategories: widget.subCategories,
            selectedAccountId: _selectedAccountId,
            selectedCategoryId: _selectedCategoryId,
            selectedSubCategoryId: _selectedSubCategoryId,
            showRawBody: _showRawBody,
            onAccountChanged: (val) =>
                setState(() => _selectedAccountId = val),
            onCategoryChanged: (val) => setState(() {
              _selectedCategoryId = val;
              _selectedSubCategoryId = null;
            }),
            onSubCategoryChanged: (val) =>
                setState(() => _selectedSubCategoryId = val),
            onToggleRawBody: () =>
                setState(() => _showRawBody = !_showRawBody),
            onActionButtonsBuilder: (validAccountId, validCategoryId,
                    validSubCategoryId) =>
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _isSubmitting
                            ? null
                            : () async {
                                setState(() => _isSubmitting = true);
                                await widget.onDismiss();
                                if (mounted) {
                                  setState(() => _isSubmitting = false);
                                }
                              },
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 42),
                        ),
                        child: const Text('Dismiss'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: FilledButton.icon(
                        onPressed: _isSubmitting || validAccountId == null
                            ? null
                            : () async {
                                setState(() => _isSubmitting = true);
                                final cleanTitle =
                                    _titleController.text.trim();
                                await widget.onApprove(
                                  accountId: validAccountId,
                                  categoryId: validCategoryId,
                                  subCategoryId: validSubCategoryId,
                                  title: cleanTitle.isEmpty
                                      ? (widget.item.parsedMerchant ??
                                          'Bank / UPI SMS')
                                      : cleanTitle,
                                );
                                if (mounted) {
                                  setState(() => _isSubmitting = false);
                                }
                              },
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 42),
                        ),
                        icon: const Icon(Icons.check, size: 18),
                        label: const Text('Approve'),
                      ),
                    ),
                  ],
                ),
          ),
        ],
      ),
    );
  }
}

class _SmsApproveSheet extends StatefulWidget {
  const _SmsApproveSheet({
    required this.item,
    required this.accounts,
    required this.categories,
    required this.subCategories,
    required this.onApprove,
    required this.onDismiss,
  });

  final SmsQueueData item;
  final List<Account> accounts;
  final List<Category> categories;
  final List<SubCategory> subCategories;
  final _SmsApproveCallback onApprove;
  final Future<void> Function() onDismiss;

  @override
  State<_SmsApproveSheet> createState() => _SmsApproveSheetState();
}

class _SmsApproveSheetState extends State<_SmsApproveSheet> {
  late final TextEditingController _titleController;
  String? _selectedAccountId;
  String? _selectedCategoryId;
  String? _selectedSubCategoryId;
  bool _showRawBody = true;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(
      text: widget.item.parsedMerchant ?? 'Bank / UPI Transaction',
    );
    _selectedAccountId = widget.item.suggestedAccountId;
    _selectedCategoryId = widget.item.suggestedCategoryId;
    _selectedSubCategoryId = widget.item.subCategoryId;
  }

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final isIncome = widget.item.parsedType == TransactionTypes.income;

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
                  SemanticBadge(
                    label: isIncome ? 'Income SMS' : 'Expense SMS',
                    tone: isIncome ? SemanticTone.income : SemanticTone.expense,
                  ),
                  const Spacer(),
                  MoneyText(
                    widget.item.parsedAmountPaise,
                    tone: isIncome ? SemanticTone.income : SemanticTone.expense,
                    showSign: true,
                    style: textTheme.titleLarge
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                [
                  widget.item.sender,
                  if (widget.item.parsedAccountLastFour != null)
                    '••${widget.item.parsedAccountLastFour}',
                  '${DateHelpers.friendlyDateLabel(widget.item.receivedAt)} at ${DateHelpers.formatTime(widget.item.receivedAt)}',
                ].join('  ·  '),
                style: textTheme.bodySmall,
              ),
              const SizedBox(height: 14),
              _SmsApprovalFormFields(
                item: widget.item,
                titleController: _titleController,
                accounts: widget.accounts,
                categories: widget.categories,
                subCategories: widget.subCategories,
                selectedAccountId: _selectedAccountId,
                selectedCategoryId: _selectedCategoryId,
                selectedSubCategoryId: _selectedSubCategoryId,
                showRawBody: _showRawBody,
                onAccountChanged: (val) =>
                    setState(() => _selectedAccountId = val),
                onCategoryChanged: (val) => setState(() {
                  _selectedCategoryId = val;
                  _selectedSubCategoryId = null;
                }),
                onSubCategoryChanged: (val) =>
                    setState(() => _selectedSubCategoryId = val),
                onToggleRawBody: () =>
                    setState(() => _showRawBody = !_showRawBody),
                onActionButtonsBuilder: (validAccountId, validCategoryId,
                        validSubCategoryId) =>
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: _isSubmitting
                                ? null
                                : () async {
                                    setState(() => _isSubmitting = true);
                                    await widget.onDismiss();
                                    if (context.mounted) {
                                      Navigator.of(context).pop();
                                    }
                                  },
                            child: const Text('Dismiss'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: FilledButton.icon(
                            onPressed: _isSubmitting || validAccountId == null
                                ? null
                                : () async {
                                    setState(() => _isSubmitting = true);
                                    final cleanTitle =
                                        _titleController.text.trim();
                                    final ok = await widget.onApprove(
                                      accountId: validAccountId,
                                      categoryId: validCategoryId,
                                      subCategoryId: validSubCategoryId,
                                      title: cleanTitle.isEmpty
                                          ? (widget.item.parsedMerchant ??
                                              'Bank / UPI SMS')
                                          : cleanTitle,
                                    );
                                    if (!context.mounted) return;
                                    if (ok) {
                                      Navigator.of(context).pop();
                                    } else {
                                      setState(() => _isSubmitting = false);
                                    }
                                  },
                            icon: const Icon(Icons.check, size: 18),
                            label: const Text('Approve & Add'),
                          ),
                        ),
                      ],
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SmsApprovalFormFields extends StatelessWidget {
  const _SmsApprovalFormFields({
    required this.item,
    required this.titleController,
    required this.accounts,
    required this.categories,
    required this.subCategories,
    required this.selectedAccountId,
    required this.selectedCategoryId,
    required this.selectedSubCategoryId,
    required this.showRawBody,
    required this.onAccountChanged,
    required this.onCategoryChanged,
    required this.onSubCategoryChanged,
    required this.onToggleRawBody,
    required this.onActionButtonsBuilder,
  });

  final SmsQueueData item;
  final TextEditingController titleController;
  final List<Account> accounts;
  final List<Category> categories;
  final List<SubCategory> subCategories;
  final String? selectedAccountId;
  final String? selectedCategoryId;
  final String? selectedSubCategoryId;
  final bool showRawBody;
  final ValueChanged<String?> onAccountChanged;
  final ValueChanged<String?> onCategoryChanged;
  final ValueChanged<String?> onSubCategoryChanged;
  final VoidCallback onToggleRawBody;
  final Widget Function(
    String? validAccountId,
    String? validCategoryId,
    String? validSubCategoryId,
  ) onActionButtonsBuilder;

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;
    final textTheme = Theme.of(context).textTheme;

    final filteredCategories = categories
        .where((c) => c.type == item.parsedType)
        .toList(growable: false);

    final validAccountId = accounts.any((a) => a.id == selectedAccountId)
        ? selectedAccountId
        : (accounts.isNotEmpty ? accounts.first.id : null);

    final validCategoryId =
        filteredCategories.any((c) => c.id == selectedCategoryId)
            ? selectedCategoryId
            : (filteredCategories.isNotEmpty
                ? filteredCategories.first.id
                : null);

    final filteredSubCategories = validCategoryId == null
        ? const <SubCategory>[]
        : subCategories
            .where((s) => s.categoryId == validCategoryId)
            .toList(growable: false);

    final validSubCategoryId =
        filteredSubCategories.any((s) => s.id == selectedSubCategoryId)
            ? selectedSubCategoryId
            : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: titleController,
          decoration: const InputDecoration(
            labelText: 'Title / Merchant',
            isDense: true,
          ),
          textInputAction: TextInputAction.done,
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: validAccountId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Account',
                  isDense: true,
                ),
                items: [
                  for (final acc in accounts)
                    DropdownMenuItem<String>(
                      value: acc.id,
                      child: Text(
                        acc.lastFour != null
                            ? '${acc.name} (••${acc.lastFour})'
                            : acc.name,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: onAccountChanged,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: validCategoryId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Category',
                  isDense: true,
                ),
                items: [
                  for (final cat in filteredCategories)
                    DropdownMenuItem<String>(
                      value: cat.id,
                      child: Text(
                        cat.name,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: onCategoryChanged,
              ),
            ),
          ],
        ),
        if (filteredSubCategories.isNotEmpty) ...[
          const SizedBox(height: 10),
          DropdownButtonFormField<String?>(
            key: ValueKey('subcat-${validCategoryId ?? 'none'}'),
            initialValue: validSubCategoryId,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Sub-category (optional)',
              isDense: true,
            ),
            items: [
              const DropdownMenuItem<String?>(
                value: null,
                child: Text('None'),
              ),
              for (final sub in filteredSubCategories)
                DropdownMenuItem<String?>(
                  value: sub.id,
                  child: Text(
                    sub.name,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: onSubCategoryChanged,
          ),
        ],
        const SizedBox(height: 8),
        InkWell(
          onTap: onToggleRawBody,
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Icon(
                  showRawBody
                      ? Icons.keyboard_arrow_up
                      : Icons.keyboard_arrow_down,
                  size: 16,
                  color: colors.textSecondary,
                ),
                const SizedBox(width: 4),
                Text(
                  showRawBody ? 'Hide SMS text' : 'View original SMS',
                  style: textTheme.labelSmall,
                ),
              ],
            ),
          ),
        ),
        if (showRawBody) ...[
          const SizedBox(height: 6),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: colors.background,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: colors.border),
            ),
            child: Text(
              item.rawBody,
              style: textTheme.bodySmall?.copyWith(height: 1.4),
            ),
          ),
        ],
        const SizedBox(height: 12),
        onActionButtonsBuilder(
          validAccountId,
          validCategoryId,
          validSubCategoryId,
        ),
      ],
    );
  }
}

class _ProcessedSmsCard extends StatelessWidget {
  const _ProcessedSmsCard({
    required this.item,
    this.onRestore,
  });

  final SmsQueueData item;
  final VoidCallback? onRestore;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final isApproved = item.status == SmsStatuses.approved;
    final isIncome = item.parsedType == TransactionTypes.income;

    return FlatCard(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    SemanticBadge(
                      label: isApproved ? 'Approved' : 'Dismissed',
                      tone: isApproved
                          ? SemanticTone.income
                          : SemanticTone.neutral,
                      compact: true,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        item.parsedMerchant ?? item.sender,
                        style: textTheme.titleSmall,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '${item.sender}  ·  ${DateHelpers.friendlyDateLabel(item.receivedAt)}',
                  style: textTheme.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              MoneyText(
                item.parsedAmountPaise,
                tone: isIncome ? SemanticTone.income : SemanticTone.expense,
                showSign: true,
                style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
              if (onRestore != null) ...[
                const SizedBox(height: 4),
                TextButton(
                  onPressed: onRestore,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 28),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('Restore', style: TextStyle(fontSize: 12)),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
