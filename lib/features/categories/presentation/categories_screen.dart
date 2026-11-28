import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rupeeledger/core/database/app_database.dart';
import 'package:rupeeledger/core/database/tables.dart';
import 'package:rupeeledger/core/theme/app_theme.dart';
import 'package:rupeeledger/core/theme/rupee_colors.dart';
import 'package:rupeeledger/core/widgets/widgets.dart';
import 'package:rupeeledger/features/categories/data/categories_repository.dart';
import 'package:rupeeledger/features/categories/presentation/category_icons.dart';

/// Manage Income and Expense categories with flat Material icon picker.
class CategoriesScreen extends ConsumerStatefulWidget {
  const CategoriesScreen({super.key});

  @override
  ConsumerState<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends ConsumerState<CategoriesScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  bool _showArchived = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  String get _activeType =>
      _tabController.index == 0 ? TransactionTypes.expense : TransactionTypes.income;

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;
    final categoriesAsync = ref.watch(allCategoriesProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Categories'),
        actions: [
          IconButton(
            tooltip: _showArchived ? 'Hide archived' : 'Show archived',
            onPressed: () => setState(() => _showArchived = !_showArchived),
            icon: Icon(
              _showArchived
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
            ),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: Container(
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: colors.border)),
            ),
            child: TabBar(
              controller: _tabController,
              indicatorColor: colors.accent,
              indicatorWeight: 2,
              labelColor: colors.textPrimary,
              unselectedLabelColor: colors.textSecondary,
              dividerColor: Colors.transparent,
              tabs: const [
                Tab(text: 'Expense'),
                Tab(text: 'Income'),
              ],
            ),
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openCategorySheet(type: _activeType),
        icon: const Icon(Icons.add),
        label: const Text('Add Category'),
      ),
      body: categoriesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Padding(
          padding: AppTheme.pagePadding,
          child: EmptyStateCard(
            icon: Icons.error_outline,
            title: 'Could not load categories',
            subtitle: '$err',
          ),
        ),
        data: (allCategories) {
          return TabBarView(
            controller: _tabController,
            children: [
              _CategoryListTab(
                type: TransactionTypes.expense,
                categories: allCategories,
                showArchived: _showArchived,
                onEdit: (cat) => _openCategorySheet(type: cat.type, existing: cat),
                onToggleArchive: _toggleArchive,
              ),
              _CategoryListTab(
                type: TransactionTypes.income,
                categories: allCategories,
                showArchived: _showArchived,
                onEdit: (cat) => _openCategorySheet(type: cat.type, existing: cat),
                onToggleArchive: _toggleArchive,
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _toggleArchive(Category category) async {
    final repo = ref.read(categoriesRepositoryProvider);
    final nextArchived = !category.isArchived;
    await repo.setArchived(category.id, nextArchived);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          nextArchived
              ? 'Archived "${category.name}"'
              : 'Restored "${category.name}"',
        ),
      ),
    );
  }

  Future<void> _openCategorySheet({
    required String type,
    Category? existing,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => _CategoryEditorSheet(
        type: type,
        existing: existing,
      ),
    );
  }
}

class _CategoryListTab extends StatelessWidget {
  const _CategoryListTab({
    required this.type,
    required this.categories,
    required this.showArchived,
    required this.onEdit,
    required this.onToggleArchive,
  });

  final String type;
  final List<Category> categories;
  final bool showArchived;
  final ValueChanged<Category> onEdit;
  final ValueChanged<Category> onToggleArchive;

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;
    final filtered = categories.where((c) {
      if (c.type != type) return false;
      if (!showArchived && c.isArchived) return false;
      return true;
    }).toList();

    if (filtered.isEmpty) {
      return Padding(
        padding: AppTheme.pagePadding,
        child: EmptyStateCard(
          icon: Icons.category_outlined,
          title: 'No categories yet',
          subtitle: 'Create a custom category to organize your transactions.',
        ),
      );
    }

    final isIncome = type == TransactionTypes.income;
    final toneColor = isIncome ? colors.income : colors.expense;
    final toneBg = isIncome ? colors.incomeBg : colors.expenseBg;

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(
        AppTheme.pageHorizontalPadding,
        16,
        AppTheme.pageHorizontalPadding,
        96,
      ),
      itemCount: filtered.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final category = filtered[index];
        return FlatCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          onTap: () => onEdit(category),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: category.isArchived ? colors.background : toneBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: colors.border),
                ),
                child: Icon(
                  AppIconRegistry.resolve(category.iconName),
                  size: 20,
                  color: category.isArchived ? colors.textSecondary : toneColor,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      category.name,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            color: category.isArchived
                                ? colors.textSecondary
                                : colors.textPrimary,
                          ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      category.isDefault ? 'Default category' : 'Custom category',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              if (category.isArchived) ...[
                const SemanticBadge(
                  label: 'Archived',
                  tone: SemanticTone.neutral,
                  compact: true,
                ),
                const SizedBox(width: 6),
              ],
              IconButton(
                tooltip: category.isArchived ? 'Restore' : 'Archive',
                onPressed: () => onToggleArchive(category),
                icon: Icon(
                  category.isArchived
                      ? Icons.unarchive_outlined
                      : Icons.archive_outlined,
                  size: 20,
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _CategoryEditorSheet extends ConsumerStatefulWidget {
  const _CategoryEditorSheet({
    required this.type,
    this.existing,
  });

  final String type;
  final Category? existing;

  @override
  ConsumerState<_CategoryEditorSheet> createState() =>
      _CategoryEditorSheetState();
}

class _CategoryEditorSheetState extends ConsumerState<_CategoryEditorSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late String _selectedType;
  late String _selectedIcon;
  bool _saving = false;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.existing?.name ?? '');
    _selectedType = widget.existing?.type ?? widget.type;
    _selectedIcon = widget.existing?.iconName ??
        (_selectedType == TransactionTypes.income
            ? 'currency_rupee'
            : 'receipt_long');
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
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
                      _isEditing ? 'Edit Category' : 'New Category',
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
              if (!_isEditing) ...[
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(
                      value: TransactionTypes.expense,
                      label: Text('Expense'),
                    ),
                    ButtonSegment(
                      value: TransactionTypes.income,
                      label: Text('Income'),
                    ),
                  ],
                  selected: {_selectedType},
                  onSelectionChanged: (val) {
                    setState(() => _selectedType = val.first);
                  },
                ),
                const SizedBox(height: 14),
              ],
              TextFormField(
                controller: _nameController,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Category Name',
                  hintText: 'e.g. Dining, Freelance, Metro',
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Enter a category name';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),
              Text(
                'Choose Icon',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 10),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 6,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                ),
                itemCount: AppIconRegistry.selectableCategoryIcons.length,
                itemBuilder: (context, index) {
                  final iconKey = AppIconRegistry.selectableCategoryIcons[index];
                  final selected = _selectedIcon == iconKey;
                  return InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => setState(() => _selectedIcon = iconKey),
                    child: Container(
                      decoration: BoxDecoration(
                        color: selected ? colors.accent : colors.background,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: selected ? colors.accent : colors.border,
                        ),
                      ),
                      child: Icon(
                        AppIconRegistry.resolve(iconKey),
                        size: 20,
                        color: selected
                            ? Theme.of(context).colorScheme.onPrimary
                            : colors.textPrimary,
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(_saving
                    ? 'Saving...'
                    : (_isEditing ? 'Save Changes' : 'Create Category')),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final repo = ref.read(categoriesRepositoryProvider);
      if (_isEditing) {
        await repo.updateCategory(
          id: widget.existing!.id,
          name: _nameController.text,
          iconName: _selectedIcon,
        );
      } else {
        await repo.createCategory(
          name: _nameController.text,
          type: _selectedType,
          iconName: _selectedIcon,
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to save category: $e')),
      );
      setState(() => _saving = false);
    }
  }
}
