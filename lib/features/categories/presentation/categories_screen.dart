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
    final subCategoriesAsync = ref.watch(allSubCategoriesProvider);
    final allSubCategories =
        subCategoriesAsync.value ?? const <SubCategory>[];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Categories'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: TextButton.icon(
              onPressed: () => setState(() => _showArchived = !_showArchived),
              icon: Icon(
                _showArchived
                    ? Icons.inventory_2
                    : Icons.inventory_2_outlined,
                size: 16,
              ),
              label: Text(_showArchived ? 'Hide Archived' : 'Archived'),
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
          final subsByCategory = <String, List<SubCategory>>{};
          for (final sub in allSubCategories) {
            if (!_showArchived && sub.isArchived) continue;
            (subsByCategory[sub.categoryId] ??= <SubCategory>[]).add(sub);
          }

          return TabBarView(
            controller: _tabController,
            children: [
              _CategoryListTab(
                type: TransactionTypes.expense,
                categories: allCategories,
                subsByCategory: subsByCategory,
                showArchived: _showArchived,
                onEdit: (cat) => _openCategorySheet(type: cat.type, existing: cat),
                onToggleArchive: _toggleArchive,
                onDeleteCategory: _confirmDeleteCategory,
                onAddSubCategory: _promptCreateSubCategory,
                onRenameSubCategory: _promptRenameSubCategory,
                onDeleteSubCategory: _confirmDeleteSubCategory,
              ),
              _CategoryListTab(
                type: TransactionTypes.income,
                categories: allCategories,
                subsByCategory: subsByCategory,
                showArchived: _showArchived,
                onEdit: (cat) => _openCategorySheet(type: cat.type, existing: cat),
                onToggleArchive: _toggleArchive,
                onDeleteCategory: _confirmDeleteCategory,
                onAddSubCategory: _promptCreateSubCategory,
                onRenameSubCategory: _promptRenameSubCategory,
                onDeleteSubCategory: _confirmDeleteSubCategory,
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

  Future<void> _confirmDeleteCategory(Category category) async {
    final colors = context.rupeeColors;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Delete "${category.name}"?'),
        content: const Text(
          'Its sub-categories and budgets for this category will be deleted. '
          'Existing transactions and recurring rules will be kept as uncategorized.',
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
    await ref.read(categoriesRepositoryProvider).deleteCategory(category.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Deleted "${category.name}"')),
    );
  }

  Future<void> _promptCreateSubCategory(Category category) async {
    final controller = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('New Sub-category for ${category.name}'),
        content: Form(
          key: formKey,
          child: TextFormField(
            controller: controller,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Sub-category Name',
              hintText: 'e.g. Dining Out, Fuel, Pharmacy',
            ),
            validator: (value) {
              if (value == null || value.trim().isEmpty) {
                return 'Enter a sub-category name';
              }
              return null;
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (!formKey.currentState!.validate()) return;
              Navigator.of(dialogContext).pop(controller.text.trim());
            },
            child: const Text('Add'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.isEmpty) return;

    await ref.read(categoriesRepositoryProvider).createSubCategory(
          categoryId: category.id,
          name: name,
        );
  }

  Future<void> _promptRenameSubCategory(SubCategory subCategory) async {
    final controller = TextEditingController(text: subCategory.name);
    final formKey = GlobalKey<FormState>();
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Rename Sub-category'),
        content: Form(
          key: formKey,
          child: TextFormField(
            controller: controller,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Sub-category Name',
            ),
            validator: (value) {
              if (value == null || value.trim().isEmpty) {
                return 'Enter a sub-category name';
              }
              return null;
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (!formKey.currentState!.validate()) return;
              Navigator.of(dialogContext).pop(controller.text.trim());
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.isEmpty) return;

    await ref.read(categoriesRepositoryProvider).updateSubCategory(
          id: subCategory.id,
          name: name,
        );
  }

  Future<void> _confirmDeleteSubCategory(SubCategory subCategory) async {
    final colors = context.rupeeColors;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Delete "${subCategory.name}"?'),
        content: const Text(
          'Existing transactions and rules will keep their parent category, '
          'with only this sub-category cleared.',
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
    await ref
        .read(categoriesRepositoryProvider)
        .deleteSubCategory(subCategory.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Deleted "${subCategory.name}"')),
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
        onDelete: existing == null
            ? null
            : () {
                Navigator.of(context).pop();
                _confirmDeleteCategory(existing);
              },
      ),
    );
  }
}

class _CategoryListTab extends StatefulWidget {
  const _CategoryListTab({
    required this.type,
    required this.categories,
    required this.subsByCategory,
    required this.showArchived,
    required this.onEdit,
    required this.onToggleArchive,
    required this.onDeleteCategory,
    required this.onAddSubCategory,
    required this.onRenameSubCategory,
    required this.onDeleteSubCategory,
  });

  final String type;
  final List<Category> categories;
  final Map<String, List<SubCategory>> subsByCategory;
  final bool showArchived;
  final ValueChanged<Category> onEdit;
  final ValueChanged<Category> onToggleArchive;
  final ValueChanged<Category> onDeleteCategory;
  final ValueChanged<Category> onAddSubCategory;
  final ValueChanged<SubCategory> onRenameSubCategory;
  final ValueChanged<SubCategory> onDeleteSubCategory;

  @override
  State<_CategoryListTab> createState() => _CategoryListTabState();
}

class _CategoryListTabState extends State<_CategoryListTab> {
  final Set<String> _collapsedCategoryIds = <String>{};

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;
    final filtered = widget.categories.where((c) {
      if (c.type != widget.type) return false;
      if (!widget.showArchived && c.isArchived) return false;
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

    final isIncome = widget.type == TransactionTypes.income;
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
        final subs =
            widget.subsByCategory[category.id] ?? const <SubCategory>[];
        final isExpanded = !_collapsedCategoryIds.contains(category.id);

        return FlatCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => widget.onEdit(category),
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
                        color: category.isArchived
                            ? colors.textSecondary
                            : toneColor,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            category.name,
                            style: Theme.of(context)
                                .textTheme
                                .titleSmall
                                ?.copyWith(
                                  color: category.isArchived
                                      ? colors.textSecondary
                                      : colors.textPrimary,
                                ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${category.isDefault ? 'Default' : 'Custom'} · '
                            '${subs.length} ${subs.length == 1 ? 'sub-category' : 'sub-categories'}',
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
                      const SizedBox(width: 4),
                    ],
                    IconButton(
                      tooltip: isExpanded
                          ? 'Collapse sub-categories'
                          : 'Expand sub-categories',
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        setState(() {
                          if (isExpanded) {
                            _collapsedCategoryIds.add(category.id);
                          } else {
                            _collapsedCategoryIds.remove(category.id);
                          }
                        });
                      },
                      icon: Icon(
                        isExpanded
                            ? Icons.keyboard_arrow_up
                            : Icons.keyboard_arrow_down,
                        size: 20,
                        color: colors.textSecondary,
                      ),
                    ),
                    IconButton(
                      tooltip: category.isArchived ? 'Restore' : 'Archive',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => widget.onToggleArchive(category),
                      icon: Icon(
                        category.isArchived
                            ? Icons.unarchive_outlined
                            : Icons.archive_outlined,
                        size: 19,
                        color: colors.textSecondary,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Delete category',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => widget.onDeleteCategory(category),
                      icon: Icon(
                        Icons.delete_outline,
                        size: 19,
                        color: colors.expense,
                      ),
                    ),
                  ],
                ),
              ),
              if (isExpanded) ...[
                const SizedBox(height: 10),
                Divider(height: 1, color: colors.border),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final sub in subs)
                      InputChip(
                        label: Text(sub.name),
                        visualDensity: VisualDensity.compact,
                        onPressed: () => widget.onRenameSubCategory(sub),
                        deleteIcon: Icon(
                          Icons.close,
                          size: 15,
                          color: colors.textSecondary,
                        ),
                        deleteButtonTooltipMessage: 'Delete sub-category',
                        onDeleted: () => widget.onDeleteSubCategory(sub),
                      ),
                    if (!category.isArchived)
                      ActionChip(
                        avatar: Icon(
                          Icons.add,
                          size: 16,
                          color: colors.textPrimary,
                        ),
                        label: const Text('Sub-category'),
                        visualDensity: VisualDensity.compact,
                        onPressed: () => widget.onAddSubCategory(category),
                      ),
                  ],
                ),
              ],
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
    this.onDelete,
  });

  final String type;
  final Category? existing;
  final VoidCallback? onDelete;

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
              if (_isEditing && widget.onDelete != null) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: _saving ? null : widget.onDelete,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: colors.expense,
                    side: BorderSide(color: colors.expense),
                  ),
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: const Text('Delete Category'),
                ),
              ],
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
