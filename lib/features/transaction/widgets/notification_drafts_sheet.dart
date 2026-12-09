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
  List<NotificationDraft> _drafts = const [];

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
    if (!mounted) return;
    setState(() {
      _hasPermission = perm;
      _drafts = drafts;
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
    final accounts =
        await ref.read(accountRepositoryProvider).getAllAccounts();
    final categories =
        await ref.read(categoryRepositoryProvider).getAllCategories();

    final acc = _matchAccount(draft.bankName, accounts);
    if (acc?.id == null) {
      if (mounted) {
        AppSnackBar.showWarning(context, 'Buat rekening dulu sebelum simpan.');
      }
      return;
    }
    final cat = _matchCategory(draft.type, categories);

    await ref.read(transactionRepositoryProvider).insertTransaction(
          TransactionModel(
            type: draft.type,
            amount: draft.amount,
            accountId: acc!.id!,
            categoryId: cat?.id,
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
        '${CurrencyFormatter.format(draft.amount)} disimpan ke ${acc.name}',
      );
    }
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
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: _drafts.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final d = _drafts[index];
                  final isExp = d.type == 'expense';
                  return Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceOf(context),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.dividerOf(context)),
                    ),
                    child: Row(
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
                                      borderRadius: BorderRadius.circular(6),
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
                                  Text(
                                    CurrencyFormatter.format(d.amount),
                                    style: AppTypography.labelMedium.copyWith(
                                      fontWeight: FontWeight.w800,
                                      color: isExp
                                          ? AppColors.danger
                                          : AppColors.tertiary,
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
                          onPressed: () => _confirmDraft(d),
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
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
