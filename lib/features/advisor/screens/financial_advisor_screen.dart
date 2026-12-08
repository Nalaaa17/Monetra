import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_typography.dart';
import '../../../core/router/app_router.dart';
import '../../../core/utils/color_helper.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/icon_helper.dart';
import '../../../data/services/financial_advisor_service.dart';
import '../../../shared/widgets/app_error_view.dart';
import '../../../shared/widgets/app_shimmer.dart';
import '../../history/providers/history_providers.dart';
import '../../home/providers/home_providers.dart';
import '../providers/advisor_provider.dart';

class FinancialAdvisorScreen extends ConsumerStatefulWidget {
  const FinancialAdvisorScreen({super.key});

  @override
  ConsumerState<FinancialAdvisorScreen> createState() =>
      _FinancialAdvisorScreenState();
}

class _FinancialAdvisorScreenState
    extends ConsumerState<FinancialAdvisorScreen> {
  final _purchaseCtrl = TextEditingController();

  @override
  void dispose() {
    _purchaseCtrl.dispose();
    super.dispose();
  }

  int get _parsedPurchase =>
      int.tryParse(_purchaseCtrl.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;

  void _navigateToAlertTarget(BuildContext context, AdvisorAlertItem alert) {
    if (alert.route == AppRouter.history) {
      ref.read(historyFilterProvider.notifier).state = HistoryFilter(
        categoryId: alert.categoryId,
      );
      context.go(AppRouter.history);
      return;
    }
    if (alert.route == AppRouter.goals || alert.route == AppRouter.reports) {
      context.go(alert.route);
      return;
    }
    context.push(alert.route);
  }

  @override
  Widget build(BuildContext context) {
    final advisorAsync = ref.watch(financialAdvisorProvider);

    return Scaffold(
      backgroundColor: AppColors.surfaceOf(context),
      appBar: AppBar(
        title: Text(
          'Smart Advisor',
          style: AppTypography.titleLarge.copyWith(
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimaryOf(context),
          ),
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          IconButton(
            tooltip: 'Muat Ulang',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () {
              ref.read(homeRefreshTriggerProvider.notifier).state++;
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        color: AppColors.primary,
        onRefresh: () async {
          ref.read(homeRefreshTriggerProvider.notifier).state++;
          final f = ref.refresh(financialAdvisorProvider.future);
          await f;
        },
        child: advisorAsync.when(
          data: (report) => ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
            children: [
              _buildHeroAdvisorCard(context, report),
              const SizedBox(height: 16),
              if (report.alerts.isNotEmpty) ...[
                _buildAlertsSection(context, report.alerts),
                const SizedBox(height: 16),
              ],
              _buildPurchaseCheckCard(context, report),
              const SizedBox(height: 16),
              _buildTopCategoriesCard(context, report),
            ],
          ),
          loading: () => ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
            children: const [
              HeroCardSkeleton(height: 175),
              SizedBox(height: 16),
              TransactionListSkeleton(),
            ],
          ),
          error: (err, _) => AppErrorView(
            title: 'Gagal memuat Smart Advisor',
            message: '$err',
            onRetry: () {
              ref.read(homeRefreshTriggerProvider.notifier).state++;
            },
          ),
        ),
      ),
    );
  }

  Widget _buildHeroAdvisorCard(
    BuildContext context,
    FinancialAdvisorReport report,
  ) {
    final Color statusColor;
    switch (report.healthStatus) {
      case AdvisorHealthStatus.sehat:
        statusColor = AppColors.tertiary;
        break;
      case AdvisorHealthStatus.waspada:
        statusColor = AppColors.primary;
        break;
      case AdvisorHealthStatus.ketat:
        statusColor = AppColors.danger;
        break;
    }

    final ratioLabel = report.isBusiness ? 'Margin Laba' : 'Rasio Tabung';
    final ratioVal = report.isBusiness
        ? report.businessProfitMarginPercent
        : report.savingsRatioPercent;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFF161A23),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.16),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  report.isBusiness
                      ? 'Batas Operasional / Hari'
                      : 'Batas Aman Hari Ini',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.bodySmall.copyWith(
                    color: Colors.white70,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: statusColor.withValues(alpha: 0.5)),
                ),
                child: Text(
                  'Skor ${report.cashHealthScore} • ${report.healthLabel}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: statusColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              CurrencyFormatter.format(report.safeToSpendPerDay),
              style: AppTypography.headlineLarge.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 30,
                letterSpacing: -0.5,
              ),
            ),
          ),
          if (report.upcomingCommitments > 0) ...[
            const SizedBox(height: 4),
            Text(
              'Setelah cadangan tempo ${CurrencyFormatter.format(report.upcomingCommitments)} (${report.remainingDaysInMonth} hari tersisa)',
              style: AppTypography.labelSmall.copyWith(
                fontSize: 11,
                color: Colors.white54,
              ),
            ),
          ],
          const SizedBox(height: 14),
          Container(height: 1, color: Colors.white.withValues(alpha: 0.08)),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _buildHeroMetric(
                  label: ratioLabel,
                  value: '${ratioVal.toStringAsFixed(0)}%',
                  valueColor: ratioVal >= 0 ? AppColors.tertiary : AppColors.danger,
                ),
              ),
              Expanded(
                child: _buildHeroMetric(
                  label: 'Rata2/Hari',
                  value: CurrencyFormatter.format(report.dailyAverageThisMonth),
                ),
              ),
              Expanded(
                child: _buildHeroMetric(
                  label: 'Bln Lalu/Hari',
                  value: CurrencyFormatter.format(report.dailyAverageLastMonth),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHeroMetric({
    required String label,
    required String value,
    Color valueColor = Colors.white,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 10.5,
            color: Colors.white.withValues(alpha: 0.58),
          ),
        ),
        const SizedBox(height: 3),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: valueColor,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAlertsSection(
    BuildContext context,
    List<AdvisorAlertItem> alerts,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Peringatan Dini',
          style: AppTypography.titleSmall.copyWith(
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimaryOf(context),
          ),
        ),
        const SizedBox(height: 8),
        ...alerts.map((alert) {
          final accent = alert.isCritical ? AppColors.danger : AppColors.primaryDark;
          final IconData icon;
          switch (alert.type) {
            case AdvisorAlertType.budgetBurnRate:
              icon = Icons.local_fire_department_rounded;
              break;
            case AdvisorAlertType.dueDebtOrRecurring:
              icon = Icons.schedule_rounded;
              break;
            case AdvisorAlertType.categorySpike:
              icon = Icons.trending_up_rounded;
              break;
            case AdvisorAlertType.behindGoal:
              icon = Icons.track_changes_rounded;
              break;
          }

          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.cardOf(context),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: accent.withValues(alpha: alert.isCritical ? 0.35 : 0.25),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(icon, size: 17, color: accent),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    alert.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.bodySmall.copyWith(
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimaryOf(context),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: () => _navigateToAlertTarget(context, alert),
                  style: TextButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.black,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(9),
                    ),
                  ),
                  child: Text(
                    alert.actionLabel,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.black,
                    ),
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  Widget _buildPurchaseCheckCard(
    BuildContext context,
    FinancialAdvisorReport report,
  ) {
    final amount = _parsedPurchase;
    final check = amount > 0 ? report.evaluatePurchase(amount) : null;

    Color verdictColor = AppColors.tertiary;
    String verdictLabel = '';
    if (check != null) {
      switch (check.verdict) {
        case PurchaseVerdict.aman:
          verdictColor = AppColors.tertiary;
          verdictLabel = 'Aman';
          break;
        case PurchaseVerdict.mepet:
          verdictColor = AppColors.primaryDark;
          verdictLabel = 'Mepet';
          break;
        case PurchaseVerdict.tunda:
          verdictColor = AppColors.danger;
          verdictLabel = 'Tunda Dulu';
          break;
      }
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.cardOf(context),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.dividerOf(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Aman Beli Gak?',
            style: AppTypography.titleSmall.copyWith(
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimaryOf(context),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _purchaseCtrl,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              prefixText: 'Rp ',
              hintText: 'Masukkan nominal rencana belanja',
              filled: true,
              fillColor: AppColors.surfaceOf(context),
              suffixIcon: amount > 0
                  ? IconButton(
                      icon: const Icon(Icons.close_rounded, size: 18),
                      onPressed: () {
                        _purchaseCtrl.clear();
                        setState(() {});
                      },
                    )
                  : null,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: AppColors.dividerOf(context)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: AppColors.dividerOf(context)),
              ),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            ),
          ),
          if (check != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: verdictColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: verdictColor,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      verdictLabel,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Batas harian jadi ${CurrencyFormatter.format(check.newSafeToSpend)}/hr (turun ${CurrencyFormatter.format(check.deltaPerDay)})',
                      style: AppTypography.bodySmall.copyWith(
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimaryOf(context),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTopCategoriesCard(
    BuildContext context,
    FinancialAdvisorReport report,
  ) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.cardOf(context),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.dividerOf(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Top 3 Pengeluaran Bulan Ini',
            style: AppTypography.titleSmall.copyWith(
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimaryOf(context),
            ),
          ),
          const SizedBox(height: 12),
          if (report.topCategories.isEmpty)
            Text(
              'Belum ada pengeluaran bulan ini.',
              style: AppTypography.bodySmall.copyWith(
                color: AppColors.textSecondaryOf(context),
              ),
            )
          else
            ...report.topCategories.map((cat) {
              final color = ColorHelper.parseHex(cat.colorHex);
              final icon = IconHelper.getIcon(cat.iconCodePoint);
              final pct = cat.percentage.clamp(0.0, 100.0);

              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Icon(icon, size: 16, color: color),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            cat.categoryName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.bodyMedium.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Text(
                          '${CurrencyFormatter.format(cat.totalAmount)} • ${pct.round()}%',
                          style: AppTypography.labelSmall.copyWith(
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimaryOf(context),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: pct / 100,
                        minHeight: 5,
                        backgroundColor: AppColors.dividerOf(context),
                        valueColor: AlwaysStoppedAnimation<Color>(color),
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }
}
