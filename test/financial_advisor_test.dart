import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:monetra/core/theme/app_theme.dart';
import 'package:monetra/data/models/category_budget.dart';
import 'package:monetra/data/models/debt_model.dart';
import 'package:monetra/data/models/goal.dart';
import 'package:monetra/data/models/recurring_transaction.dart';
import 'package:monetra/data/repositories/account_repository.dart';
import 'package:monetra/data/repositories/debt_repository.dart';
import 'package:monetra/data/repositories/goal_repository.dart';
import 'package:monetra/data/repositories/recurring_transaction_repository.dart';
import 'package:monetra/data/repositories/report_repository.dart';
import 'package:monetra/data/services/financial_advisor_service.dart';
import 'package:monetra/features/advisor/providers/advisor_provider.dart';
import 'package:monetra/features/advisor/screens/financial_advisor_screen.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  FinancialAdvisorReport buildSampleReport() {
    // Tanggal 12 Desember 2026 (sisa 20 hari termasuk tgl 12..31)
    final now = DateTime(2026, 12, 12);
    return FinancialAdvisorService.buildReportFromData(
      now: now,
      isBusiness: false,
      balanceSummary: const BalanceSummary(
        totalNetWorth: 7500000,
        dailySpendingBalance: 2500000,
        savingsBalance: 5000000,
        allocatedInGoals: 0,
        allocatedInDebts: 200000,
      ),
      thisMonthReport: const MonthlyReportSummary(
        year: 2026,
        month: 12,
        totalIncome: 6000000,
        totalExpense: 2400000,
        netSavings: 3600000,
        dailyAverageExpense: 200000,
        highestExpenseAmount: 400000,
        categoryExpenses: [
          CategoryExpenseShare(
            categoryId: 1,
            categoryName: 'Makan',
            colorHex: '0xFFEF4444',
            iconCodePoint: 0xe532,
            totalAmount: 1200000,
            percentage: 50,
          ),
          CategoryExpenseShare(
            categoryId: 2,
            categoryName: 'Jajan',
            colorHex: '0xFFEC4899',
            iconCodePoint: 0xe330,
            totalAmount: 800000,
            percentage: 33.3,
          ),
          CategoryExpenseShare(
            categoryId: 3,
            categoryName: 'Bensin',
            colorHex: '0xFFF59E0B',
            iconCodePoint: 0xe395,
            totalAmount: 400000,
            percentage: 16.7,
          ),
        ],
        accountExpenses: [],
      ),
      lastMonthReport: const MonthlyReportSummary(
        year: 2026,
        month: 11,
        totalIncome: 6000000,
        totalExpense: 3000000,
        netSavings: 3000000,
        dailyAverageExpense: 100000,
        highestExpenseAmount: 300000,
        categoryExpenses: [
          CategoryExpenseShare(
            categoryId: 2,
            categoryName: 'Jajan',
            colorHex: '0xFFEC4899',
            iconCodePoint: 0xe330,
            totalAmount: 500000,
            percentage: 16.7,
          ),
        ],
        accountExpenses: [],
      ),
      budgets: const [
        CategoryBudget(
          categoryId: 1,
          categoryName: 'Makan',
          categoryIconCodePoint: 0xe532,
          categoryColorHex: '0xFFEF4444',
          monthlyLimit: 1400000,
          spentAmount: 1200000,
          percentage: 85.7,
          status: 'warning',
        ),
      ],
      debts: [
        DebtModel(
          id: 1,
          title: 'Cicilan HP',
          personName: 'Bank',
          type: 'debt',
          totalAmount: 500000,
          paidAmount: 0,
          dueDate: DateTime(2026, 12, 14),
          createdAt: DateTime(2026, 12, 1),
        ),
      ],
      pendingDebtAllocations: {
        // 200rb sudah dikunci, sisa belum terkunci 300rb
        1: [
          DebtContributionDetail(
            id: 1,
            debtId: 1,
            sourceAccountId: 1,
            amount: 200000,
            date: DateTime(2026, 12, 5),
            isRealized: false,
            accountName: 'Mandiri',
            accountColorHex: '0xFFF59E0B',
            accountIconCodePoint: 0xe84f,
          ),
        ],
      },
      recurringRules: [
        RecurringTransactionDetail(
          rule: RecurringTransaction(
            id: 1,
            title: 'Wi-Fi Rumah',
            type: 'expense',
            amount: 200000,
            accountId: 1,
            frequency: 'monthly',
            dayOfMonth: 20,
            nextRunDate: DateTime(2026, 12, 20),
            createdAt: DateTime(2026, 11, 1),
          ),
          accountName: 'Mandiri',
          accountColorHex: '0xFFF59E0B',
        ),
      ],
      goals: [
        GoalDetail(
          goal: Goal(
            id: 1,
            name: 'Dana Darurat',
            targetAmount: 3000000,
            collectedAmount: 1000000,
            deadline: DateTime(2027, 2, 12),
            sourceAccountId: 1,
            createdAt: DateTime(2026, 11, 1),
          ),
          sourceAccountName: 'Seabank',
          sourceAccountColorHex: '0xFF00B0FF',
          sourceAccountIconCodePoint: 0xe84f,
        ),
      ],
    );
  }

  group('Smart Financial Advisor Offline Tests', () {
    test('buildReportFromData computes Safe-to-Spend, commitments, score, alerts & top 3', () {
      final report = buildSampleReport();

      // Komitmen bulan ini: 200rb (Wi-Fi) + 300rb (sisa Cicilan HP belum terkunci) = 500rb
      expect(report.upcomingCommitments, 500000);
      expect(report.availableAfterCommitments, 2000000);
      expect(report.remainingDaysInMonth, 20);
      expect(report.safeToSpendPerDay, 100000); // 2.000.000 / 20 hari
      expect(report.cashHealthScore, greaterThanOrEqualTo(70));
      expect(report.healthStatus, AdvisorHealthStatus.sehat);
      expect(report.topCategories.length, 3);
      expect(report.alerts.length, 4);
      expect(
        report.alerts.any((a) => a.type == AdvisorAlertType.budgetBurnRate),
        isTrue,
      );
      expect(
        report.alerts.any((a) => a.type == AdvisorAlertType.dueDebtOrRecurring),
        isTrue,
      );
      expect(
        report.alerts.any((a) => a.type == AdvisorAlertType.categorySpike),
        isTrue,
      );
      expect(
        report.alerts.any((a) => a.type == AdvisorAlertType.behindGoal),
        isTrue,
      );
    });

    test('evaluatePurchase returns Aman, Mepet, and Tunda Dulu accurately', () {
      final report = buildSampleReport();

      final aman = report.evaluatePurchase(100000);
      expect(aman.verdict, PurchaseVerdict.aman);
      expect(aman.newSafeToSpend, 95000);
      expect(aman.deltaPerDay, 5000);

      final mepet = report.evaluatePurchase(900000);
      expect(mepet.verdict, PurchaseVerdict.mepet);

      final tunda = report.evaluatePurchase(2500000);
      expect(tunda.verdict, PurchaseVerdict.tunda);
      expect(tunda.newSafeToSpend, 0);
    });

    testWidgets('FinancialAdvisorScreen renders 4 blocks and updates purchase verdict live', (tester) async {
      final report = buildSampleReport();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            financialAdvisorProvider.overrideWith((ref) async => report),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const FinancialAdvisorScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Smart Advisor'), findsOneWidget);
      expect(find.text('Batas Aman Hari Ini'), findsOneWidget);
      expect(find.text('Peringatan Dini'), findsOneWidget);
      expect(find.text('Aman Beli Gak?'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '2500000');
      await tester.pump();
      expect(find.text('Tunda Dulu'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Top 3 Pengeluaran Bulan Ini'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Top 3 Pengeluaran Bulan Ini'), findsOneWidget);
    });
  });
}
