import '../../core/router/app_router.dart';
import '../../core/utils/currency_formatter.dart';
import '../models/category_budget.dart';
import '../models/debt_model.dart';
import '../repositories/account_repository.dart';
import '../repositories/budget_repository.dart';
import '../repositories/debt_repository.dart';
import '../repositories/goal_repository.dart';
import '../repositories/recurring_transaction_repository.dart';
import '../repositories/report_repository.dart';

enum AdvisorHealthStatus { sehat, waspada, ketat }

enum AdvisorAlertType {
  budgetBurnRate,
  dueDebtOrRecurring,
  categorySpike,
  behindGoal,
}

enum PurchaseVerdict { aman, mepet, tunda }

class AdvisorAlertItem {
  final AdvisorAlertType type;
  final String title;
  final String actionLabel;
  final String route;
  final int? categoryId;
  final bool isCritical;

  const AdvisorAlertItem({
    required this.type,
    required this.title,
    required this.actionLabel,
    required this.route,
    this.categoryId,
    this.isCritical = false,
  });
}

class PurchaseCheckResult {
  final PurchaseVerdict verdict;
  final int newSafeToSpend;
  final int deltaPerDay;

  const PurchaseCheckResult({
    required this.verdict,
    required this.newSafeToSpend,
    required this.deltaPerDay,
  });
}

class FinancialAdvisorReport {
  final int safeToSpendPerDay;
  final int availableAfterCommitments;
  final int remainingDaysInMonth;
  final int dailyFreeBalance;
  final int upcomingCommitments;
  final int cashHealthScore;
  final AdvisorHealthStatus healthStatus;
  final double savingsRatioPercent;
  final int dailyAverageThisMonth;
  final int dailyAverageLastMonth;
  final int thisMonthIncome;
  final int thisMonthExpense;
  final int netCashflow;
  final double businessProfitMarginPercent;
  final List<AdvisorAlertItem> alerts;
  final List<CategoryExpenseShare> topCategories;
  final bool isBusiness;

  const FinancialAdvisorReport({
    required this.safeToSpendPerDay,
    required this.availableAfterCommitments,
    required this.remainingDaysInMonth,
    required this.dailyFreeBalance,
    required this.upcomingCommitments,
    required this.cashHealthScore,
    required this.healthStatus,
    required this.savingsRatioPercent,
    required this.dailyAverageThisMonth,
    required this.dailyAverageLastMonth,
    required this.thisMonthIncome,
    required this.thisMonthExpense,
    required this.netCashflow,
    required this.businessProfitMarginPercent,
    required this.alerts,
    required this.topCategories,
    this.isBusiness = false,
  });

  String get healthLabel {
    switch (healthStatus) {
      case AdvisorHealthStatus.sehat:
        return 'Sehat';
      case AdvisorHealthStatus.waspada:
        return 'Waspada';
      case AdvisorHealthStatus.ketat:
        return 'Ketat';
    }
  }

  /// Evaluasi cepat apakah nominal belanja aman terhadap sisa batas harian bulan ini.
  PurchaseCheckResult evaluatePurchase(int purchaseAmount) {
    if (purchaseAmount <= 0) {
      return PurchaseCheckResult(
        verdict: PurchaseVerdict.aman,
        newSafeToSpend: safeToSpendPerDay,
        deltaPerDay: 0,
      );
    }

    final remainingAfter = availableAfterCommitments - purchaseAmount;
    final newSafe = remainingAfter > 0
        ? (remainingAfter / remainingDaysInMonth).floor()
        : 0;
    final delta = (safeToSpendPerDay - newSafe).clamp(0, safeToSpendPerDay);

    final PurchaseVerdict verdict;
    if (remainingAfter <= 0 || purchaseAmount > availableAfterCommitments) {
      verdict = PurchaseVerdict.tunda;
    } else if (purchaseAmount > safeToSpendPerDay * 2 ||
        newSafe < (safeToSpendPerDay * 0.6)) {
      verdict = PurchaseVerdict.mepet;
    } else {
      verdict = PurchaseVerdict.aman;
    }

    return PurchaseCheckResult(
      verdict: verdict,
      newSafeToSpend: newSafe,
      deltaPerDay: delta,
    );
  }
}

class FinancialAdvisorService {
  static String _compactRp(int amount) {
    final abs = amount.abs();
    if (abs >= 1000000) {
      final jt = abs / 1000000;
      return 'Rp ${jt >= 10 ? jt.toStringAsFixed(0) : jt.toStringAsFixed(1)} jt';
    }
    if (abs >= 1000) {
      return 'Rp ${(abs / 1000).round()} rb';
    }
    return CurrencyFormatter.format(abs);
  }

  /// Menghasilkan laporan Smart Financial Advisor 100% offline dari data SQLite profil aktif.
  static Future<FinancialAdvisorReport> generateCurrentReport({
    DateTime? nowOverride,
    bool isBusiness = false,
  }) async {
    final now = nowOverride ?? DateTime.now();
    final prevMonthDate = DateTime(now.year, now.month - 1, 1);

    final accountRepo = AccountRepository();
    final reportRepo = ReportRepository();
    final budgetRepo = BudgetRepository();
    final debtRepo = DebtRepository();
    final recurringRepo = RecurringTransactionRepository();
    final goalRepo = GoalRepository();

    final summary = await accountRepo.getBalanceSummary();
    final thisMonth = await reportRepo.getMonthlyReport(now.year, now.month);
    final lastMonth = await reportRepo.getMonthlyReport(
      prevMonthDate.year,
      prevMonthDate.month,
    );
    final budgets = await budgetRepo.getCategoryBudgets(now.year, now.month);
    final debts = await debtRepo.getAllDebts(type: 'debt');
    final pendingAllocs = await debtRepo.getPendingAllocationsMap();
    final recurringRules = await recurringRepo.getAllRecurringDetails();
    final goals = await goalRepo.getAllGoals();

    return buildReportFromData(
      now: now,
      isBusiness: isBusiness,
      balanceSummary: summary,
      thisMonthReport: thisMonth,
      lastMonthReport: lastMonth,
      budgets: budgets,
      debts: debts,
      pendingDebtAllocations: pendingAllocs,
      recurringRules: recurringRules,
      goals: goals,
    );
  }

  /// Kalkulasi deterministik murni untuk menghasilkan insight & peringatan dini.
  static FinancialAdvisorReport buildReportFromData({
    required DateTime now,
    required bool isBusiness,
    required BalanceSummary balanceSummary,
    required MonthlyReportSummary thisMonthReport,
    required MonthlyReportSummary lastMonthReport,
    required List<CategoryBudget> budgets,
    required List<DebtModel> debts,
    required Map<int, List<DebtContributionDetail>> pendingDebtAllocations,
    required List<RecurringTransactionDetail> recurringRules,
    required List<GoalDetail> goals,
  }) {
    final today = DateTime(now.year, now.month, now.day);
    final daysInMonth = DateTime(now.year, now.month + 1, 0).day;
    final remainingDays = (daysInMonth - now.day + 1).clamp(1, daysInMonth);
    final monthProgressPercent = (now.day / daysInMonth) * 100;
    final endOfMonth = DateTime(now.year, now.month, daysInMonth, 23, 59, 59);

    // 1. Hitung komitmen jatuh tempo bulan ini (rutin keluar + sisa utang belum terkunci)
    int upcomingCommitments = 0;
    for (final rule in recurringRules) {
      if (!rule.isActive || !rule.isExpense) continue;
      final runDay = DateTime(
        rule.nextRunDate.year,
        rule.nextRunDate.month,
        rule.nextRunDate.day,
      );
      if (!runDay.isBefore(today) && !runDay.isAfter(endOfMonth)) {
        upcomingCommitments += rule.amount;
      }
    }

    int overdueDebtCount = 0;
    for (final debt in debts) {
      if (debt.isSettled || debt.remainingAmount <= 0) continue;
      if (debt.dueDate != null && debt.dueDate!.isBefore(today)) {
        overdueDebtCount++;
      }
      if (debt.dueDate != null && !debt.dueDate!.isAfter(endOfMonth)) {
        final allocList = debt.id != null
            ? (pendingDebtAllocations[debt.id!] ?? const [])
            : const <DebtContributionDetail>[];
        final reserved = allocList.fold<int>(0, (s, e) => s + e.amount);
        final unreserved = (debt.remainingAmount - reserved)
            .clamp(0, debt.remainingAmount);
        upcomingCommitments += unreserved;
      }
    }

    final baseFreeBalance = isBusiness
        ? balanceSummary.totalNetWorth
        : balanceSummary.dailySpendingBalance;
    final availableAfterCommitments =
        (baseFreeBalance - upcomingCommitments).clamp(0, baseFreeBalance);
    final safeToSpendPerDay =
        (availableAfterCommitments / remainingDays).floor();

    // 2. Rasio Tabungan / Margin Laba & Rata-rata Harian
    final thisIncome = thisMonthReport.totalIncome;
    final thisExpense = thisMonthReport.totalExpense;
    final netCashflow = thisIncome - thisExpense;
    final savingsRatio = thisIncome > 0
        ? ((netCashflow / thisIncome) * 100).clamp(-100.0, 100.0)
        : 0.0;
    final profitMargin = isBusiness ? savingsRatio : 0.0;

    final elapsedDays = now.day.clamp(1, daysInMonth);
    final dailyAvgThis = (thisExpense / elapsedDays).round();
    final daysLastMonth = DateTime(now.year, now.month, 0).day;
    final dailyAvgLast = (lastMonthReport.totalExpense / daysLastMonth).round();

    // 3. Skor Kesehatan Kas (0–100)
    int score = 55;
    if (thisIncome > 0) {
      if (savingsRatio >= 20) {
        score += 25;
      } else if (savingsRatio >= 5) {
        score += 12;
      } else if (savingsRatio < 0) {
        score -= 20;
      }
    } else if (baseFreeBalance > 0) {
      score += 5;
    }

    final hasExceededBudget = budgets.any((b) => b.monthlyLimit > 0 && b.isExceeded);
    if (budgets.any((b) => b.monthlyLimit > 0)) {
      score += hasExceededBudget ? -15 : 10;
    }

    if (dailyAvgLast > 0) {
      if (dailyAvgThis <= dailyAvgLast) {
        score += 10;
      } else if (dailyAvgThis > (dailyAvgLast * 1.25)) {
        score -= 10;
      }
    }

    if (overdueDebtCount > 0) {
      score -= 15;
    }

    final finalScore = score.clamp(0, 100);
    final AdvisorHealthStatus healthStatus;
    if (finalScore >= 70) {
      healthStatus = AdvisorHealthStatus.sehat;
    } else if (finalScore >= 45) {
      healthStatus = AdvisorHealthStatus.waspada;
    } else {
      healthStatus = AdvisorHealthStatus.ketat;
    }

    // 4. Peringatan Dini (maksimal 4 item paling relevan)
    final List<AdvisorAlertItem> alerts = [];

    // 4a. Budget Burn Rate
    final burningBudgets = budgets
        .where((b) =>
            b.monthlyLimit > 0 &&
            (b.isExceeded ||
                (b.percentage >= 65 &&
                    b.percentage >= monthProgressPercent + 15)))
        .toList()
      ..sort((a, b) => b.percentage.compareTo(a.percentage));
    if (burningBudgets.isNotEmpty) {
      final topB = burningBudgets.first;
      alerts.add(
        AdvisorAlertItem(
          type: AdvisorAlertType.budgetBurnRate,
          title:
              '${topB.categoryName} sudah ${topB.percentage.round()}% di tgl ${now.day}',
          actionLabel: 'Atur',
          route: AppRouter.budget,
          isCritical: topB.isExceeded || topB.percentage >= 85,
        ),
      );
    }

    // 4b. Utang atau Rutin dekat jatuh tempo
    final nearDebts = debts
        .where((d) =>
            !d.isSettled &&
            d.remainingAmount > 0 &&
            d.dueDate != null &&
            d.dueDate!.difference(today).inDays <= 5)
        .toList()
      ..sort((a, b) => a.dueDate!.compareTo(b.dueDate!));
    if (nearDebts.isNotEmpty) {
      final d = nearDebts.first;
      final diff = DateTime(d.dueDate!.year, d.dueDate!.month, d.dueDate!.day)
          .difference(today)
          .inDays;
      final dueLabel = diff < 0
          ? 'terlewat ${diff.abs()}h'
          : (diff == 0 ? 'hari ini' : 'tempo ${diff}h lagi');
      alerts.add(
        AdvisorAlertItem(
          type: AdvisorAlertType.dueDebtOrRecurring,
          title: '${d.title} $dueLabel • Sisa ${_compactRp(d.remainingAmount)}',
          actionLabel: 'Bayar',
          route: AppRouter.utang,
          isCritical: diff <= 1,
        ),
      );
    } else {
      final nearRecurring = recurringRules
          .where((r) =>
              r.isActive &&
              r.isExpense &&
              DateTime(r.nextRunDate.year, r.nextRunDate.month, r.nextRunDate.day)
                      .difference(today)
                      .inDays <=
                  3)
          .toList()
        ..sort((a, b) => a.nextRunDate.compareTo(b.nextRunDate));
      if (nearRecurring.isNotEmpty) {
        final r = nearRecurring.first;
        final diff =
            DateTime(r.nextRunDate.year, r.nextRunDate.month, r.nextRunDate.day)
                .difference(today)
                .inDays;
        final dueLabel = diff <= 0 ? 'hari ini' : 'tempo ${diff}h lagi';
        alerts.add(
          AdvisorAlertItem(
            type: AdvisorAlertType.dueDebtOrRecurring,
            title: '${r.title} $dueLabel • ${_compactRp(r.amount)}',
            actionLabel: 'Lihat',
            route: AppRouter.recurring,
            isCritical: diff <= 1,
          ),
        );
      }
    }

    // 4c. Lonjakan Kategori vs Bulan Lalu
    final lastByCategory = <int, int>{
      for (final c in lastMonthReport.categoryExpenses)
        c.categoryId: c.totalAmount,
    };
    AdvisorAlertItem? spikeAlert;
    double bestSpikeRatio = 1.25;
    for (final cat in thisMonthReport.categoryExpenses) {
      final prevAmt = lastByCategory[cat.categoryId] ?? 0;
      if (prevAmt <= 0 || cat.totalAmount < 50000) continue;
      final ratio = cat.totalAmount / prevAmt;
      if (ratio >= bestSpikeRatio) {
        bestSpikeRatio = ratio;
        final pctUp = ((ratio - 1) * 100).round();
        spikeAlert = AdvisorAlertItem(
          type: AdvisorAlertType.categorySpike,
          title: '${cat.categoryName} +$pctUp% vs bulan lalu',
          actionLabel: 'Riwayat',
          route: AppRouter.history,
          categoryId: cat.categoryId,
          isCritical: pctUp >= 50,
        );
      }
    }
    if (spikeAlert != null) {
      alerts.add(spikeAlert);
    }

    // 4d. Target Tertinggal
    if (!isBusiness) {
      final activeGoals = goals
          .where((g) => !g.isDone && g.remainingAmount > 0)
          .toList()
        ..sort((a, b) => a.deadline.compareTo(b.deadline));
      if (activeGoals.isNotEmpty) {
        final g = activeGoals.first;
        final daysLeft = g.deadline.difference(today).inDays.clamp(1, 3650);
        final monthsLeft = (daysLeft / 30).ceil().clamp(1, 120);
        final neededPerMonth = (g.remainingAmount / monthsLeft).ceil();
        if (neededPerMonth > 0) {
          alerts.add(
            AdvisorAlertItem(
              type: AdvisorAlertType.behindGoal,
              title: '${g.name} butuh ${_compactRp(neededPerMonth)}/bln lagi',
              actionLabel: 'Isi',
              route: AppRouter.goals,
              isCritical: g.isUrgent,
            ),
          );
        }
      }
    }

    alerts.sort((a, b) {
      if (a.isCritical == b.isCritical) return 0;
      return a.isCritical ? -1 : 1;
    });

    return FinancialAdvisorReport(
      safeToSpendPerDay: safeToSpendPerDay,
      availableAfterCommitments: availableAfterCommitments,
      remainingDaysInMonth: remainingDays,
      dailyFreeBalance: baseFreeBalance,
      upcomingCommitments: upcomingCommitments,
      cashHealthScore: finalScore,
      healthStatus: healthStatus,
      savingsRatioPercent: savingsRatio,
      dailyAverageThisMonth: dailyAvgThis,
      dailyAverageLastMonth: dailyAvgLast,
      thisMonthIncome: thisIncome,
      thisMonthExpense: thisExpense,
      netCashflow: netCashflow,
      businessProfitMarginPercent: profitMargin,
      alerts: alerts.take(4).toList(),
      topCategories: thisMonthReport.categoryExpenses.take(3).toList(),
      isBusiness: isBusiness,
    );
  }
}
