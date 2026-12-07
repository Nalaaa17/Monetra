import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../database/app_database.dart';
import '../models/debt_model.dart';
import '../models/transaction.dart';
import '../services/notification_service.dart';

class DebtContributionDetail {
  final int id;
  final int debtId;
  final int sourceAccountId;
  final int amount;
  final DateTime date;
  final String? note;
  final bool isRealized;
  final String accountName;
  final String accountColorHex;
  final int accountIconCodePoint;
  final String? accountLogoKey;

  const DebtContributionDetail({
    required this.id,
    required this.debtId,
    required this.sourceAccountId,
    required this.amount,
    required this.date,
    this.note,
    required this.isRealized,
    required this.accountName,
    required this.accountColorHex,
    required this.accountIconCodePoint,
    this.accountLogoKey,
  });
}

class DebtRepository {
  Future<void> _syncDebtReminder(DebtModel debt) async {
    final id = debt.id;
    if (id == null) return;
    if (debt.isSettled || debt.dueDate == null || debt.remainingAmount <= 0) {
      await NotificationService.cancelDebtReminder(id);
      return;
    }
    final profileKey = await AppDatabase.getActiveProfileKey();
    await NotificationService.scheduleDebtReminder(
      debtId: id,
      title: debt.title,
      personName: debt.personName,
      isDebt: debt.isDebt,
      dueDate: debt.dueDate!,
      remainingAmount: debt.remainingAmount,
      profileKey: profileKey,
    );
  }

  Future<int> insertDebt(DebtModel debt) async {
    final db = await AppDatabase.instance;
    final id = await db.insert('debts', debt.toMap());
    await _syncDebtReminder(
      DebtModel(
        id: id,
        title: debt.title,
        personName: debt.personName,
        type: debt.type,
        totalAmount: debt.totalAmount,
        paidAmount: debt.paidAmount,
        dueDate: debt.dueDate,
        note: debt.note,
        isSettled: debt.isSettled,
        createdAt: debt.createdAt,
      ),
    );
    return id;
  }

  Future<int> updateDebt(DebtModel debt) async {
    final db = await AppDatabase.instance;
    final rows = await db.update(
      'debts',
      debt.toMap(),
      where: 'id = ?',
      whereArgs: [debt.id],
    );
    await _syncDebtReminder(debt);
    return rows;
  }

  Future<int> deleteDebt(int id) async {
    final db = await AppDatabase.instance;
    final deleted = await db.transaction((txn) async {
      await txn.delete('debt_contributions', where: 'debtId = ?', whereArgs: [id]);
      return await txn.delete('debts', where: 'id = ?', whereArgs: [id]);
    });
    await NotificationService.cancelDebtReminder(id);
    return deleted;
  }

  Future<void> recordPayment(
    int id,
    int additionalAmount, {
    int? accountId,
    String? note,
  }) async {
    final db = await AppDatabase.instance;
    await db.transaction((txn) async {
      final rows = await txn.query('debts', where: 'id = ?', whereArgs: [id], limit: 1);
      if (rows.isEmpty) return;

      final debt = DebtModel.fromMap(rows.first);
      final newPaid = debt.paidAmount + additionalAmount;
      final isSettled = newPaid >= debt.totalAmount;

      await txn.update(
        'debts',
        {
          'paidAmount': newPaid,
          'isSettled': isSettled ? 1 : 0,
        },
        where: 'id = ?',
        whereArgs: [id],
      );

      if (accountId != null && additionalAmount > 0) {
        final now = DateTime.now();
        if (debt.isDebt) {
          final effectiveCatId = await _resolveDebtExpenseCategoryId(txn);

          // 1. Catat transaksi pengeluaran riil agar saldo rekening langsung terpotong & tercatat di riwayat
          await txn.insert(
            'transactions',
            TransactionModel(
              type: 'expense',
              amount: additionalAmount,
              accountId: accountId,
              categoryId: effectiveCatId,
              note: (note != null && note.trim().isNotEmpty)
                  ? note.trim()
                  : 'Bayar Utang: ${debt.title} (${debt.personName})',
              date: now,
              createdAt: now,
            ).toMap(),
          );

          // 2. Catat riwayat di debt_contributions dengan isRealized = 1 (agar riwayat pembayaran tersimpan tanpa double-deduct)
          await txn.insert(
            'debt_contributions',
            {
              'debtId': id,
              'sourceAccountId': accountId,
              'amount': additionalAmount,
              'date': now.toIso8601String(),
              'note': (note != null && note.trim().isNotEmpty)
                  ? note.trim()
                  : 'Bayar Utang: ${debt.title} (${debt.personName})',
              'isRealized': 1,
            },
          );
        } else {
          // Terima piutang adalah pemasukan uang riil ke rekening
          int? effectiveCatId;
          final cats = await txn.query(
            'categories',
            where: "type = 'income' AND isActive = 1 AND (LOWER(name) LIKE '%piutang%' OR LOWER(name) = 'tambahan uang' OR LOWER(name) = 'lainnya')",
            orderBy: 'id ASC',
            limit: 1,
          );
          if (cats.isNotEmpty) {
            effectiveCatId = cats.first['id'] as int?;
          }

          await txn.insert(
            'transactions',
            TransactionModel(
              type: 'income',
              amount: additionalAmount,
              accountId: accountId,
              categoryId: effectiveCatId,
              note: (note != null && note.trim().isNotEmpty)
                  ? note.trim()
                  : 'Terima Piutang: ${debt.title} (${debt.personName})',
              date: now,
              createdAt: now,
            ).toMap(),
          );
        }
      }
    });
    final updated = await db.query('debts', where: 'id = ?', whereArgs: [id], limit: 1);
    if (updated.isNotEmpty) {
      await _syncDebtReminder(DebtModel.fromMap(updated.first));
    }
  }

  Future<void> toggleSettle(int id, bool currentStatus) async {
    final db = await AppDatabase.instance;
    await db.update(
      'debts',
      {'isSettled': currentStatus ? 0 : 1},
      where: 'id = ?',
      whereArgs: [id],
    );
    final rows = await db.query('debts', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isNotEmpty) {
      await _syncDebtReminder(DebtModel.fromMap(rows.first));
    }
  }

  Future<List<DebtModel>> getAllDebts({String? type}) async {
    final db = await AppDatabase.instance;
    final rows = await db.query(
      'debts',
      where: type != null ? 'type = ?' : null,
      whereArgs: type != null ? [type] : null,
      orderBy: 'isSettled ASC, dueDate ASC, id DESC',
    );
    return rows.map((e) => DebtModel.fromMap(e)).toList();
  }

  /// Menyisihkan / mengunci dana cicilan utang dari rekening tanpa memotong
  /// saldo fisik atau mencatat pengeluaran di Riwayat (isRealized = 0).
  Future<int> allocateFundsForDebt({
    required int debtId,
    required int accountId,
    required int amount,
    String? note,
  }) async {
    if (amount <= 0) return 0;
    final db = await AppDatabase.instance;
    final cleanNote = (note != null && note.trim().isNotEmpty)
        ? note.trim()
        : 'Sisihkan Cicilan Utang';
    return await db.insert('debt_contributions', {
      'debtId': debtId,
      'sourceAccountId': accountId,
      'amount': amount,
      'date': DateTime.now().toIso8601String(),
      'note': cleanNote,
      'isRealized': 0,
    });
  }

  /// Mengambil daftar alokasi dana cicilan yang masih terkunci (isRealized = 0)
  /// dikelompokkan per `debtId`.
  Future<Map<int, List<DebtContributionDetail>>> getPendingAllocationsMap() async {
    final db = await AppDatabase.instance;
    final rows = await db.rawQuery('''
      SELECT
        dc.*,
        a.name as accountName,
        a.colorHex as accountColorHex,
        a.iconCodePoint as accountIconCodePoint,
        a.logoKey as accountLogoKey
      FROM debt_contributions dc
      JOIN accounts a ON dc.sourceAccountId = a.id
      WHERE dc.isRealized = 0
      ORDER BY dc.date ASC, dc.id ASC
    ''');

    final Map<int, List<DebtContributionDetail>> grouped = {};
    for (final row in rows) {
      final sourceAccId = (row['sourceAccountId'] as num?)?.toInt();
      if (sourceAccId == null) continue;
      final detail = DebtContributionDetail(
        id: (row['id'] as num).toInt(),
        debtId: (row['debtId'] as num).toInt(),
        sourceAccountId: sourceAccId,
        amount: (row['amount'] as num).toInt(),
        date: DateTime.tryParse(row['date'] as String? ?? '') ?? DateTime.now(),
        note: row['note'] as String?,
        isRealized: ((row['isRealized'] as num?)?.toInt() ?? 0) == 1,
        accountName: row['accountName'] as String? ?? 'Rekening',
        accountColorHex: row['accountColorHex'] as String? ?? '0xFF38BDF8',
        accountIconCodePoint:
            (row['accountIconCodePoint'] as num?)?.toInt() ?? 0xe84f,
        accountLogoKey: row['accountLogoKey'] as String?,
      );
      grouped.putIfAbsent(detail.debtId, () => []).add(detail);
    }
    return grouped;
  }

  Future<int> getAllocatedAmountForDebt(int debtId) async {
    final db = await AppDatabase.instance;
    final res = await db.rawQuery(
      'SELECT COALESCE(SUM(amount), 0) as total FROM debt_contributions WHERE debtId = ? AND isRealized = 0',
      [debtId],
    );
    return (res.first['total'] as num?)?.toInt() ?? 0;
  }

  /// Membayarkan utang menggunakan dana yang sudah disisihkan (isRealized = 0 -> 1).
  /// Baru di tahap ini saldo fisik rekening terpotong dan masuk ke Riwayat transaksi.
  Future<int> realizePaymentFromAllocation({
    required int debtId,
    required int amount,
    String? note,
  }) async {
    if (amount <= 0) return 0;
    final db = await AppDatabase.instance;
    final now = DateTime.now();

    final realized = await db.transaction((txn) async {
      final debtRows =
          await txn.query('debts', where: 'id = ?', whereArgs: [debtId], limit: 1);
      if (debtRows.isEmpty) return 0;
      final debt = DebtModel.fromMap(debtRows.first);

      final pendingRows = await txn.query(
        'debt_contributions',
        where: 'debtId = ? AND isRealized = 0',
        whereArgs: [debtId],
        orderBy: 'date ASC, id ASC',
      );
      if (pendingRows.isEmpty) return 0;

      int remainingToRealize = amount;
      int totalRealized = 0;
      final Map<int, int> perAccountPaid = {};

      for (final row in pendingRows) {
        if (remainingToRealize <= 0) break;
        final rowId = (row['id'] as num).toInt();
        final rowAmt = (row['amount'] as num).toInt();
        final accId = (row['sourceAccountId'] as num?)?.toInt();
        if (rowAmt <= 0 || accId == null) continue;

        if (rowAmt <= remainingToRealize) {
          await txn.update(
            'debt_contributions',
            {'isRealized': 1},
            where: 'id = ?',
            whereArgs: [rowId],
          );
          perAccountPaid[accId] = (perAccountPaid[accId] ?? 0) + rowAmt;
          totalRealized += rowAmt;
          remainingToRealize -= rowAmt;
        } else {
          // Pecah baris: sisa tetap terkunci (isRealized = 0), yang dibayar jadi isRealized = 1
          await txn.update(
            'debt_contributions',
            {'amount': rowAmt - remainingToRealize},
            where: 'id = ?',
            whereArgs: [rowId],
          );
          await txn.insert('debt_contributions', {
            'debtId': debtId,
            'sourceAccountId': accId,
            'amount': remainingToRealize,
            'date': now.toIso8601String(),
            'note': (note != null && note.trim().isNotEmpty)
                ? note.trim()
                : 'Bayar Utang: ${debt.title} (${debt.personName})',
            'isRealized': 1,
          });
          perAccountPaid[accId] =
              (perAccountPaid[accId] ?? 0) + remainingToRealize;
          totalRealized += remainingToRealize;
          remainingToRealize = 0;
        }
      }

      if (totalRealized <= 0) return 0;

      final newPaid = debt.paidAmount + totalRealized;
      final isSettled = newPaid >= debt.totalAmount;
      await txn.update(
        'debts',
        {
          'paidAmount': newPaid,
          'isSettled': isSettled ? 1 : 0,
        },
        where: 'id = ?',
        whereArgs: [debtId],
      );

      final effectiveCatId = await _resolveDebtExpenseCategoryId(txn);
      final txNote = (note != null && note.trim().isNotEmpty)
          ? note.trim()
          : 'Bayar Utang: ${debt.title} (${debt.personName})';

      for (final entry in perAccountPaid.entries) {
        if (entry.value <= 0) continue;
        await txn.insert(
          'transactions',
          TransactionModel(
            type: 'expense',
            amount: entry.value,
            accountId: entry.key,
            categoryId: effectiveCatId,
            note: txNote,
            date: now,
            createdAt: now,
          ).toMap(),
        );
      }

      return totalRealized;
    });

    if (realized > 0) {
      final updated =
          await db.query('debts', where: 'id = ?', whereArgs: [debtId], limit: 1);
      if (updated.isNotEmpty) {
        await _syncDebtReminder(DebtModel.fromMap(updated.first));
      }
    }
    return realized;
  }

  /// Mengambil seluruh riwayat cicilan & alokasi terkunci untuk satu utang.
  Future<List<DebtContributionDetail>> getContributionHistoryForDebt(
    int debtId,
  ) async {
    final db = await AppDatabase.instance;
    final rows = await db.rawQuery('''
      SELECT
        dc.*,
        a.name as accountName,
        a.colorHex as accountColorHex,
        a.iconCodePoint as accountIconCodePoint,
        a.logoKey as accountLogoKey
      FROM debt_contributions dc
      LEFT JOIN accounts a ON dc.sourceAccountId = a.id
      WHERE dc.debtId = ?
      ORDER BY dc.isRealized ASC, dc.date DESC, dc.id DESC
    ''', [debtId]);

    return rows.map((row) {
      return DebtContributionDetail(
        id: (row['id'] as num).toInt(),
        debtId: (row['debtId'] as num).toInt(),
        sourceAccountId: (row['sourceAccountId'] as num?)?.toInt() ?? 0,
        amount: (row['amount'] as num).toInt(),
        date: DateTime.tryParse(row['date'] as String? ?? '') ?? DateTime.now(),
        note: row['note'] as String?,
        isRealized: ((row['isRealized'] as num?)?.toInt() ?? 0) == 1,
        accountName: row['accountName'] as String? ?? 'Rekening',
        accountColorHex: row['accountColorHex'] as String? ?? '0xFF38BDF8',
        accountIconCodePoint:
            (row['accountIconCodePoint'] as num?)?.toInt() ?? 0xe84f,
        accountLogoKey: row['accountLogoKey'] as String?,
      );
    }).toList();
  }

  /// Membatalkan/melepas satu alokasi dana cicilan yang masih terkunci (isRealized = 0)
  /// agar saldo kembali ke saldo siap pakai jika terjadi salah input nominal.
  Future<int> cancelPendingAllocation(int contributionId) async {
    final db = await AppDatabase.instance;
    return await db.delete(
      'debt_contributions',
      where: 'id = ? AND isRealized = 0',
      whereArgs: [contributionId],
    );
  }

  Future<int?> _resolveDebtExpenseCategoryId(DatabaseExecutor txn) async {
    final cats = await txn.query(
      'categories',
      where:
          "type = 'expense' AND isActive = 1 AND (LOWER(name) LIKE '%tagihan%' OR LOWER(name) LIKE '%utang%' OR LOWER(name) LIKE '%cicilan%' OR LOWER(name) = 'lainnya')",
      orderBy: 'id ASC',
      limit: 1,
    );
    if (cats.isNotEmpty) {
      return cats.first['id'] as int?;
    }
    return null;
  }
}

