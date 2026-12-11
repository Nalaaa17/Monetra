import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_typography.dart';
import '../../../core/utils/app_snack_bar.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../data/models/account.dart';
import '../../../data/models/category.dart';
import '../../../data/models/transaction.dart';
import '../../../data/services/notification_draft_service.dart';
import '../../../shared/providers/repository_providers.dart';
import '../../home/providers/home_providers.dart';

class NotificationDraftsSheet extends ConsumerStatefulWidget {
  const NotificationDraftsSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const NotificationDraftsSheet(),
    );
  }

  @override
  ConsumerState<NotificationDraftsSheet> createState() =>
      _NotificationDraftsSheetState();
}

class _NotificationDraftsSheetState
    extends ConsumerState<NotificationDraftsSheet> with WidgetsBindingObserver {
  bool _hasPermission = false;
  bool _loading = true;
  bool _isSavingAll = false;
  List<NotificationDraft> _drafts = const [];
  List<Account> _accounts = const [];
  List<Category> _categories = const [];
  final Map<String, int?> _selectedAccountIds = {};
  final Map<String, int?> _selectedCategoryIds = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadData();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadData();
    }
  }

  Future<void> _loadData() async {
    final perm = await NotificationDraftService.isPermissionGranted();
    final drafts = await NotificationDraftService.getPendingDrafts();
    final accounts =
        await ref.read(accountRepositoryProvider).getAllAccounts();
    final categories =
        await ref.read(categoryRepositoryProvider).getAllCategories();

    if (!mounted) return;
    for (final d in drafts) {
      _selectedAccountIds.putIfAbsent(
        d.id,
        () => _matchAccount(d.bankName, accounts)?.id,
      );
      _selectedCategoryIds.putIfAbsent(
        d.id,
        () => _matchCategory(d.type, categories)?.id,
      );
    }

    setState(() {
      _hasPermission = perm;
      _drafts = drafts;
      _accounts = accounts;
      _categories = categories;
      _loading = false;
    });
  }

  Account? _matchAccount(String bankName, List<Account> accounts) {
    if (accounts.isEmpty) return null;
    final lower = bankName.toLowerCase();
    for (final acc in accounts) {
      final n = acc.name.toLowerCase();
      if (n.contains(lower) || lower.contains(n)) return acc;
    }
    return accounts.firstWhere(
      (a) => !a.isSavings,
      orElse: () => accounts.first,
    );
  }

  Category? _matchCategory(String type, List<Category> categories) {
    final list = categories.where((c) => c.type == type).toList();
    return list.isEmpty ? null : list.first;
  }

  Future<void> _confirmDraft(NotificationDraft draft) async {
    final accId = _selectedAccountIds[draft.id] ??
        _matchAccount(draft.bankName, _accounts)?.id;
    if (accId == null) {
      if (mounted) {
        AppSnackBar.showWarning(context, 'Buat rekening dulu sebelum simpan.');
      }
      return;
    }
    final catId = _selectedCategoryIds[draft.id] ??
        _matchCategory(draft.type, _categories)?.id;
    final accName = _accounts
            .where((a) => a.id == accId)
            .map((a) => a.name)
            .firstOrNull ??
        'Rekening';

    await ref.read(transactionRepositoryProvider).insertTransaction(
          TransactionModel(
            type: draft.type,
            amount: draft.amount,
            accountId: accId,
            categoryId: catId,
            note: draft.note,
            date: draft.timestamp,
            createdAt: DateTime.now(),
          ),
        );

    await NotificationDraftService.removeDraft(draft.id);
    ref.read(homeRefreshTriggerProvider.notifier).state++;
    await _loadData();

    if (mounted) {
      AppSnackBar.showSuccess(
        context,
        '${CurrencyFormatter.format(draft.amount)} disimpan ke $accName',
      );
    }
  }

  Future<void> _confirmAllDrafts() async {
    if (_drafts.isEmpty || _isSavingAll) return;
    setState(() => _isSavingAll = true);

    try {
      final txRepo = ref.read(transactionRepositoryProvider);
      int savedCount = 0;

      for (final draft in _drafts) {
        final accId = _selectedAccountIds[draft.id] ??
            _matchAccount(draft.bankName, _accounts)?.id;
        if (accId == null) continue;
        final catId = _selectedCategoryIds[draft.id] ??
            _matchCategory(draft.type, _categories)?.id;

        await txRepo.insertTransaction(
          TransactionModel(
            type: draft.type,
            amount: draft.amount,
            accountId: accId,
            categoryId: catId,
            note: draft.note,
            date: draft.timestamp,
            createdAt: DateTime.now(),
          ),
        );
        await NotificationDraftService.removeDraft(draft.id);
        savedCount++;
      }

      ref.read(homeRefreshTriggerProvider.notifier).state++;
      await _loadData();

      if (mounted) {
        setState(() => _isSavingAll = false);
        if (savedCount > 0) {
          AppSnackBar.showSuccess(
            context,
            '$savedCount transaksi berhasil disimpan!',
          );
        } else {
          AppSnackBar.showWarning(context, 'Buat rekening dulu sebelum simpan.');
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSavingAll = false);
        AppSnackBar.showError(context, 'Gagal menyimpan: $e');
      }
    }
  }

  Future<void> _clearAllDrafts() async {
    await NotificationDraftService.clearAllDrafts();
    ref.read(homeRefreshTriggerProvider.notifier).state++;
    await _loadData();
  }

  Future<void> _dismissDraft(NotificationDraft draft) async {
    await NotificationDraftService.removeDraft(draft.id);
    ref.read(homeRefreshTriggerProvider.notifier).state++;
    await _loadData();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom +
        MediaQuery.of(context).padding.bottom;

    return Container(
      decoration: BoxDecoration(
        color: AppColors.cardOf(context),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(20, 12, 20, bottomInset + 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              const Icon(
                Icons.notifications_active_rounded,
                size: 18,
                color: AppColors.primaryDark,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Auto Catat Notifikasi',
                  style: AppTypography.titleMedium.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close_rounded, size: 20),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.surfaceOf(context),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.dividerOf(context)),
            ),
            child: Row(
              children: [
                Icon(
                  _hasPermission
                      ? Icons.check_circle_rounded
                      : Icons.notifications_off_outlined,
                  size: 18,
                  color: _hasPermission ? AppColors.tertiary : AppColors.danger,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _hasPermission
                        ? 'Akses notifikasi aktif'
                        : 'Izin akses notifikasi belum aktif',
                    style: AppTypography.bodySmall.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: NotificationDraftService.openSettings,
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.primaryDark,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  child: Text(
                    _hasPermission ? 'Pengaturan' : 'Aktifkan',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(
                child: CircularProgressIndicator(color: AppColors.primary),
              ),
            )
          else if (_drafts.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(
                'Belum ada draf transaksi dari notifikasi.',
                textAlign: TextAlign.center,
                style: AppTypography.bodySmall.copyWith(
                  color: AppColors.textSecondaryOf(context),
                ),
              ),
            )
          else ...[
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: _drafts.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final d = _drafts[index];
                  final isExp = d.type == 'expense';
                  final typeCats =
                      _categories.where((c) => c.type == d.type).toList();
                  final selectedAccId = _selectedAccountIds[d.id];
                  final selectedCatId = _selectedCategoryIds[d.id];

                  return Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceOf(context),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.dividerOf(context)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppColors.primary
                                              .withValues(alpha: 0.16),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          d.bankName,
                                          style: const TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Flexible(
                                        child: Text(
                                          CurrencyFormatter.format(d.amount),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: AppTypography.labelMedium
                                              .copyWith(
                                            fontWeight: FontWeight.w800,
                                            color: isExp
                                                ? AppColors.danger
                                                : AppColors.tertiary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    d.note,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.labelSmall.copyWith(
                                      color: AppColors.textSecondaryOf(context),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Hapus',
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.close_rounded, size: 18),
                              onPressed: () => _dismissDraft(d),
                            ),
                            ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primary,
                                foregroundColor: Colors.black,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              onPressed:
                                  _isSavingAll ? null : () => _confirmDraft(d),
                              child: const Text(
                                'Simpan',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (_accounts.isNotEmpty || typeCats.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              if (_accounts.isNotEmpty)
                                Expanded(
                                  child: _buildCompactDropdown<int>(
                                    context,
                                    value: _accounts
                                            .any((a) => a.id == selectedAccId)
                                        ? selectedAccId
                                        : _accounts.first.id,
                                    items: _accounts
                                        .where((a) => a.id != null)
                                        .map(
                                          (a) => DropdownMenuItem<int>(
                                            value: a.id!,
                                            child: Text(
                                              a.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 11.5,
                                              ),
                                            ),
                                          ),
                                        )
                                        .toList(),
                                    onChanged: (val) => setState(
                                      () => _selectedAccountIds[d.id] = val,
                                    ),
                                  ),
                                ),
                              if (_accounts.isNotEmpty && typeCats.isNotEmpty)
                                const SizedBox(width: 8),
                              if (typeCats.isNotEmpty)
                                Expanded(
                                  child: _buildCompactDropdown<int>(
                                    context,
                                    value: typeCats
                                            .any((c) => c.id == selectedCatId)
                                        ? selectedCatId
                                        : typeCats.first.id,
                                    items: typeCats
                                        .where((c) => c.id != null)
                                        .map(
                                          (c) => DropdownMenuItem<int>(
                                            value: c.id!,
                                            child: Text(
                                              c.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 11.5,
                                              ),
                                            ),
                                          ),
                                        )
                                        .toList(),
                                    onChanged: (val) => setState(
                                      () => _selectedCategoryIds[d.id] = val,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                TextButton(
                  onPressed: _isSavingAll ? null : _clearAllDrafts,
                  child: Text(
                    'Bersihkan',
                    style: TextStyle(
                      color: AppColors.textSecondaryOf(context),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: _isSavingAll ? null : _confirmAllDrafts,
                    child: _isSavingAll
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.black,
                            ),
                          )
                        : Text(
                            _drafts.length == 1
                                ? 'Simpan'
                                : 'Simpan Semua (${_drafts.length})',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCompactDropdown<T>(
    BuildContext context, {
    required T? value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.cardOf(context),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.dividerOf(context)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          isExpanded: true,
          isDense: true,
          items: items,
          onChanged: onChanged,
        ),
      ),
    );
  }
}
