import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rupeeledger/core/database/app_database.dart';
import 'package:rupeeledger/core/database/tables.dart';
import 'package:rupeeledger/core/theme/rupee_colors.dart';
import 'package:rupeeledger/features/accounts/data/accounts_providers.dart';
import 'package:rupeeledger/features/categories/presentation/category_icons.dart';
import 'package:rupeeledger/features/transactions/data/transactions_providers.dart';

/// Opens a flat modal bottom sheet for creating or editing an [Account].
Future<void> showAccountFormSheet(
  BuildContext context, {
  Account? existing,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _AccountFormSheet(existing: existing),
  );
}

class _AccountFormSheet extends ConsumerStatefulWidget {
  const _AccountFormSheet({this.existing});

  final Account? existing;

  @override
  ConsumerState<_AccountFormSheet> createState() => _AccountFormSheetState();
}

class _AccountFormSheetState extends ConsumerState<_AccountFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _institutionController;
  late final TextEditingController _lastFourController;
  late final TextEditingController _openingBalanceController;

  late String _type;
  late String _iconName;
  late bool _includeInNetWorth;
  bool _saving = false;

  bool get _isEditing => widget.existing != null;

  static const _accountTypeOptions = [
    AccountTypes.bank,
    AccountTypes.upi,
    AccountTypes.cash,
    AccountTypes.creditCard,
    AccountTypes.wallet,
  ];

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _nameController = TextEditingController(text: existing?.name ?? '');
    _institutionController =
        TextEditingController(text: existing?.institution ?? '');
    _lastFourController = TextEditingController(text: existing?.lastFour ?? '');
    _openingBalanceController = TextEditingController(
      text: existing != null
          ? formatPaiseForInput(existing.openingBalancePaise)
          : '0',
    );
    _type = existing?.type ?? AccountTypes.bank;
    _iconName = existing?.iconName ??
        AppIconRegistry.defaultIconForAccountType(_type);
    _includeInNetWorth = existing?.includeInNetWorth ?? true;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _institutionController.dispose();
    _lastFourController.dispose();
    _openingBalanceController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, bottomInset + 20),
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _isEditing ? 'Edit Account' : 'Add Account',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  'Account Type',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final type in _accountTypeOptions)
                      ChoiceChip(
                        label: Text(AppIconRegistry.labelForAccountType(type)),
                        selected: _type == type,
                        onSelected: (_) {
                          setState(() {
                            _type = type;
                            if (!_isEditing) {
                              _iconName =
                                  AppIconRegistry.defaultIconForAccountType(type);
                            }
                          });
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _nameController,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Account Name',
                    hintText: 'e.g. HDFC Savings, SBI Credit Card, Cash',
                  ),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) {
                      return 'Enter an account name';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: TextFormField(
                        controller: _institutionController,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                          labelText: 'Bank / Institution',
                          hintText: 'e.g. HDFC, ICICI, Paytm',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _lastFourController,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(4),
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Last 4',
                          hintText: '1234',
                        ),
                        validator: (v) {
                          final trimmed = (v ?? '').trim();
                          if (trimmed.isNotEmpty && trimmed.length != 4) {
                            return '4 digits';
                          }
                          return null;
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Last 4 digits help match bank & UPI SMS alerts automatically.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _openingBalanceController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Opening Balance (₹)',
                    prefixText: '₹ ',
                    helperText: _type == AccountTypes.creditCard
                        ? 'Enter negative amount for existing card due (e.g. -12500)'
                        : (_isEditing
                            ? 'Updating adjusts current balance by the difference'
                            : null),
                  ),
                  validator: (v) {
                    final parsed = parseRupeesToPaiseStrict(
                      v ?? '',
                      allowNegative: true,
                    );
                    if (parsed == null) return 'Enter a valid rupee amount';
                    return null;
                  },
                ),
                const SizedBox(height: 14),
                Text('Icon', style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final key in AppIconRegistry.selectableAccountIcons)
                      InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => setState(() => _iconName = key),
                        child: Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: _iconName == key
                                ? colors.accent
                                : colors.background,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: _iconName == key
                                  ? colors.accent
                                  : colors.border,
                            ),
                          ),
                          child: Icon(
                            AppIconRegistry.resolve(key),
                            size: 20,
                            color: _iconName == key
                                ? Theme.of(context).colorScheme.onPrimary
                                : colors.textPrimary,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Include in Net Worth'),
                  subtitle: const Text(
                    'Include this account balance in dashboard Net Worth',
                  ),
                  value: _includeInNetWorth,
                  onChanged: (v) => setState(() => _includeInNetWorth = v),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: Text(
                    _saving
                        ? 'Saving...'
                        : (_isEditing ? 'Save Changes' : 'Create Account'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final openingPaise = parseRupeesToPaiseStrict(
      _openingBalanceController.text,
      allowNegative: true,
    );
    if (openingPaise == null) return;

    setState(() => _saving = true);
    try {
      final repo = ref.read(accountsRepositoryProvider);
      if (_isEditing) {
        await repo.updateAccount(
          id: widget.existing!.id,
          name: _nameController.text,
          type: _type,
          openingBalancePaise: openingPaise,
          institution: _institutionController.text,
          lastFour: _lastFourController.text,
          iconName: _iconName,
          includeInNetWorth: _includeInNetWorth,
        );
      } else {
        await repo.createAccount(
          name: _nameController.text,
          type: _type,
          openingBalancePaise: openingPaise,
          institution: _institutionController.text,
          lastFour: _lastFourController.text,
          iconName: _iconName,
          includeInNetWorth: _includeInNetWorth,
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not save account: $e')),
      );
      setState(() => _saving = false);
    }
  }
}
