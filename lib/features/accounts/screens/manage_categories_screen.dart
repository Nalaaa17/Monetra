import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_typography.dart';
import '../../../core/utils/app_snack_bar.dart';
import '../../../core/utils/color_helper.dart';
import '../../../core/utils/icon_helper.dart';
import '../../../data/models/category.dart';
import '../../../data/repositories/category_repository.dart';
import '../../../shared/providers/repository_providers.dart';
import '../../../shared/widgets/app_dialog.dart';
import '../../../shared/widgets/app_error_view.dart';
import '../../home/providers/home_providers.dart';

class ManageCategoriesScreen extends ConsumerStatefulWidget {
  const ManageCategoriesScreen({super.key});

  @override
  ConsumerState<ManageCategoriesScreen> createState() =>
      _ManageCategoriesScreenState();
}

class _ManageCategoriesScreenState extends ConsumerState<ManageCategoriesScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text(
          'Kelola Kategori',
          style: AppTypography.headlineMedium.copyWith(fontSize: 18),
        ),
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: AppColors.primary,
          labelColor: AppColors.primaryDark,
          unselectedLabelColor: AppColors.textSecondaryOf(context),
          tabs: const [
            Tab(text: '💸 Pengeluaran'),
            Tab(text: '💰 Pemasukan'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [_buildCategoryList('expense'), _buildCategoryList('income')],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _showCategoryDialog(
          context,
          _tabController.index == 0 ? 'expense' : 'income',
        ),
        backgroundColor: AppColors.primary,
        child: const Icon(Icons.add_rounded, color: Colors.black),
      ),
    );
  }

  Widget _buildCategoryList(String type) {
    ref.watch(homeRefreshTriggerProvider);
    final categoryRepo = ref.watch(categoryRepositoryProvider);

    return FutureBuilder<List<Category>>(
      future: categoryRepo.getAllCategories(type: type, onlyActive: false),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return AppErrorView(
            title: 'Gagal memuat kategori',
            message: '${snapshot.error}',
            onRetry: () {
              ref.read(homeRefreshTriggerProvider.notifier).state++;
            },
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }

        final categories = snapshot.data!;
        if (categories.isEmpty) {
          return const Center(child: Text('Belum ada kategori'));
        }

        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(20, 16, 12, 88),
          itemCount: categories.length,
          separatorBuilder: (context, index) =>
              Divider(height: 12, color: Theme.of(context).dividerColor),
          itemBuilder: (context, index) {
            final cat = categories[index];
            final color = ColorHelper.parseHex(cat.colorHex);
            final icon = IconHelper.getIcon(cat.iconCodePoint);

            return ListTile(
              contentPadding: EdgeInsets.zero,
              onTap: () => _showCategoryDialog(context, type, existing: cat),
              leading: CircleAvatar(
                backgroundColor: color.withValues(alpha: 0.15),
                child: Icon(icon, color: color, size: 20),
              ),
              title: Text(
                cat.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.titleMedium.copyWith(
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                ),
              ),
              subtitle: Text(
                cat.isActive ? 'Aktif' : 'Disembunyikan',
                style: AppTypography.labelSmall.copyWith(
                  color: cat.isActive
                      ? const Color(0xFF059669)
                      : AppColors.textSecondaryOf(context),
                ),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Transform.scale(
                    scale: 0.85,
                    child: Switch.adaptive(
                      value: cat.isActive,
                      activeTrackColor: AppColors.primary,
                      onChanged: (val) async {
                        await categoryRepo.toggleActive(cat.id!, val);
                        ref.read(homeRefreshTriggerProvider.notifier).state++;
                      },
                    ),
                  ),
                  PopupMenuButton<String>(
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    icon: Icon(
                      Icons.more_vert_rounded,
                      size: 20,
                      color: AppColors.textSecondaryOf(context),
                    ),
                    onSelected: (action) {
                      if (action == 'edit') {
                        _showCategoryDialog(context, type, existing: cat);
                      } else if (action == 'delete') {
                        _confirmDeleteCategory(context, cat);
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: 'edit',
                        child: Row(
                          children: [
                            Icon(Icons.edit_outlined, size: 18),
                            SizedBox(width: 10),
                            Text('Edit Kategori'),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        value: 'delete',
                        child: Row(
                          children: [
                            Icon(
                              Icons.delete_outline_rounded,
                              size: 18,
                              color: AppColors.danger,
                            ),
                            SizedBox(width: 10),
                            Text(
                              'Hapus Kategori',
                              style: TextStyle(color: AppColors.danger),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _confirmDeleteCategory(
    BuildContext context,
    Category cat,
  ) async {
    if (cat.id == null) return;
    final repo = ref.read(categoryRepositoryProvider);
    final usedCount = await repo.countTransactionsForCategory(cat.id!);
    if (!context.mounted) return;

    final message = usedCount > 0
        ? 'Kategori "${cat.name}" dipakai di $usedCount transaksi. Riwayat transaksi tetap aman tersimpan.'
        : 'Kategori "${cat.name}" akan dihapus permanen.';

    final confirmed = await AppDialog.delete(
      context,
      title: 'Hapus Kategori?',
      message: message,
      confirmLabel: 'Hapus Kategori',
    );

    if (confirmed != true) return;
    await repo.deleteCategory(cat.id!);
    ref.read(homeRefreshTriggerProvider.notifier).state++;

    if (!context.mounted) return;
    AppSnackBar.showSuccess(
      context,
      'Kategori "${cat.name}" berhasil dihapus.',
    );
  }

  void _showCategoryDialog(
    BuildContext context,
    String currentType, {
    Category? existing,
  }) {
    showDialog<void>(
      context: context,
      builder: (_) => _CategoryFormDialog(
        currentType: currentType,
        existing: existing,
        onSaved: (name) {
          ref.read(homeRefreshTriggerProvider.notifier).state++;
          if (!mounted) return;
          AppSnackBar.showSuccess(
            this.context,
            existing != null
                ? 'Kategori "$name" berhasil diperbarui!'
                : 'Kategori "$name" berhasil disimpan!',
          );
        },
        categoryRepository: ref.read(categoryRepositoryProvider),
      ),
    );
  }
}

class _CategoryFormDialog extends StatefulWidget {
  final String currentType;
  final Category? existing;
  final CategoryRepository categoryRepository;
  final void Function(String name) onSaved;

  const _CategoryFormDialog({
    required this.currentType,
    required this.existing,
    required this.categoryRepository,
    required this.onSaved,
  });

  @override
  State<_CategoryFormDialog> createState() => _CategoryFormDialogState();
}

class _CategoryFormDialogState extends State<_CategoryFormDialog> {
  late final TextEditingController _nameController;
  late String _selectedColor;
  late int _selectedIcon;

  static const _colorOptions = [
    '0xFFEF4444', // Merah
    '0xFFF59E0B', // Kuning/Oranye
    '0xFF10B981', // Hijau
    '0xFF3B82F6', // Biru
    '0xFF8B5CF6', // Ungu
    '0xFFEC4899', // Pink
    '0xFF14B8A6', // Teal
    '0xFF6B7280', // Abu
  ];

  static const _iconOptions = [
    Icons.shopping_bag_rounded,
    Icons.fastfood_rounded,
    Icons.local_cafe_rounded,
    Icons.directions_car_rounded,
    Icons.local_mall_rounded,
    Icons.fitness_center_rounded,
    Icons.pets_rounded,
    Icons.school_rounded,
    Icons.flight_takeoff_rounded,
    Icons.home_repair_service_rounded,
  ];

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.existing?.name ?? '');
    _selectedColor = widget.existing?.colorHex ?? '0xFFEF4444';
    _selectedIcon =
        widget.existing?.iconCodePoint ?? Icons.shopping_bag_rounded.codePoint;
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existing != null;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return AlertDialog(
      title: Text(
        isEdit
            ? 'Edit Kategori'
            : (widget.currentType == 'expense'
                  ? 'Tambah Kategori Pengeluaran'
                  : 'Tambah Kategori Pemasukan'),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: 'Nama Kategori',
                hintText: 'Misal: Kopi, Skincare, Donasi',
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Pilih Ikon:',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: _iconOptions.map((iconData) {
                final isSelected = _selectedIcon == iconData.codePoint;
                return InkWell(
                  onTap: () =>
                      setState(() => _selectedIcon = iconData.codePoint),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? AppColors.primary.withValues(alpha: 0.2)
                          : (isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFF3F4F6)),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isSelected
                            ? AppColors.primaryDark
                            : Colors.transparent,
                        width: 2,
                      ),
                    ),
                    child: Icon(iconData, size: 22),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 14),
            const Text(
              'Pilih Warna:',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: _colorOptions.map((c) {
                final color = ColorHelper.parseHex(c);
                final isSelected = _selectedColor == c;
                return InkWell(
                  onTap: () => setState(() => _selectedColor = c),
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isSelected
                            ? (isDark ? Colors.white : Colors.black)
                            : Colors.transparent,
                        width: 2,
                      ),
                    ),
                    child: isSelected
                        ? const Icon(Icons.check, size: 14, color: Colors.white)
                        : null,
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Batal'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.black,
          ),
          onPressed: () async {
            final name = _nameController.text.trim();
            if (name.isEmpty) return;

            final existing = widget.existing;
            if (existing != null) {
              await widget.categoryRepository.updateCategory(
                existing.copyWith(
                  name: name,
                  iconCodePoint: _selectedIcon,
                  colorHex: _selectedColor,
                ),
              );
            } else {
              await widget.categoryRepository.insertCategory(
                Category(
                  name: name,
                  type: widget.currentType,
                  iconCodePoint: _selectedIcon,
                  colorHex: _selectedColor,
                  isActive: true,
                ),
              );
            }

            if (mounted) {
              Navigator.pop(this.context);
            }
            widget.onSaved(name);
          },
          child: const Text(
            'Simpan',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
      ],
    );
  }
}
