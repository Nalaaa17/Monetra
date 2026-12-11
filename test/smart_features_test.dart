import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:monetra/core/theme/app_theme.dart';
import 'package:monetra/data/models/account.dart';
import 'package:monetra/data/models/category.dart';
import 'package:monetra/data/repositories/account_repository.dart';
import 'package:monetra/data/repositories/category_repository.dart';
import 'package:monetra/data/services/gemini_advisor_service.dart';
import 'package:monetra/data/services/gemini_receipt_service.dart';
import 'package:monetra/data/services/gemini_transaction_parser_service.dart';
import 'package:monetra/data/services/notification_draft_service.dart';
import 'package:monetra/features/home/widgets/floating_bottom_bar.dart';
import 'package:monetra/features/tools/widgets/split_bill_view.dart';
import 'package:monetra/features/transaction/widgets/notification_drafts_sheet.dart';
import 'package:monetra/shared/providers/repository_providers.dart';

class _FakeAccRepo extends AccountRepository {
  final List<Account> list;
  _FakeAccRepo(this.list);
  @override
  Future<List<Account>> getAllAccounts({bool includeArchived = false}) async =>
      list;
}

class _FakeCatRepo extends CategoryRepository {
  final List<Category> list;
  _FakeCatRepo(this.list);
  @override
  Future<List<Category>> getAllCategories({
    String? type,
    bool onlyActive = true,
  }) async =>
      list;
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  tearDown(() {
    GeminiAdvisorService.httpPostOverride = null;
    NotificationDraftService.draftsOverride = null;
    NotificationDraftService.permissionOverride = null;
  });

  final accounts = [
    Account(
      id: 1,
      name: 'BCA',
      type: 'bank',
      initialBalance: 1000000,
      iconCodePoint: Icons.account_balance.codePoint,
      colorHex: '#0066AE',
      createdAt: DateTime(2026, 1, 1),
    ),
    Account(
      id: 2,
      name: 'GoPay',
      type: 'ewallet',
      initialBalance: 250000,
      iconCodePoint: Icons.wallet.codePoint,
      colorHex: '#00AA13',
      createdAt: DateTime(2026, 1, 1),
    ),
  ];

  final categories = [
    Category(
      id: 10,
      name: 'Transportasi',
      iconCodePoint: Icons.directions_car.codePoint,
      colorHex: '#3B82F6',
      type: 'expense',
    ),
    Category(
      id: 11,
      name: 'Makanan & Minuman',
      iconCodePoint: Icons.fastfood.codePoint,
      colorHex: '#F59E0B',
      type: 'expense',
    ),
    Category(
      id: 12,
      name: 'Belanja',
      iconCodePoint: Icons.shopping_bag.codePoint,
      colorHex: '#10B981',
      type: 'expense',
    ),
  ];

  group('Smart Input, Auto-Catat & Receipt Itemizer Tests', () {
    test('GeminiTransactionParserService parses multi-item Indonesian input',
        () async {
      GeminiAdvisorService.httpPostOverride = (uri, headers, body) async {
        return (
          statusCode: 200,
          body: jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {
                      'text': jsonEncode([
                        {
                          'type': 'expense',
                          'amount': 50000,
                          'account': 'BCA',
                          'category': 'Transportasi',
                          'note': 'Bensin',
                        },
                        {
                          'type': 'expense',
                          'amount': 25000,
                          'account': 'GoPay',
                          'category': 'Makanan & Minuman',
                          'note': 'Kopi',
                        },
                      ]),
                    },
                  ],
                },
              },
            ],
          }),
        );
      };

      final items = await GeminiTransactionParserService.parse(
        input: 'beli bensin 50rb pakai BCA, kopi 25rb pakai GoPay',
        accounts: accounts,
        categories: categories,
      );

      expect(items.length, 2);
      expect(items[0].amount, 50000);
      expect(items[0].accountId, 1);
      expect(items[0].categoryId, 10);
      expect(items[1].amount, 25000);
      expect(items[1].accountId, 2);
      expect(items[1].categoryId, 11);

      // Verify offline local parser works without API key
      final localItems = GeminiTransactionParserService.parseLocally(
        input: 'beli bensin 50rb pakai BCA, kopi 25rb pakai GoPay',
        accounts: accounts,
        categories: categories,
      );
      expect(localItems.length, 2);
      expect(localItems[0].amount, 50000);
      expect(localItems[0].accountId, 1);
      expect(localItems[0].categoryId, 10);
      expect(localItems[1].amount, 25000);
      expect(localItems[1].accountId, 2);
      expect(localItems[1].categoryId, 11);
    });

    test('NotificationDraftParser parses Indonesian bank & e-wallet notifications',
        () {
      final expenseDraft = NotificationDraftParser.parse(
        bankName: 'Mandiri',
        title: "Livin' by Mandiri",
        text: 'Pembayaran QRIS di Kopi Kenangan sebesar Rp 45.000 berhasil',
      );
      expect(expenseDraft, isNotNull);
      expect(expenseDraft!.bankName, 'Mandiri');
      expect(expenseDraft.type, 'expense');
      expect(expenseDraft.amount, 45000);

      final incomeDraft = NotificationDraftParser.parse(
        bankName: 'GoPay',
        title: 'GoPay',
        text: 'Dana masuk Rp 150.000 dari Budi berhasil diterima',
      );
      expect(incomeDraft, isNotNull);
      expect(incomeDraft!.type, 'income');
      expect(incomeDraft.amount, 150000);
    });

    test('GeminiReceiptService parses itemized receipt & offline fallback',
        () async {
      GeminiAdvisorService.httpPostOverride = (uri, headers, body) async {
        return (
          statusCode: 200,
          body: jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {
                      'text': jsonEncode({
                        'merchant': 'Alfamart',
                        'items': [
                          {
                            'name': 'Roti Tawar',
                            'amount': 18000,
                            'category': 'Makanan & Minuman',
                          },
                          {
                            'name': 'Sabun Mandi',
                            'amount': 32000,
                            'category': 'Belanja',
                          },
                        ],
                        'discount': 0,
                        'tax': 5500,
                        'service': 0,
                      }),
                    },
                  ],
                },
              },
            ],
          }),
        );
      };

      final breakdown = await GeminiReceiptService.parseReceiptItems(
        rawText: 'ALFAMART\nROTI TAWAR 18.000\nSABUN MANDI 32.000\nPPN 5.500',
        categories: categories,
      );

      expect(breakdown.merchantName, 'Alfamart');
      expect(breakdown.items.length, 2);
      expect(breakdown.subtotal, 50000);
      expect(breakdown.taxAmount, 5500);
      expect(breakdown.taxPercent, 11.0);
      expect(breakdown.items[0].categoryId, 11);
      expect(breakdown.items[1].categoryId, 12);

      // Verify offline fallback works too
      final fallback = GeminiReceiptService.parseFallback(
        rawText: 'NASI GORENG 25.000\nES TEH 8.000\nPPN 3.300',
        categories: categories,
      );
      expect(fallback.items.length, 2);
      expect(fallback.subtotal, 33000);
      expect(fallback.taxAmount, 3300);
    });

    testWidgets('SplitBillView pre-fills receipt subtotal and taxPercent',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(
            body: SplitBillView(
              initialSubtotal: 100000,
              initialTaxPercent: 11.0,
              initialServicePercent: 5.0,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('100000'), findsOneWidget);
      expect(find.textContaining('116.000'), findsWidgets);
    });

    testWidgets('FloatingBottomBar + modal includes AI Input shortcut',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const Scaffold(
              bottomNavigationBar: FloatingBottomBar(selectedIndex: 0),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.add_rounded));
      await tester.pumpAndSettle();

      expect(find.text('Pengeluaran'), findsOneWidget);
      expect(find.text('Pemasukan'), findsOneWidget);
      expect(find.text('Transfer'), findsOneWidget);
      expect(find.text('AI Input'), findsOneWidget);
    });

    testWidgets(
        'NotificationDraftsSheet shows category/account pickers and Simpan Semua',
        (tester) async {
      NotificationDraftService.permissionOverride = () async => true;
      NotificationDraftService.draftsOverride = () async => [
            NotificationDraft(
              id: 'd1',
              bankName: 'BCA',
              type: 'expense',
              amount: 35000,
              note: 'BCA: Kopi',
              timestamp: DateTime(2026, 12, 11),
            ),
            NotificationDraft(
              id: 'd2',
              bankName: 'GoPay',
              type: 'expense',
              amount: 20000,
              note: 'GoPay: Parkir',
              timestamp: DateTime(2026, 12, 11),
            ),
          ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            accountRepositoryProvider.overrideWithValue(_FakeAccRepo(accounts)),
            categoryRepositoryProvider
                .overrideWithValue(_FakeCatRepo(categories)),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const Scaffold(body: NotificationDraftsSheet()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Akses notifikasi aktif'), findsOneWidget);
      expect(find.text('Simpan Semua (2)'), findsOneWidget);
      expect(find.text('Bersihkan'), findsOneWidget);
      expect(find.text('BCA'), findsWidgets);
      expect(find.text('GoPay'), findsWidgets);
    });
  });
}
