import 'dart:convert';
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
import 'package:monetra/data/services/gemini_advisor_service.dart';
import 'package:monetra/features/advisor/providers/advisor_provider.dart';
import 'package:monetra/features/advisor/screens/financial_advisor_screen.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  tearDown(() {
    GeminiAdvisorService.httpPostOverride = null;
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

    testWidgets('FinancialAdvisorScreen renders Gemini AI Advisor and answers finance questions', (tester) async {
      final report = buildSampleReport();

      GeminiAdvisorService.httpPostOverride = (uri, headers, body) async {
        expect(headers['x-goog-api-key'], GeminiAdvisorService.apiKey);
        return (
          statusCode: 200,
          body: jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {'text': '• Kurangi jajan kopi 20%\n• Sisihkan Rp 100 rb/minggu'},
                  ],
                },
              },
            ],
          }),
        );
      };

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

      expect(find.text('AI Advisor'), findsOneWidget);
      expect(find.text('Saldo Bebas'), findsOneWidget);
      expect(find.text('Aman/Hr'), findsOneWidget);
      expect(find.text('Skor'), findsOneWidget);
      expect(find.text('Tanya AI Keuangan'), findsOneWidget);
      expect(find.text('Batas Aman Hari Ini'), findsNothing);
      expect(find.text('Aman Beli Gak?'), findsNothing);

      await tester.tap(find.text('Cara Hemat'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Kurangi jajan kopi 20%'), findsOneWidget);
      expect(find.byIcon(Icons.copy_rounded), findsOneWidget);
      expect(find.byIcon(Icons.close_rounded), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Tanya AI Keuangan'), findsOneWidget);
    });

    test('GeminiAdvisorService enforces finance-only guardrails and token caps', () async {
      final report = buildSampleReport();
      late Uri capturedUri;
      late Map<String, String> capturedHeaders;
      late Map<String, dynamic> capturedPayload;

      GeminiAdvisorService.httpPostOverride = (uri, headers, body) async {
        capturedUri = uri;
        capturedHeaders = headers;
        capturedPayload = jsonDecode(body) as Map<String, dynamic>;
        return (
          statusCode: 200,
          body: jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {'text': 'Fokus lunasi cicilan dulu.'},
                  ],
                },
              },
            ],
          }),
        );
      };

      final longQuestion = 'Apa prioritas keuangan bulan ini? ' * 15;
      final answer = await GeminiAdvisorService.askAdvisor(
        report: report,
        question: longQuestion,
      );

      expect(answer, 'Fokus lunasi cicilan dulu.');
      expect(capturedHeaders['x-goog-api-key'], GeminiAdvisorService.apiKey);
      expect(capturedUri.toString(), contains('gemini-3.5-flash'));

      final genConfig =
          capturedPayload['generationConfig'] as Map<String, dynamic>;
      expect(genConfig['maxOutputTokens'], lessThanOrEqualTo(260));

      final systemText =
          ((capturedPayload['systemInstruction'] as Map)['parts'] as List)
              .first['text'] as String;
      expect(systemText, contains('Hanya jawab pertanyaan tentang keuangan'));

      final userText =
          ((capturedPayload['contents'] as List).first['parts'] as List)
              .first['text'] as String;
      expect(userText, contains('Skor Kas:'));
      expect(userText.split('Pertanyaan: ').last.length, lessThanOrEqualTo(220));
    });

    test('GeminiAdvisorService.answerLocally works offline and blocks off-topic',
        () async {
      final report = buildSampleReport();

      final offTopic = GeminiAdvisorService.answerLocally(
        report: report,
        question: 'Siapa pemenang piala dunia kemarin?',
      );
      expect(
        offTopic,
        'Maaf, saya hanya membantu konsultasi keuangan di Monetra.',
      );

      final purchase = GeminiAdvisorService.answerLocally(
        report: report,
        question: 'Aman beli sepatu 500rb gak?',
      );
      expect(purchase, contains('Batas harian berubah jadi'));

      final hemat = await GeminiAdvisorService.askAdvisor(
        report: report,
        question: 'Cara hemat bulan ini',
      );
      expect(hemat, contains('Pos terbesar bulan ini'));
    });
  });
}
