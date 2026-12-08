import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:monetra/core/theme/app_theme.dart';
import 'package:monetra/data/database/app_database.dart';
import 'package:monetra/data/models/account.dart';
import 'package:monetra/data/models/category.dart';
import 'package:monetra/data/repositories/account_repository.dart';
import 'package:monetra/data/repositories/category_repository.dart';
import 'package:monetra/features/accounts/screens/manage_categories_screen.dart';
import 'package:monetra/shared/providers/repository_providers.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakeCategoryRepository extends CategoryRepository {
  final List<Category> _items = [
    Category(
      id: 1,
      name: 'Kategori Uji Edit',
      iconCodePoint: Icons.star.codePoint,
      colorHex: '#FFB800',
      type: 'expense',
    ),
  ];
  int _nextId = 2;

  @override
  Future<List<Category>> getAllCategories({
    String? type,
    bool onlyActive = true,
  }) async {
    return _items.where((c) {
      if (type != null && c.type != type) return false;
      if (onlyActive && !c.isActive) return false;
      return true;
    }).toList();
  }

  @override
  Future<int> insertCategory(Category category) async {
    final id = _nextId++;
    _items.add(category.copyWith(id: id));
    return id;
  }

  @override
  Future<int> updateCategory(Category category) async {
    final idx = _items.indexWhere((c) => c.id == category.id);
    if (idx == -1) return 0;
    _items[idx] = category;
    return 1;
  }

  @override
  Future<int> countTransactionsForCategory(int id) async => 2;

  @override
  Future<int> deleteCategory(int id) async {
    final before = _items.length;
    _items.removeWhere((c) => c.id == id);
    return before - _items.length;
  }
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    AppDatabase.testDbPath = inMemoryDatabasePath;
  });

  tearDownAll(() async {
    await AppDatabase.close();
  });

  group('CategoryRepository & ManageCategoriesScreen Tests', () {
    test(
      'CategoryRepository updates, counts transactions, and deletes safely',
      () async {
        final categoryRepo = CategoryRepository();
        final accountRepo = AccountRepository();
        final db = await AppDatabase.instance;

        final accId = await accountRepo.insertAccount(
          Account(
            name: 'Dompet Uji',
            type: 'cash',
            initialBalance: 500000,
            iconCodePoint: Icons.wallet.codePoint,
            colorHex: '#FFB800',
            createdAt: DateTime.now(),
          ),
        );

        final catId = await categoryRepo.insertCategory(
          Category(
            name: 'Kopi Spesial',
            iconCodePoint: Icons.coffee.codePoint,
            colorHex: '#FF9800',
            type: 'expense',
          ),
        );

        final inserted = await categoryRepo.getCategoryById(catId);
        expect(inserted, isNotNull);
        expect(inserted!.name, 'Kopi Spesial');

        await categoryRepo.updateCategory(
          inserted.copyWith(name: 'Kopi & Matcha'),
        );
        final updated = await categoryRepo.getCategoryById(catId);
        expect(updated?.name, 'Kopi & Matcha');

        final txId = await db.insert('transactions', {
          'type': 'expense',
          'amount': 25000,
          'accountId': accId,
          'categoryId': catId,
          'date': DateTime.now().toIso8601String(),
          'note': 'Beli kopi',
          'createdAt': DateTime.now().toIso8601String(),
        });

        expect(await categoryRepo.countTransactionsForCategory(catId), 1);

        final deletedCount = await categoryRepo.deleteCategory(catId);
        expect(deletedCount, 1);
        expect(await categoryRepo.getCategoryById(catId), isNull);

        // Transaction history must remain intact with categoryId cleared.
        final txRows = await db.query(
          'transactions',
          where: 'id = ?',
          whereArgs: [txId],
        );
        expect(txRows.length, 1);
        expect(txRows.first['categoryId'], isNull);
        expect(txRows.first['amount'], 25000);
      },
    );

    testWidgets(
      'ManageCategoriesScreen supports editing and deleting a category',
      (tester) async {
        final fakeRepo = _FakeCategoryRepository();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              categoryRepositoryProvider.overrideWithValue(fakeRepo),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const ManageCategoriesScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Kategori Uji Edit'), findsOneWidget);

        // Open 3-dot menu for 'Kategori Uji Edit'.
        final tileFinder = find.ancestor(
          of: find.text('Kategori Uji Edit'),
          matching: find.byType(ListTile),
        );
        final menuButton = find.descendant(
          of: tileFinder,
          matching: find.byType(PopupMenuButton<String>),
        );
        await tester.tap(menuButton);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Edit Kategori'));
        await tester.pumpAndSettle();

        expect(find.text('Edit Kategori'), findsOneWidget);
        await tester.enterText(
          find.byType(TextField),
          'Kategori Sudah Diedit',
        );
        await tester.tap(find.text('Simpan'));
        await tester.pumpAndSettle();

        expect(find.text('Kategori Sudah Diedit'), findsOneWidget);
        expect(find.text('Kategori Uji Edit'), findsNothing);

        // Open 3-dot menu again and delete 'Kategori Sudah Diedit'.
        final updatedTileFinder = find.ancestor(
          of: find.text('Kategori Sudah Diedit'),
          matching: find.byType(ListTile),
        );
        final updatedMenuButton = find.descendant(
          of: updatedTileFinder,
          matching: find.byType(PopupMenuButton<String>),
        );
        await tester.tap(updatedMenuButton);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Hapus Kategori'));
        await tester.pumpAndSettle();

        expect(find.text('Hapus Kategori?'), findsOneWidget);
        expect(
          find.textContaining('dipakai di 2 transaksi'),
          findsOneWidget,
        );
        await tester.tap(find.widgetWithText(ElevatedButton, 'Hapus Kategori'));
        await tester.pumpAndSettle();

        expect(find.text('Kategori Sudah Diedit'), findsNothing);
      },
    );
  });
}
