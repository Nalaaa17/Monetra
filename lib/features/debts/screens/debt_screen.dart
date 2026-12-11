import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_typography.dart';
import '../../../core/utils/app_snack_bar.dart';
import '../../../core/utils/bank_logo_helper.dart';
import '../../../core/utils/color_helper.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../data/models/debt_model.dart';
import '../../../data/repositories/account_repository.dart';
import '../../../data/repositories/debt_repository.dart';
import '../../../shared/providers/repository_providers.dart';
import '../../../shared/widgets/app_dialog.dart';
import '../../../shared/widgets/app_error_view.dart';
import '../../home/providers/home_providers.dart';
import '../../profile/providers/profile_provider.dart';
import '../providers/debt_providers.dart';

class DebtScreen extends ConsumerStatefulWidget {
  const DebtScreen({super.key});

  @override
  ConsumerState<DebtScreen> createState() => _DebtScreenState();
}

class _DebtScreenState extends ConsumerState<DebtScreen> {
  String _activeTab = 'debt'; // 'debt' (Utang Saya) | 'receivable' (Piutang)
  String _statusFilter = 'all'; // 'all' | 'unpaid' | 'paid'

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isBusiness = ref.watch(activeProfileProvider).valueOrNull?.isBusiness ?? false;
    if (isBusiness && _activeTab == 'receivable') {
      _activeTab = 'debt';
    }
    final summaryAsync = ref.watch(debtOverallSummaryProvider);
    final debtsAsync = ref.watch(debtsListProvider(_activeTab));
    final pendingAllocsMap =
        ref.watch(debtPendingAllocationsProvider).valueOrNull ?? const {};

    return Scaffold(
      backgroundColor: AppColors.surfaceOf(context),
      appBar: AppBar(
        title: Text(
          isBusiness ? 'Utang Usaha (Supplier)' : 'Utang & Piutang',
          style: AppTypography.titleLarge.copyWith(
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimaryOf(context),
          ),
        ),
        centerTitle: false,
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: TextButton.icon(
              style: TextButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: () => _showAddDebtSheet(context, defaultType: _activeTab),
              icon: const Icon(Icons.add, size: 18),
              label: Text(
                'Catat',
                style: AppTypography.labelMedium.copyWith(
                  fontWeight: FontWeight.bold,
                  color: Colors.black,
                ),
              ),
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        color: AppColors.primary,
        onRefresh: () async {
          ref.read(debtRefreshProvider.notifier).state++;
          final f1 = ref.refresh(debtOverallSummaryProvider.future);
          final f2 = ref.refresh(debtsListProvider(_activeTab).future);
          final f3 = ref.refresh(debtPendingAllocationsProvider.future);
          await Future.wait([f1, f2, f3]);
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. HERO SUMMARY CARD
              _buildHeroSummaryCard(context, summaryAsync, isDark, isBusiness: isBusiness),

              if (!isBusiness) const SizedBox(height: 18),

              // 2. SEGMENTED TAB (Utang Saya vs Piutang - Disembunyikan pada profil Bisnis)
              _buildSegmentedTab(context, isBusiness: isBusiness),

              const SizedBox(height: 14),

              // 3. FILTER STATUS (Semua, Belum Lunas, Lunas)
              _buildFilterChips(context),

              const SizedBox(height: 16),

              // 4. LIST DATA
              debtsAsync.when(
                data: (allList) {
                  final list = allList.where((d) {
                    if (_statusFilter == 'unpaid') return !d.isSettled;
                    if (_statusFilter == 'paid') return d.isSettled;
                    return true;
                  }).toList();

                  if (list.isEmpty) {
                    return _buildEmptyState(context);
                  }

                  return ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final item = list[index];
                      final pendingAllocs = item.id != null
                          ? (pendingAllocsMap[item.id!] ??
                              const <DebtContributionDetail>[])
                          : const <DebtContributionDetail>[];
                      return _buildDebtCard(
                        context,
                        item,
                        pendingAllocs: pendingAllocs,
                      );
                    },
                  );
                },
                loading: () => const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: CircularProgressIndicator(color: AppColors.primary),
                  ),
                ),
                error: (e, _) => AppErrorView(
                  title: 'Gagal memuat catatan utang',
                  message: '$e',
                  onRetry: () {
                    ref.read(debtRefreshProvider.notifier).state++;
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // 1. Hero Summary Card
  Widget _buildHeroSummaryCard(
    BuildContext context,
    AsyncValue<DebtOverallSummary> summaryAsync,
    bool isDark, {
    bool isBusiness = false,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF161A23) : const Color(0xFF1E2430),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.08),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: summaryAsync.when(
        data: (summary) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  // Utang Saya
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: const BoxDecoration(
                                color: AppColors.danger,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              isBusiness ? 'Utang Usaha' : 'Utang',
                              style: AppTypography.labelSmall
                                  .copyWith(color: Colors.white70),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            CurrencyFormatter.format(summary.totalDebtRemaining),
                            style: AppTypography.titleMedium.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 17,
                            ),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${summary.activeDebtCount} aktif',
                          style: AppTypography.bodySmall.copyWith(
                            fontSize: 11,
                            color: Colors.white54,
                          ),
                        ),
                      ],
                    ),
                  ),

                  if (!isBusiness) ...[
                    Container(
                      width: 1,
                      height: 44,
                      color: Colors.white.withValues(alpha: 0.14),
                    ),
                    const SizedBox(width: 16),

                    // Piutang
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: const BoxDecoration(
                                  color: AppColors.tertiary,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'Piutang',
                                style: AppTypography.labelSmall
                                    .copyWith(color: Colors.white70),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              CurrencyFormatter.format(
                                  summary.totalReceivableRemaining),
                              style: AppTypography.titleMedium.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 17,
                              ),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${summary.activeReceivableCount} aktif',
                            style: AppTypography.bodySmall.copyWith(
                              fontSize: 11,
                              color: Colors.white54,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ],
          );
        },
        loading: () => const Center(
          child: Padding(
            padding: EdgeInsets.all(20),
            child: CircularProgressIndicator(color: AppColors.primary),
          ),
        ),
        error: (_, _) => const SizedBox.shrink(),
      ),
    );
  }

  // 2. Segmented Tab
  Widget _buildSegmentedTab(BuildContext context, {bool isBusiness = false}) {
    if (isBusiness) {
      return const SizedBox.shrink();
    }
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.cardOf(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.dividerOf(context)),
      ),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: () => setState(() => _activeTab = 'debt'),
              borderRadius: BorderRadius.circular(10),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: _activeTab == 'debt'
                      ? AppColors.primary.withValues(alpha: 0.15)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Center(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.arrow_upward_rounded,
                        size: 16,
                        color: _activeTab == 'debt'
                            ? AppColors.primaryDark
                            : AppColors.textSecondaryOf(context),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Utang Saya',
                        style: AppTypography.labelMedium.copyWith(
                          fontWeight: _activeTab == 'debt' ? FontWeight.bold : FontWeight.w500,
                          color: _activeTab == 'debt'
                              ? AppColors.primaryDark
                              : AppColors.textSecondaryOf(context),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: InkWell(
              onTap: () => setState(() => _activeTab = 'receivable'),
              borderRadius: BorderRadius.circular(10),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: _activeTab == 'receivable'
                      ? AppColors.primary.withValues(alpha: 0.15)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Center(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.arrow_downward_rounded,
                        size: 16,
                        color: _activeTab == 'receivable'
                            ? AppColors.primaryDark
                            : AppColors.textSecondaryOf(context),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Piutang (Tagihan)',
                        style: AppTypography.labelMedium.copyWith(
                          fontWeight: _activeTab == 'receivable' ? FontWeight.bold : FontWeight.w500,
                          color: _activeTab == 'receivable'
                              ? AppColors.primaryDark
                              : AppColors.textSecondaryOf(context),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // 3. Filter Status
  Widget _buildFilterChips(BuildContext context) {
    return Row(
      children: [
        _buildStatusChip('Semua', 'all'),
        const SizedBox(width: 8),
        _buildStatusChip('Belum Lunas', 'unpaid'),
        const SizedBox(width: 8),
        _buildStatusChip('Lunas', 'paid'),
      ],
    );
  }

  Widget _buildStatusChip(String label, String value) {
    final isSelected = _statusFilter == value;
    return ChoiceChip(
      selected: isSelected,
      label: Text(label),
      selectedColor: AppColors.primary,
      backgroundColor: AppColors.cardOf(context),
      labelStyle: AppTypography.labelSmall.copyWith(
        color: isSelected ? Colors.white : AppColors.textSecondaryOf(context),
        fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: isSelected ? AppColors.primary : AppColors.dividerOf(context),
        ),
      ),
      onSelected: (_) => setState(() => _statusFilter = value),
    );
  }

  // 4. Debt Card
  Widget _buildDebtCard(
    BuildContext context,
    DebtModel item, {
    List<DebtContributionDetail> pendingAllocs = const [],
  }) {
    final isSettled = item.isSettled;
    final progress = item.progress;
    final reservedTotal = pendingAllocs.fold<int>(0, (sum, e) => sum + e.amount);
    final dueDateStr = item.dueDate != null
        ? DateFormatter.formatShort(item.dueDate!)
        : null;

    final isOverdue = item.dueDate != null &&
        !isSettled &&
        item.dueDate!.isBefore(DateTime.now());

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.cardOf(context),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isSettled
              ? AppColors.dividerOf(context)
              : (isOverdue ? AppColors.danger.withValues(alpha: 0.5) : AppColors.dividerOf(context)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Row
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Initials Avatar
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: (item.isDebt ? AppColors.danger : AppColors.tertiary).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Center(
                  child: Text(
                    item.personName.isNotEmpty
                        ? item.personName[0].toUpperCase()
                        : (item.isDebt ? 'U' : 'P'),
                    style: AppTypography.titleSmall.copyWith(
                      color: item.isDebt ? AppColors.danger : AppColors.tertiary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),

              // Title & Person
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      style: AppTypography.titleSmall.copyWith(
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimaryOf(context),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item.personName.isNotEmpty ? item.personName : 'Tanpa Nama',
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.textSecondaryOf(context),
                      ),
                    ),
                  ],
                ),
              ),

              // Status Pill
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: isSettled
                      ? AppColors.tertiary.withValues(alpha: 0.15)
                      : (isOverdue
                          ? AppColors.danger.withValues(alpha: 0.15)
                          : AppColors.primary.withValues(alpha: 0.15)),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  isSettled
                      ? 'Lunas'
                      : (isOverdue ? 'Jatuh Tempo' : 'Belum Lunas'),
                  style: AppTypography.labelSmall.copyWith(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: isSettled
                        ? AppColors.tertiary
                        : (isOverdue ? AppColors.danger : AppColors.primaryDark),
                  ),
                ),
              ),

              // More Menu
              PopupMenuButton<String>(
                padding: EdgeInsets.zero,
                icon: Icon(
                  Icons.more_vert_rounded,
                  size: 20,
                  color: AppColors.textSecondaryOf(context),
                ),
                onSelected: (val) async {
                  if (val == 'history') {
                    _showDebtHistorySheet(context, item);
                  } else if (val == 'edit') {
                    _showAddDebtSheet(context, existing: item);
                  } else if (val == 'toggle_settle') {
                    if (item.id != null) {
                      if (!item.isSettled && item.remainingAmount > 0) {
                        _showRecordPaymentSheet(
                          context,
                          item,
                          pendingAllocs: pendingAllocs,
                        );
                      } else {
                        await ref
                            .read(debtRepositoryProvider)
                            .toggleSettle(item.id!, item.isSettled);
                        ref.read(debtRefreshProvider.notifier).state++;
                        ref.read(homeRefreshTriggerProvider.notifier).state++;
                      }
                    }
                  } else if (val == 'delete') {
                    if (item.id != null) {
                      await ref.read(debtRepositoryProvider).deleteDebt(item.id!);
                      ref.read(debtRefreshProvider.notifier).state++;
                      ref.read(homeRefreshTriggerProvider.notifier).state++;
                    }
                  }
                },
                itemBuilder: (ctx) => [
                  if (item.isDebt)
                    const PopupMenuItem(
                      value: 'history',
                      child: Text('Riwayat Cicilan & Alokasi'),
                    ),
                  PopupMenuItem(
                    value: 'toggle_settle',
                    child: Text(isSettled ? 'Tandai Belum Lunas' : 'Tandai Lunas'),
                  ),
                  const PopupMenuItem(
                    value: 'edit',
                    child: Text('Edit Data'),
                  ),
                  const PopupMenuItem(
                    value: 'delete',
                    child: Text('Hapus', style: TextStyle(color: AppColors.danger)),
                  ),
                ],
              ),
            ],
          ),

          const SizedBox(height: 14),

          // Nominal & Sisa
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Sisa',
                    style: AppTypography.labelSmall.copyWith(
                      color: AppColors.textSecondaryOf(context),
                      fontSize: 10.5,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    CurrencyFormatter.format(item.remainingAmount),
                    style: AppTypography.titleSmall.copyWith(
                      fontWeight: FontWeight.bold,
                      color: isSettled
                          ? AppColors.textSecondaryOf(context)
                          : (item.isDebt ? AppColors.danger : AppColors.tertiary),
                    ),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    'Total: ${CurrencyFormatter.format(item.totalAmount)}',
                    style: AppTypography.bodySmall.copyWith(
                      fontSize: 11,
                      color: AppColors.textSecondaryOf(context),
                    ),
                  ),
                  if (dueDateStr != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      'Tempo: $dueDateStr',
                      style: AppTypography.bodySmall.copyWith(
                        fontSize: 10,
                        color: isOverdue ? AppColors.danger : AppColors.textSecondaryOf(context),
                        fontWeight: isOverdue ? FontWeight.bold : FontWeight.normal,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),

          const SizedBox(height: 10),

          // Progress Bar
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: progress,
              backgroundColor: AppColors.dividerOf(context),
              valueColor: AlwaysStoppedAnimation<Color>(
                isSettled
                    ? AppColors.tertiary
                    : (item.isDebt ? AppColors.primary : AppColors.secondary),
              ),
              minHeight: 6,
            ),
          ),

          // Bar ringkas Dana Terkunci (ketuk untuk riwayat & kelola)
          if (item.isDebt && reservedTotal > 0) ...[
            const SizedBox(height: 10),
            InkWell(
              onTap: () => _showDebtHistorySheet(context, item),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFF38BDF8).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: const Color(0xFF38BDF8).withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.lock_outline_rounded,
                      size: 14,
                      color: Color(0xFF0284C7),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Dana Terkunci: ${CurrencyFormatter.format(reservedTotal)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.labelSmall.copyWith(
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF0284C7),
                        ),
                      ),
                    ),
                    Text(
                      pendingAllocs.map((a) => a.accountName).toSet().join(', '),
                      style: AppTypography.labelSmall.copyWith(
                        fontSize: 10.5,
                        color: AppColors.textSecondaryOf(context),
                      ),
                    ),
                    const SizedBox(width: 2),
                    const Icon(
                      Icons.chevron_right_rounded,
                      size: 16,
                      color: Color(0xFF0284C7),
                    ),
                  ],
                ),
              ),
            ),
          ],

          if (!isSettled) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                if (item.isDebt) ...[
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        side: BorderSide(
                          color: const Color(0xFF0284C7).withValues(alpha: 0.45),
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: () => _showAllocateDebtSheet(
                        context,
                        item,
                        reservedTotal: reservedTotal,
                      ),
                      icon: const Icon(
                        Icons.lock_outline_rounded,
                        size: 15,
                        color: Color(0xFF0284C7),
                      ),
                      label: Text(
                        reservedTotal > 0 ? '+ Sisihkan' : 'Sisihkan',
                        style: AppTypography.labelSmall.copyWith(
                          color: const Color(0xFF0284C7),
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: (item.isDebt && reservedTotal > 0)
                      ? ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.black,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onPressed: () => _showRecordPaymentSheet(
                            context,
                            item,
                            pendingAllocs: pendingAllocs,
                          ),
                          icon: const Icon(
                            Icons.payment_rounded,
                            size: 16,
                            color: Colors.black,
                          ),
                          label: Text(
                            'Bayarkan Utang',
                            style: AppTypography.labelSmall.copyWith(
                              color: Colors.black,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        )
                      : OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            side: BorderSide(
                              color: AppColors.primary.withValues(alpha: 0.5),
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onPressed: () => _showRecordPaymentSheet(
                            context,
                            item,
                            pendingAllocs: pendingAllocs,
                          ),
                          icon: const Icon(
                            Icons.payment_rounded,
                            size: 16,
                            color: AppColors.primaryDark,
                          ),
                          label: Text(
                            item.isDebt ? 'Bayar Cicilan' : 'Terima Pembayaran',
                            style: AppTypography.labelSmall.copyWith(
                              color: AppColors.primaryDark,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: 'Tandai Lunas Langsung',
                  style: IconButton.styleFrom(
                    backgroundColor: AppColors.tertiary.withValues(alpha: 0.12),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: const Icon(Icons.check_rounded,
                      color: AppColors.tertiary, size: 18),
                  onPressed: () async {
                    if (item.id != null) {
                      if (item.remainingAmount > 0) {
                        _showRecordPaymentSheet(
                          context,
                          item,
                          pendingAllocs: pendingAllocs,
                        );
                      } else {
                        await ref
                            .read(debtRepositoryProvider)
                            .toggleSettle(item.id!, false);
                        ref.read(debtRefreshProvider.notifier).state++;
                        ref.read(homeRefreshTriggerProvider.notifier).state++;
                      }
                    }
                  },
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: AppColors.cardOf(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.dividerOf(context)),
      ),
      child: Column(
        children: [
          Icon(
            _activeTab == 'debt' ? Icons.check_circle_outline_rounded : Icons.savings_outlined,
            size: 48,
            color: AppColors.textSecondaryOf(context).withValues(alpha: 0.4),
          ),
          const SizedBox(height: 12),
          Text(
            _activeTab == 'debt' ? 'Belum Ada Utang' : 'Belum Ada Piutang',
            style: AppTypography.titleSmall.copyWith(
              fontWeight: FontWeight.bold,
              color: AppColors.textPrimaryOf(context),
            ),
          ),
          const SizedBox(height: 14),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.black,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: () => _showAddDebtSheet(context, defaultType: _activeTab),
            icon: const Icon(Icons.add, size: 18),
            label: Text(_activeTab == 'debt' ? 'Catat Utang' : 'Catat Piutang'),
          ),
        ],
      ),
    );
  }

  // Modals
  void _showAddDebtSheet(
    BuildContext context, {
    DebtModel? existing,
    String defaultType = 'debt',
  }) {
    final isBusiness = ref.read(activeProfileProvider).valueOrNull?.isBusiness ?? false;
    final isEdit = existing != null;
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final personCtrl = TextEditingController(text: existing?.personName ?? '');
    final amountCtrl = TextEditingController(
      text: existing != null ? existing.totalAmount.toString() : '',
    );
    final paidCtrl = TextEditingController(
      text: existing != null ? existing.paidAmount.toString() : '0',
    );
    final noteCtrl = TextEditingController(text: existing?.note ?? '');
    final reserveCtrl = TextEditingController();
    String selectedType = existing?.type ?? defaultType;
    DateTime? selectedDueDate = existing?.dueDate;
    bool reserveNow = false;
    int? reserveAccountId;
    final hasLockedOrPaidOnEdit = isEdit &&
        existing.isDebt &&
        (existing.paidAmount > 0 ||
            (existing.id != null &&
                (ref
                        .read(debtPendingAllocationsProvider)
                        .valueOrNull?[existing.id!]
                        ?.isNotEmpty ??
                    false)));

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (modalCtx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final dueDateFormatted = selectedDueDate != null
                ? DateFormatter.formatShort(selectedDueDate!)
                : 'Pilih Tanggal';

            return Container(
              padding: EdgeInsets.only(
                top: 20,
                left: 20,
                right: 20,
                bottom: MediaQuery.of(context).viewInsets.bottom + 24,
              ),
              decoration: BoxDecoration(
                color: AppColors.cardOf(context),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.grey.withValues(alpha: 0.3),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          isEdit
                              ? 'Edit Catatan'
                              : (selectedType == 'debt'
                                  ? 'Catat Utang'
                                  : 'Catat Piutang'),
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded, size: 20),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          onPressed: () => Navigator.pop(modalCtx),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // Tipe Selector (Utang vs Piutang)
                    if (!isBusiness) ...[
                      Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceOf(context),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                              color: AppColors.dividerOf(context)),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: InkWell(
                                onTap: () => setModalState(
                                    () => selectedType = 'debt'),
                                borderRadius: BorderRadius.circular(9),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      vertical: 8),
                                  decoration: BoxDecoration(
                                    color: selectedType == 'debt'
                                        ? AppColors.danger
                                            .withValues(alpha: 0.18)
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(9),
                                  ),
                                  child: Center(
                                    child: Text(
                                      'Utang (Saya Berutang)',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: selectedType == 'debt'
                                            ? FontWeight.bold
                                            : FontWeight.w500,
                                        color: selectedType == 'debt'
                                            ? AppColors.danger
                                            : AppColors.textSecondaryOf(
                                                context),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Expanded(
                              child: InkWell(
                                onTap: () => setModalState(
                                    () => selectedType = 'receivable'),
                                borderRadius: BorderRadius.circular(9),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      vertical: 8),
                                  decoration: BoxDecoration(
                                    color: selectedType == 'receivable'
                                        ? const Color(0xFF059669)
                                            .withValues(alpha: 0.18)
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(9),
                                  ),
                                  child: Center(
                                    child: Text(
                                      'Piutang (Orang Lain)',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: selectedType == 'receivable'
                                            ? FontWeight.bold
                                            : FontWeight.w500,
                                        color: selectedType == 'receivable'
                                            ? const Color(0xFF059669)
                                            : AppColors.textSecondaryOf(
                                                context),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],

                    // Judul / Keperluan & Nama Pihak (Row)
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Keperluan',
                                  style: AppTypography.labelSmall),
                              const SizedBox(height: 6),
                              TextField(
                                controller: titleCtrl,
                                decoration: InputDecoration(
                                  hintText: 'Misal: Pinjaman Motor',
                                  filled: true,
                                  fillColor: AppColors.surfaceOf(context),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: BorderSide(
                                        color: Theme.of(context)
                                            .dividerColor
                                            .withValues(alpha: 0.4)),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: BorderSide(
                                        color: Theme.of(context)
                                            .dividerColor
                                            .withValues(alpha: 0.4)),
                                  ),
                                  contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 14, vertical: 12),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                selectedType == 'debt'
                                    ? 'Pemberi Pinjaman'
                                    : 'Peminjam',
                                style: AppTypography.labelSmall,
                              ),
                              const SizedBox(height: 6),
                              TextField(
                                controller: personCtrl,
                                decoration: InputDecoration(
                                  hintText: 'Nama orang/bank',
                                  filled: true,
                                  fillColor: AppColors.surfaceOf(context),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: BorderSide(
                                        color: Theme.of(context)
                                            .dividerColor
                                            .withValues(alpha: 0.4)),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: BorderSide(
                                        color: Theme.of(context)
                                            .dividerColor
                                            .withValues(alpha: 0.4)),
                                  ),
                                  contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 14, vertical: 12),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Total Nominal & Sudah Dibayar
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Total Nominal',
                                  style: AppTypography.labelSmall),
                              const SizedBox(height: 6),
                              TextField(
                                controller: amountCtrl,
                                keyboardType: TextInputType.number,
                                decoration: InputDecoration(
                                  hintText: '0',
                                  prefixText: 'Rp ',
                                  filled: true,
                                  fillColor: AppColors.surfaceOf(context),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: BorderSide(
                                        color: Theme.of(context)
                                            .dividerColor
                                            .withValues(alpha: 0.4)),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: BorderSide(
                                        color: Theme.of(context)
                                            .dividerColor
                                            .withValues(alpha: 0.4)),
                                  ),
                                  contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 14, vertical: 12),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Sudah Dibayar',
                                  style: AppTypography.labelSmall),
                              const SizedBox(height: 6),
                              TextField(
                                controller: paidCtrl,
                                readOnly: hasLockedOrPaidOnEdit,
                                keyboardType: TextInputType.number,
                                decoration: InputDecoration(
                                  hintText: '0',
                                  prefixText: 'Rp ',
                                  suffixIcon: hasLockedOrPaidOnEdit
                                      ? const Icon(Icons.lock_outline_rounded,
                                          size: 16)
                                      : null,
                                  filled: true,
                                  fillColor: AppColors.surfaceOf(context),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: BorderSide(
                                        color: Theme.of(context)
                                            .dividerColor
                                            .withValues(alpha: 0.4)),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: BorderSide(
                                        color: Theme.of(context)
                                            .dividerColor
                                            .withValues(alpha: 0.4)),
                                  ),
                                  contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 14, vertical: 12),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (hasLockedOrPaidOnEdit) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Terkunci • Berubah otomatis saat Bayarkan Utang',
                        style: AppTypography.bodySmall.copyWith(
                          fontSize: 11,
                          color: AppColors.textSecondaryOf(context),
                        ),
                      ),
                    ],
                    if (!isEdit && selectedType == 'debt') ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFF38BDF8).withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: const Color(0xFF38BDF8).withValues(alpha: 0.3),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.lock_outline_rounded,
                                    size: 16, color: Color(0xFF0284C7)),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Sisihkan Dana Sekarang',
                                    style: AppTypography.labelMedium.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.textPrimaryOf(context),
                                    ),
                                  ),
                                ),
                                Switch.adaptive(
                                  value: reserveNow,
                                  activeTrackColor: AppColors.primary,
                                  onChanged: (v) =>
                                      setModalState(() => reserveNow = v),
                                ),
                              ],
                            ),
                            Text(
                              'Saldo dikunci • Belum masuk Riwayat',
                              style: AppTypography.bodySmall.copyWith(
                                fontSize: 11,
                                color: AppColors.textSecondaryOf(context),
                              ),
                            ),
                            if (reserveNow) ...[
                              const SizedBox(height: 10),
                              TextField(
                                controller: reserveCtrl,
                                keyboardType: TextInputType.number,
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                ],
                                decoration: InputDecoration(
                                  labelText: 'Nominal Disisihkan',
                                  prefixText: 'Rp ',
                                  filled: true,
                                  fillColor: AppColors.surfaceOf(context),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 10),
                                ),
                              ),
                              const SizedBox(height: 10),
                              Consumer(
                                builder: (_, cRef, _) {
                                  final accounts = cRef
                                          .watch(accountsWithBalanceProvider)
                                          .valueOrNull ??
                                      [];
                                  if (reserveAccountId == null &&
                                      accounts.isNotEmpty) {
                                    reserveAccountId = accounts.first.id;
                                  }
                                  return _DebtAccountSelectorChips(
                                    accounts: accounts,
                                    selectedAccountId: reserveAccountId,
                                    onSelect: (id) => setModalState(
                                        () => reserveAccountId = id),
                                  );
                                },
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),

                    // Tanggal Jatuh Tempo
                    Text('Jatuh Tempo (Opsional)',
                        style: AppTypography.labelSmall),
                    const SizedBox(height: 6),
                    InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () async {
                        final now = DateTime.now();
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: selectedDueDate ??
                              now.add(const Duration(days: 30)),
                          firstDate: DateTime(2000),
                          lastDate: DateTime(2100),
                        );
                        if (picked != null) {
                          setModalState(() => selectedDueDate = picked);
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceOf(context),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                              color: Theme.of(context)
                                  .dividerColor
                                  .withValues(alpha: 0.4)),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.calendar_today_rounded,
                                    size: 16, color: AppColors.primaryDark),
                                const SizedBox(width: 10),
                                Text(
                                  dueDateFormatted,
                                  style: AppTypography.bodyMedium.copyWith(
                                    color: selectedDueDate != null
                                        ? AppColors.textPrimaryOf(context)
                                        : AppColors.textSecondaryOf(context),
                                    fontWeight: selectedDueDate != null
                                        ? FontWeight.w600
                                        : FontWeight.normal,
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                            if (selectedDueDate != null)
                              GestureDetector(
                                onTap: () {
                                  setModalState(() => selectedDueDate = null);
                                },
                                child: const Icon(Icons.close_rounded,
                                    size: 18, color: Colors.grey),
                              )
                            else
                              const Icon(Icons.chevron_right_rounded,
                                  size: 18, color: Colors.grey),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Catatan
                    Text('Catatan', style: AppTypography.labelSmall),
                    const SizedBox(height: 6),
                    TextField(
                      controller: noteCtrl,
                      decoration: InputDecoration(
                        hintText: 'Keterangan rekening/perjanjian (opsional)',
                        filled: true,
                        fillColor: AppColors.surfaceOf(context),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(
                              color: Theme.of(context)
                                  .dividerColor
                                  .withValues(alpha: 0.4)),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(
                              color: Theme.of(context)
                                  .dividerColor
                                  .withValues(alpha: 0.4)),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 12),
                      ),
                    ),
                    const SizedBox(height: 20),

                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.black,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () async {
                          final title = titleCtrl.text.trim();
                          if (title.isEmpty) return;

                          final total = CurrencyFormatter.parse(amountCtrl.text);
                          final paid = CurrencyFormatter.parse(paidCtrl.text);
                          final reserveAmt = reserveNow
                              ? CurrencyFormatter.parse(reserveCtrl.text)
                              : 0;
                          if (reserveNow && reserveAmt <= 0) {
                            AppSnackBar.showWarning(
                              context,
                              'Masukkan nominal dana yang ingin disisihkan.',
                            );
                            return;
                          }
                          if (reserveNow && reserveAccountId == null) {
                            AppSnackBar.showWarning(
                              context,
                              'Pilih rekening sumber dana terlebih dahulu.',
                            );
                            return;
                          }
                          final isSettled = paid >= total && total > 0;

                          final model = DebtModel(
                            id: existing?.id,
                            title: title,
                            personName: personCtrl.text.trim(),
                            type: selectedType,
                            totalAmount: total,
                            paidAmount: paid,
                            dueDate: selectedDueDate,
                            note: noteCtrl.text.trim().isEmpty ? null : noteCtrl.text.trim(),
                            isSettled: isSettled,
                            createdAt: existing?.createdAt ?? DateTime.now(),
                          );

                          final repo = ref.read(debtRepositoryProvider);
                          if (isEdit) {
                            await repo.updateDebt(model);
                          } else {
                            final newId = await repo.insertDebt(model);
                            if (selectedType == 'debt' &&
                                reserveNow &&
                                reserveAmt > 0 &&
                                reserveAccountId != null) {
                              await repo.allocateFundsForDebt(
                                debtId: newId,
                                accountId: reserveAccountId!,
                                amount: reserveAmt,
                                note: 'Sisihkan Cicilan: $title',
                              );
                            }
                          }

                          ref.read(debtRefreshProvider.notifier).state++;
                          ref.read(homeRefreshTriggerProvider.notifier).state++;
                          if (context.mounted) Navigator.pop(modalCtx);
                        },
                        child: Text(
                          isEdit ? 'Simpan Perubahan' : 'Simpan Catatan',
                          style: const TextStyle(
                            color: Colors.black,
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showAllocateDebtSheet(
    BuildContext context,
    DebtModel item, {
    int reservedTotal = 0,
  }) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (modalCtx) =>
          _DebtAllocateSheet(debt: item, reservedTotal: reservedTotal),
    );
  }

  void _showDebtHistorySheet(BuildContext context, DebtModel item) {
    if (item.id == null) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (modalCtx) => _DebtHistorySheet(debt: item),
    );
  }

  void _showRecordPaymentSheet(
    BuildContext context,
    DebtModel item, {
    List<DebtContributionDetail> pendingAllocs = const [],
  }) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (modalCtx) => _DebtPaymentSheet(
        debt: item,
        pendingAllocs: pendingAllocs,
      ),
    );
  }
}

class _DebtAccountSelectorChips extends StatelessWidget {
  final List<AccountWithBalance> accounts;
  final int? selectedAccountId;
  final ValueChanged<int> onSelect;

  const _DebtAccountSelectorChips({
    required this.accounts,
    required this.selectedAccountId,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (accounts.isEmpty) {
      return const Text(
        'Tidak ada akun tersedia.',
        style: TextStyle(fontSize: 12),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: accounts.map((acc) {
          final isSelected = selectedAccountId == acc.id;
          final accColor = ColorHelper.parseHex(acc.colorHex);

          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: InkWell(
              onTap: () => onSelect(acc.id),
              borderRadius: BorderRadius.circular(12),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: isSelected
                      ? AppColors.primary
                          .withValues(alpha: isDark ? 0.22 : 0.16)
                      : AppColors.surfaceOf(context),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isSelected
                        ? AppColors.primary
                        : Theme.of(context)
                            .dividerColor
                            .withValues(alpha: 0.4),
                    width: isSelected ? 1.5 : 1,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    BankLogoHelper.buildAccountBadge(
                      context: context,
                      accountName: acc.name,
                      accountColor: accColor,
                      logoKey: acc.logoKey,
                      iconCodePoint: acc.iconCodePoint,
                      size: 24,
                      iconSize: 13,
                      borderRadius: 6,
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          acc.name,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: isSelected
                                ? FontWeight.bold
                                : FontWeight.w500,
                            color: isSelected
                                ? (isDark
                                    ? AppColors.primary
                                    : AppColors.primaryDark)
                                : AppColors.textPrimaryOf(context),
                          ),
                        ),
                        Text(
                          CurrencyFormatter.format(acc.balance),
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.textSecondaryOf(context),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _DebtAllocateSheet extends ConsumerStatefulWidget {
  final DebtModel debt;
  final int reservedTotal;

  const _DebtAllocateSheet({
    required this.debt,
    required this.reservedTotal,
  });

  @override
  ConsumerState<_DebtAllocateSheet> createState() => _DebtAllocateSheetState();
}

class _DebtAllocateSheetState extends ConsumerState<_DebtAllocateSheet> {
  final _amountController = TextEditingController();
  final _noteController = TextEditingController();
  int? _selectedAccountId;
  bool _isSubmitting = false;

  int get _unreservedRemaining =>
      (widget.debt.remainingAmount - widget.reservedTotal)
          .clamp(0, widget.debt.remainingAmount);

  int get _parsedAmount =>
      int.tryParse(
          _amountController.text.replaceAll('.', '').replaceAll(',', '')) ??
      0;

  @override
  void initState() {
    super.initState();
    final initialAmt = _unreservedRemaining > 0
        ? _unreservedRemaining
        : widget.debt.remainingAmount;
    if (initialAmt > 0) {
      _amountController.text = initialAmt.toString();
    }
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accountsAsync = ref.watch(accountsWithBalanceProvider);
    final accounts = accountsAsync.valueOrNull ?? [];
    if (_selectedAccountId == null && accounts.isNotEmpty) {
      _selectedAccountId = accounts.first.id;
    }
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Material(
      color: Theme.of(context).cardColor,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 12, 20, bottomInset + 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Sisihkan Dana Cicilan',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          widget.debt.title,
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondaryOf(context),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 20),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Icon(Icons.lock_outline_rounded,
                      size: 14, color: Color(0xFF0284C7)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Terkunci di rekening • Belum masuk Riwayat',
                      style: AppTypography.bodySmall.copyWith(
                        fontSize: 11.5,
                        color: isDark
                            ? const Color(0xFF7DD3FC)
                            : const Color(0xFF0369A1),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text('Nominal Disisihkan', style: AppTypography.labelSmall),
              const SizedBox(height: 6),
              TextField(
                controller: _amountController,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                autofocus: true,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: '0',
                  prefixText: 'Rp ',
                  filled: true,
                  fillColor: AppColors.surfaceOf(context),
                  suffixIcon: _unreservedRemaining > 0
                      ? TextButton(
                          onPressed: () {
                            setState(() {
                              _amountController.text =
                                  _unreservedRemaining.toString();
                            });
                          },
                          child: Text(
                            'Penuhi Sisa',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: isDark
                                  ? AppColors.primary
                                  : AppColors.primaryDark,
                            ),
                          ),
                        )
                      : null,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(
                      color:
                          Theme.of(context).dividerColor.withValues(alpha: 0.4),
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(
                      color:
                          Theme.of(context).dividerColor.withValues(alpha: 0.4),
                    ),
                  ),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                ),
              ),
              const SizedBox(height: 14),
              Text('Kunci dari Rekening / Dompet',
                  style: AppTypography.labelSmall),
              const SizedBox(height: 8),
              accountsAsync.when(
                data: (accs) {
                  if (_selectedAccountId == null && accs.isNotEmpty) {
                    _selectedAccountId = accs.first.id;
                  }
                  final selectedAcc = accs
                      .where((a) => a.id == _selectedAccountId)
                      .firstOrNull;
                  final isExceeding = selectedAcc != null &&
                      _parsedAmount > 0 &&
                      _parsedAmount > selectedAcc.balance;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _DebtAccountSelectorChips(
                        accounts: accs,
                        selectedAccountId: _selectedAccountId,
                        onSelect: (id) =>
                            setState(() => _selectedAccountId = id),
                      ),
                      if (isExceeding) ...[
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            const Icon(Icons.warning_amber_rounded,
                                size: 14, color: AppColors.danger),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                'Saldo siap pakai "${selectedAcc.name}" kurang (${CurrencyFormatter.format(selectedAcc.balance)})',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: AppColors.danger,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  );
                },
                loading: () => const SizedBox(
                  height: 28,
                  child: Center(
                    child: Text('Memuat akun...', style: TextStyle(fontSize: 12)),
                  ),
                ),
                error: (e, _) => AppErrorView(
                  compact: true,
                  title: 'Gagal memuat akun',
                  message: '$e',
                  onRetry: () => ref.invalidate(accountsWithBalanceProvider),
                ),
              ),
              const SizedBox(height: 14),
              Text('Catatan (Opsional)', style: AppTypography.labelSmall),
              const SizedBox(height: 6),
              TextField(
                controller: _noteController,
                decoration: InputDecoration(
                  hintText: 'Contoh: Sisihkan cicilan bulan ini',
                  filled: true,
                  fillColor: AppColors.surfaceOf(context),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(
                      color:
                          Theme.of(context).dividerColor.withValues(alpha: 0.4),
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(
                      color:
                          Theme.of(context).dividerColor.withValues(alpha: 0.4),
                    ),
                  ),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton.icon(
                  onPressed: _isSubmitting ? null : _submit,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.black,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: _isSubmitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.black,
                          ),
                        )
                      : const Icon(Icons.lock_outline_rounded, size: 18),
                  label: const Text(
                    'Sisihkan & Kunci Dana',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                      color: Colors.black,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _submit() async {
    final amount = _parsedAmount;
    if (amount <= 0) {
      AppSnackBar.showWarning(
        context,
        'Masukkan nominal yang disisihkan lebih dari Rp 0.',
      );
      return;
    }
    if (_selectedAccountId == null || widget.debt.id == null) {
      AppSnackBar.showWarning(
        context,
        'Pilih dompet / rekening terlebih dahulu.',
      );
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      final accounts = ref.read(accountsWithBalanceProvider).valueOrNull ?? [];
      final chosenAcc =
          accounts.where((a) => a.id == _selectedAccountId).firstOrNull;
      if (chosenAcc != null && amount > chosenAcc.balance) {
        final proceed = await AppDialog.confirm(
          context,
          type: AppDialogType.warning,
          icon: Icons.account_balance_wallet_outlined,
          title: 'Saldo Siap Pakai Kurang',
          message:
              '${CurrencyFormatter.format(amount)} melebihi saldo "${chosenAcc.name}" (${CurrencyFormatter.format(chosenAcc.balance)}). Tetap sisihkan?',
          confirmLabel: 'Tetap Sisihkan',
          cancelLabel: 'Batal',
          isDestructive: false,
        );
        if (proceed != true) {
          setState(() => _isSubmitting = false);
          return;
        }
      }

      await ref.read(debtRepositoryProvider).allocateFundsForDebt(
            debtId: widget.debt.id!,
            accountId: _selectedAccountId!,
            amount: amount,
            note: _noteController.text.trim().isEmpty
                ? null
                : _noteController.text.trim(),
          );

      ref.read(debtRefreshProvider.notifier).state++;
      ref.read(homeRefreshTriggerProvider.notifier).state++;

      if (mounted) {
        AppSnackBar.showSuccess(
          context,
          '${CurrencyFormatter.format(amount)} dikunci di Cicilan Utang (saldo fisik tetap utuh).',
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(context, 'Gagal menyisihkan dana: $e');
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }
}

class _DebtPaymentSheet extends ConsumerStatefulWidget {
  final DebtModel debt;
  final List<DebtContributionDetail> pendingAllocs;

  const _DebtPaymentSheet({
    required this.debt,
    this.pendingAllocs = const [],
  });

  @override
  ConsumerState<_DebtPaymentSheet> createState() => _DebtPaymentSheetState();
}

class _DebtPaymentSheetState extends ConsumerState<_DebtPaymentSheet> {
  final _amountController = TextEditingController();
  final _noteController = TextEditingController();
  int? _selectedAccountId;
  bool _useAllocatedFunds = false;
  bool _isSubmitting = false;

  int get _reservedTotal =>
      widget.pendingAllocs.fold<int>(0, (sum, e) => sum + e.amount);

  @override
  void initState() {
    super.initState();
    _useAllocatedFunds = widget.debt.isDebt && _reservedTotal > 0;
    if (_useAllocatedFunds) {
      final defaultAmt = _reservedTotal < widget.debt.remainingAmount
          ? _reservedTotal
          : widget.debt.remainingAmount;
      if (defaultAmt > 0) {
        _amountController.text = defaultAmt.toString();
      }
    } else if (widget.debt.remainingAmount > 0) {
      _amountController.text = widget.debt.remainingAmount.toString();
    }
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  int get _parsedAmount =>
      int.tryParse(
          _amountController.text.replaceAll('.', '').replaceAll(',', '')) ??
      0;

  @override
  Widget build(BuildContext context) {
    final accountsAsync = ref.watch(accountsWithBalanceProvider);
    final accounts = accountsAsync.valueOrNull ?? [];
    if (_selectedAccountId == null && accounts.isNotEmpty) {
      _selectedAccountId = accounts.first.id;
    }
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isDebt = widget.debt.isDebt;
    final hasReserved = isDebt && _reservedTotal > 0;

    return Material(
      color: Theme.of(context).cardColor,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 12, 20, bottomInset + 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top drag indicator
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isDebt ? 'Bayar Utang' : 'Terima Piutang',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          widget.debt.title,
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondaryOf(context),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: (isDebt ? AppColors.danger : AppColors.tertiary)
                          .withValues(alpha: isDark ? 0.2 : 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'Sisa ${CurrencyFormatter.format(widget.debt.remainingAmount)}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: isDebt
                            ? AppColors.danger
                            : const Color(0xFF059669),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 20),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              if (hasReserved) ...[
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceOf(context),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.dividerOf(context)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: () {
                            setState(() {
                              _useAllocatedFunds = true;
                              final defaultAmt =
                                  _reservedTotal < widget.debt.remainingAmount
                                      ? _reservedTotal
                                      : widget.debt.remainingAmount;
                              _amountController.text = defaultAmt.toString();
                            });
                          },
                          borderRadius: BorderRadius.circular(9),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            decoration: BoxDecoration(
                              color: _useAllocatedFunds
                                  ? AppColors.primary.withValues(alpha: 0.22)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: Center(
                              child: Text(
                                'Dana Disisihkan (${CurrencyFormatter.format(_reservedTotal)})',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: _useAllocatedFunds
                                      ? FontWeight.bold
                                      : FontWeight.w500,
                                  color: _useAllocatedFunds
                                      ? (isDark
                                          ? AppColors.primary
                                          : AppColors.primaryDark)
                                      : AppColors.textSecondaryOf(context),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: InkWell(
                          onTap: () {
                            setState(() {
                              _useAllocatedFunds = false;
                              _amountController.text =
                                  widget.debt.remainingAmount.toString();
                            });
                          },
                          borderRadius: BorderRadius.circular(9),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            decoration: BoxDecoration(
                              color: !_useAllocatedFunds
                                  ? AppColors.primary.withValues(alpha: 0.22)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: Center(
                              child: Text(
                                'Bayar Langsung',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: !_useAllocatedFunds
                                      ? FontWeight.bold
                                      : FontWeight.w500,
                                  color: !_useAllocatedFunds
                                      ? (isDark
                                          ? AppColors.primary
                                          : AppColors.primaryDark)
                                      : AppColors.textSecondaryOf(context),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
              ],

              // Input Nominal dengan tombol 'Lunasi' / 'Pakai Semua'
              Text(
                isDebt ? 'Nominal Dibayar' : 'Nominal Diterima',
                style: AppTypography.labelSmall,
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _amountController,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                autofocus: true,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: '0',
                  prefixText: 'Rp ',
                  filled: true,
                  fillColor: AppColors.surfaceOf(context),
                  suffixIcon: widget.debt.remainingAmount > 0
                      ? TextButton(
                          onPressed: () {
                            setState(() {
                              final targetAmt = _useAllocatedFunds
                                  ? (_reservedTotal < widget.debt.remainingAmount
                                      ? _reservedTotal
                                      : widget.debt.remainingAmount)
                                  : widget.debt.remainingAmount;
                              _amountController.text = targetAmt.toString();
                            });
                          },
                          child: Text(
                            _useAllocatedFunds ? 'Pakai Semua' : 'Lunasi',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: isDark
                                  ? AppColors.primary
                                  : AppColors.primaryDark,
                            ),
                          ),
                        )
                      : null,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(
                        color: Theme.of(context)
                            .dividerColor
                            .withValues(alpha: 0.4)),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(
                        color: Theme.of(context)
                            .dividerColor
                            .withValues(alpha: 0.4)),
                  ),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                ),
              ),
              const SizedBox(height: 14),

              if (_useAllocatedFunds) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF38BDF8).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: const Color(0xFF38BDF8).withValues(alpha: 0.35),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Sumber Dana Terkunci',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF0284C7),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        widget.pendingAllocs
                            .map((e) =>
                                '• ${e.accountName}: ${CurrencyFormatter.format(e.amount)}')
                            .join('\n'),
                        style: AppTypography.bodySmall.copyWith(
                          color: AppColors.textPrimaryOf(context),
                        ),
                      ),
                      if (_parsedAmount > _reservedTotal) ...[
                        const SizedBox(height: 6),
                        Text(
                          'Nominal melebihi total dana yang disisihkan (${CurrencyFormatter.format(_reservedTotal)}).',
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.danger,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ] else ...[
                // Pilih Rekening / Dompet Sumber (Horizontal Card Selector)
                Text(
                  isDebt ? 'Sumber Saldo' : 'Tujuan Saldo',
                  style: AppTypography.labelSmall,
                ),
                const SizedBox(height: 8),
                accountsAsync.when(
                  data: (accs) {
                    if (accs.isEmpty) {
                      return const Text('Tidak ada akun tersedia.',
                          style: TextStyle(fontSize: 12));
                    }
                    if (_selectedAccountId == null ||
                        !accs.any((a) => a.id == _selectedAccountId)) {
                      _selectedAccountId = accs.first.id;
                    }

                    final selectedAcc = accs
                        .where((a) => a.id == _selectedAccountId)
                        .firstOrNull;
                    final isExceeding = isDebt &&
                        selectedAcc != null &&
                        _parsedAmount > 0 &&
                        _parsedAmount > selectedAcc.balance;

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _DebtAccountSelectorChips(
                          accounts: accs,
                          selectedAccountId: _selectedAccountId,
                          onSelect: (id) =>
                              setState(() => _selectedAccountId = id),
                        ),
                        if (isExceeding) ...[
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              const Icon(Icons.warning_amber_rounded,
                                  size: 14, color: AppColors.danger),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  'Saldo "${selectedAcc.name}" kurang (${CurrencyFormatter.format(selectedAcc.balance)})',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: AppColors.danger,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    );
                  },
                  loading: () => const SizedBox(
                    height: 28,
                    child: Center(
                      child:
                          Text('Memuat akun...', style: TextStyle(fontSize: 12)),
                    ),
                  ),
                  error: (e, _) => AppErrorView(
                  compact: true,
                  title: 'Gagal memuat akun',
                  message: '$e',
                  onRetry: () => ref.invalidate(accountsWithBalanceProvider),
                ),
                ),
              ],
              const SizedBox(height: 14),

              // Catatan
              Text('Catatan', style: AppTypography.labelSmall),
              const SizedBox(height: 6),
              TextField(
                controller: _noteController,
                decoration: InputDecoration(
                  hintText: 'Keterangan (opsional)',
                  filled: true,
                  fillColor: AppColors.surfaceOf(context),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(
                        color: Theme.of(context)
                            .dividerColor
                            .withValues(alpha: 0.4)),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(
                        color: Theme.of(context)
                            .dividerColor
                            .withValues(alpha: 0.4)),
                  ),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                ),
              ),
              const SizedBox(height: 20),

              // Submit Button
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  onPressed: _isSubmitting ? null : _submit,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.black,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: _isSubmitting
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.black,
                          ),
                        )
                      : Text(
                          _useAllocatedFunds
                              ? 'Bayarkan Utang & Masuk Riwayat'
                              : (isDebt
                                  ? 'Bayar & Potong Saldo'
                                  : 'Terima & Tambah Saldo'),
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: Colors.black,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _submit() async {
    final amount = _parsedAmount;
    if (amount <= 0) {
      AppSnackBar.showWarning(
        context,
        'Masukkan nominal pembayaran lebih dari Rp 0.',
      );
      return;
    }

    if (_useAllocatedFunds) {
      if (amount > _reservedTotal) {
        AppSnackBar.showWarning(
          context,
          'Nominal melebihi dana yang disisihkan (${CurrencyFormatter.format(_reservedTotal)}).',
        );
        return;
      }

      setState(() => _isSubmitting = true);
      try {
        await ref.read(debtRepositoryProvider).realizePaymentFromAllocation(
              debtId: widget.debt.id!,
              amount: amount,
              note: _noteController.text.trim().isEmpty
                  ? null
                  : _noteController.text.trim(),
            );

        ref.read(debtRefreshProvider.notifier).state++;
        ref.read(homeRefreshTriggerProvider.notifier).state++;

        if (mounted) {
          AppSnackBar.showSuccess(
            context,
            'Utang "${widget.debt.title}" dibayarkan & dicatat ke Riwayat!',
          );
          Navigator.pop(context);
        }
      } catch (e) {
        if (mounted) {
          AppSnackBar.showError(context, 'Gagal membayarkan utang: $e');
        }
      } finally {
        if (mounted) setState(() => _isSubmitting = false);
      }
      return;
    }

    if (_selectedAccountId == null) {
      AppSnackBar.showWarning(
        context,
        'Pilih dompet / rekening terlebih dahulu.',
      );
      return;
    }

    setState(() => _isSubmitting = true);

    try {
      final accounts = ref.read(accountsWithBalanceProvider).valueOrNull ?? [];
      final chosenAcc =
          accounts.where((a) => a.id == _selectedAccountId).firstOrNull;

      if (widget.debt.isDebt && chosenAcc != null && amount > chosenAcc.balance) {
        final proceed = await AppDialog.confirm(
          context,
          type: AppDialogType.warning,
          icon: Icons.account_balance_wallet_outlined,
          title: 'Saldo Bebas Kurang',
          message:
              '${CurrencyFormatter.format(amount)} melebihi saldo "${chosenAcc.name}" (${CurrencyFormatter.format(chosenAcc.balance)}). Tetap bayar?',
          confirmLabel: 'Tetap Lanjutkan',
          cancelLabel: 'Batal',
          isDestructive: false,
        );

        if (proceed != true) {
          setState(() => _isSubmitting = false);
          return;
        }
      }

      await ref.read(debtRepositoryProvider).recordPayment(
            widget.debt.id!,
            amount,
            accountId: _selectedAccountId,
            note: _noteController.text.trim().isEmpty
                ? null
                : _noteController.text.trim(),
          );

      ref.read(debtRefreshProvider.notifier).state++;
      ref.read(homeRefreshTriggerProvider.notifier).state++;

      if (mounted) {
        AppSnackBar.showSuccess(
          context,
          widget.debt.isDebt
              ? 'Pembayaran "${widget.debt.title}" berhasil dicatat!'
              : 'Penerimaan "${widget.debt.title}" berhasil dicatat!',
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(
          context,
          'Gagal mencatat pembayaran: $e',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }
}

class _DebtHistorySheet extends ConsumerWidget {
  final DebtModel debt;

  const _DebtHistorySheet({required this.debt});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final historyAsync = ref.watch(debtContributionHistoryProvider(debt.id!));
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Material(
      color: Theme.of(context).cardColor,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.78,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Riwayat Cicilan & Alokasi',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          debt.title,
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondaryOf(context),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 20),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Flexible(
                child: historyAsync.when(
                  data: (items) {
                    if (items.isEmpty) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 32),
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.history_rounded,
                                size: 42,
                                color: AppColors.textSecondaryOf(context)
                                    .withValues(alpha: 0.4),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Belum ada riwayat cicilan atau dana disisihkan.',
                                textAlign: TextAlign.center,
                                style: AppTypography.bodySmall.copyWith(
                                  color: AppColors.textSecondaryOf(context),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }

                    final pending = items.where((e) => !e.isRealized).toList();
                    final realized = items.where((e) => e.isRealized).toList();

                    return SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (pending.isNotEmpty) ...[
                            Text(
                              'DANA TERKUNCI (BELUM DIBAYAR)',
                              style: AppTypography.labelSmall.copyWith(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF0284C7),
                                letterSpacing: 0.6,
                              ),
                            ),
                            const SizedBox(height: 8),
                            ...pending.map((entry) {
                              final accColor =
                                  ColorHelper.parseHex(entry.accountColorHex);
                              return Container(
                                margin: const EdgeInsets.only(bottom: 8),
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF38BDF8)
                                      .withValues(alpha: isDark ? 0.12 : 0.08),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: const Color(0xFF38BDF8)
                                        .withValues(alpha: 0.35),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    BankLogoHelper.buildAccountBadge(
                                      context: context,
                                      accountName: entry.accountName,
                                      accountColor: accColor,
                                      logoKey: entry.accountLogoKey,
                                      iconCodePoint: entry.accountIconCodePoint,
                                      size: 34,
                                      iconSize: 18,
                                      borderRadius: 10,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            CurrencyFormatter.format(
                                                entry.amount),
                                            style: AppTypography.titleSmall
                                                .copyWith(
                                              fontWeight: FontWeight.w700,
                                              color:
                                                  AppColors.textPrimaryOf(context),
                                            ),
                                          ),
                                          Text(
                                            '${entry.accountName} • ${DateFormatter.formatShort(entry.date)}',
                                            style:
                                                AppTypography.bodySmall.copyWith(
                                              fontSize: 11,
                                              color: AppColors.textSecondaryOf(
                                                  context),
                                            ),
                                          ),
                                          if (entry.note != null &&
                                              entry.note!.trim().isNotEmpty)
                                            Text(
                                              entry.note!,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: AppTypography.bodySmall
                                                  .copyWith(
                                                fontSize: 11,
                                                color: AppColors.textSecondaryOf(
                                                    context),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: () async {
                                        final confirmed =
                                            await AppDialog.confirm(
                                          context,
                                          type: AppDialogType.warning,
                                          icon: Icons.lock_open_rounded,
                                          title: 'Batalkan Alokasi Dana?',
                                          message:
                                              'Dana ${CurrencyFormatter.format(entry.amount)} akan dilepas kembali ke saldo siap pakai "${entry.accountName}".',
                                          confirmLabel: 'Batalkan Alokasi',
                                          cancelLabel: 'Tutup',
                                          isDestructive: true,
                                        );
                                        if (confirmed != true) return;

                                        await ref
                                            .read(debtRepositoryProvider)
                                            .cancelPendingAllocation(entry.id);
                                        ref
                                            .read(debtRefreshProvider.notifier)
                                            .state++;
                                        ref
                                            .read(homeRefreshTriggerProvider
                                                .notifier)
                                            .state++;

                                        if (context.mounted) {
                                          AppSnackBar.showSuccess(
                                            context,
                                            'Alokasi ${CurrencyFormatter.format(entry.amount)} dikembalikan ke saldo siap pakai.',
                                          );
                                        }
                                      },
                                      style: TextButton.styleFrom(
                                        foregroundColor: AppColors.danger,
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 6),
                                        minimumSize: Size.zero,
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                      ),
                                      child: const Text(
                                        'Batalkan',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }),
                            const SizedBox(height: 12),
                          ],
                          if (realized.isNotEmpty) ...[
                            Text(
                              'PEMBAYARAN SELESAI',
                              style: AppTypography.labelSmall.copyWith(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.tertiary,
                                letterSpacing: 0.6,
                              ),
                            ),
                            const SizedBox(height: 8),
                            ...realized.map((entry) {
                              final accColor =
                                  ColorHelper.parseHex(entry.accountColorHex);
                              return Container(
                                margin: const EdgeInsets.only(bottom: 8),
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: AppColors.surfaceOf(context),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                      color: AppColors.dividerOf(context)),
                                ),
                                child: Row(
                                  children: [
                                    BankLogoHelper.buildAccountBadge(
                                      context: context,
                                      accountName: entry.accountName,
                                      accountColor: accColor,
                                      logoKey: entry.accountLogoKey,
                                      iconCodePoint: entry.accountIconCodePoint,
                                      size: 34,
                                      iconSize: 18,
                                      borderRadius: 10,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            CurrencyFormatter.format(
                                                entry.amount),
                                            style: AppTypography.titleSmall
                                                .copyWith(
                                              fontWeight: FontWeight.w700,
                                              color:
                                                  AppColors.textPrimaryOf(context),
                                            ),
                                          ),
                                          Text(
                                            '${entry.accountName} • ${DateFormatter.formatShort(entry.date)}',
                                            style:
                                                AppTypography.bodySmall.copyWith(
                                              fontSize: 11,
                                              color: AppColors.textSecondaryOf(
                                                  context),
                                            ),
                                          ),
                                          if (entry.note != null &&
                                              entry.note!.trim().isNotEmpty)
                                            Text(
                                              entry.note!,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: AppTypography.bodySmall
                                                  .copyWith(
                                                fontSize: 11,
                                                color: AppColors.textSecondaryOf(
                                                    context),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: AppColors.tertiary
                                            .withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: const Text(
                                        'Terbayar',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.tertiary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }),
                          ],
                        ],
                      ),
                    );
                  },
                  loading: () => const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(
                      child:
                          CircularProgressIndicator(color: AppColors.primary),
                    ),
                  ),
                  error: (e, _) => AppErrorView(
                    compact: true,
                    title: 'Gagal memuat riwayat cicilan',
                    message: '$e',
                    onRetry: () => ref.read(debtRefreshProvider.notifier).state++,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

