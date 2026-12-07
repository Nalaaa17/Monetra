import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:monetra/data/database/app_database.dart';
import 'package:monetra/data/models/account.dart';
import 'package:monetra/data/models/debt_model.dart';
import 'package:monetra/data/repositories/account_repository.dart';
import 'package:monetra/data/repositories/debt_repository.dart';
import 'package:monetra/data/services/notification_service.dart';
import 'package:monetra/data/services/receipt_ocr_service.dart';
import 'package:monetra/shared/widgets/app_error_view.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    AppDatabase.testDbPath = inMemoryDatabasePath;
  });

  tearDownAll(() async {
    ReceiptOcrService.onDeviceOcrExtractorOverride = null;
    await AppDatabase.close();
  });

  group('On-Device OCR, Debt Reminders, Debt History & AppErrorView Tests', () {
    test('ReceiptOcrService.scanReceipt uses on-device OCR extractor for image files', () async {
      final tempDir = await Directory.systemTemp.createTemp('monetra_ocr_test_');
      final fakePng = File('${tempDir.path}/1795654356894.png');
      await fakePng.writeAsBytes([137, 80, 78, 71]);

      ReceiptOcrService.onDeviceOcrExtractorOverride = (path) async => '''
LIVIN' BY MANDIRI
TRANSFER BERHASIL
26 Nov 2026
PENERIMA: TOKO KOPI NUSANTARA
NOMINAL: Rp 45.000
BIAYA ADMIN: Rp 0
TOTAL TRANSAKSI: Rp 45.000
''';

      try {
        final result = await ReceiptOcrService.scanReceipt(fakePng.path);
        expect(result.hasDetection, isTrue);
        expect(result.detectedAmount, 45000);
        expect(result.bankName, 'Mandiri');
        expect(result.detectedDate, DateTime(2026, 11, 26));
        expect(result.noteSuggestion, 'Transfer ke TOKO KOPI NUSANTARA');
      } finally {
        ReceiptOcrService.onDeviceOcrExtractorOverride = null;
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    });

    test('NotificationService.computeDebtReminderDates computes H-3 and H-1 at 09:00', () {
      final now = DateTime(2026, 12, 1, 8, 0);
      final due = DateTime(2026, 12, 10);
      final dates = NotificationService.computeDebtReminderDates(due, now: now);

      expect(dates.h3, DateTime(2026, 12, 7, 9, 0));
      expect(dates.h1, DateTime(2026, 12, 9, 9, 0));

      // Jika H-3 sudah lewat tapi H-1 masih di masa depan
      final nowLate = DateTime(2026, 12, 8, 10, 0);
      final lateDates =
          NotificationService.computeDebtReminderDates(due, now: nowLate);
      expect(lateDates.h3, isNull);
      expect(lateDates.h1, DateTime(2026, 12, 9, 9, 0));
    });

    test('DebtRepository contribution history & cancelPendingAllocation safely releases only unlocked rows', () async {
      final accountRepo = AccountRepository();
      final debtRepo = DebtRepository();

      final accId = await accountRepo.insertAccount(
        Account(
          name: 'BCA History Test',
          type: 'bank',
          category: 'harian',
          colorHex: '0xFF003D79',
          iconCodePoint: 1234,
          initialBalance: 1500000,
          createdAt: DateTime.now(),
        ),
      );

      final debtId = await debtRepo.insertDebt(
        DebtModel(
          title: 'Cicilan Kamera',
          personName: 'Toko Kamera',
          type: 'debt',
          totalAmount: 1000000,
          paidAmount: 0,
          dueDate: DateTime(2026, 12, 20),
          createdAt: DateTime.now(),
        ),
      );

      // Sisihkan 500.000, lalu bayarkan 200.000 -> tersisa 300.000 terkunci & 200.000 terbayar
      await debtRepo.allocateFundsForDebt(
        debtId: debtId,
        accountId: accId,
        amount: 500000,
        note: 'Alokasi awal',
      );
      await debtRepo.realizePaymentFromAllocation(
        debtId: debtId,
        amount: 200000,
        note: 'Cicilan 1',
      );

      final history = await debtRepo.getContributionHistoryForDebt(debtId);
      expect(history.length, 2);
      final pending = history.firstWhere((e) => !e.isRealized);
      final realized = history.firstWhere((e) => e.isRealized);
      expect(pending.amount, 300000);
      expect(realized.amount, 200000);

      // Mencoba membatalkan baris yang sudah terbayar harus ditolak (0 baris terhapus)
      expect(await debtRepo.cancelPendingAllocation(realized.id), 0);

      // Membatalkan alokasi yang masih terkunci melepas 300.000 kembali ke saldo siap pakai
      expect(await debtRepo.cancelPendingAllocation(pending.id), 1);
      expect(await accountRepo.calculateDebtAllocatedForAccount(accId), 0);
      expect(await accountRepo.calculateAccountBalance(accId), 1300000);
    });

    testWidgets('AppErrorView renders compact and full modes and fires onRetry', (tester) async {
      int retryCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                AppErrorView(
                  compact: true,
                  title: 'Gagal memuat saldo',
                  message: 'Koneksi lokal sibuk',
                  onRetry: () => retryCount++,
                ),
                AppErrorView(
                  title: 'Gagal memuat laporan',
                  message: 'Silakan muat ulang',
                  onRetry: () => retryCount++,
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('Gagal memuat saldo'), findsOneWidget);
      expect(find.text('Coba Lagi'), findsOneWidget);
      expect(find.text('Gagal memuat laporan'), findsOneWidget);
      expect(find.text('Muat Ulang'), findsOneWidget);

      await tester.tap(find.text('Coba Lagi'));
      await tester.tap(find.text('Muat Ulang'));
      expect(retryCount, 2);
    });
  });
}
