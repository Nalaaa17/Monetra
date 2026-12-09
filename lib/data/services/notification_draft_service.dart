import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../features/home/providers/home_providers.dart';

class NotificationDraft {
  final String id;
  final String bankName;
  final String type; // 'expense' | 'income'
  final int amount;
  final String note;
  final DateTime timestamp;

  const NotificationDraft({
    required this.id,
    required this.bankName,
    required this.type,
    required this.amount,
    required this.note,
    required this.timestamp,
  });

  factory NotificationDraft.fromMap(Map<String, dynamic> map) {
    final tsMillis = (map['timestamp'] as num?)?.toInt() ?? 0;
    return NotificationDraft(
      id: map['id'] as String? ?? '',
      bankName: map['bankName'] as String? ?? 'Bank',
      type: (map['type'] as String?) == 'income' ? 'income' : 'expense',
      amount: (map['amount'] as num?)?.toInt() ?? 0,
      note: map['note'] as String? ?? '',
      timestamp: tsMillis > 0
          ? DateTime.fromMillisecondsSinceEpoch(tsMillis)
          : DateTime.now(),
    );
  }
}

class NotificationDraftParser {
  static final RegExp _amountRegex = RegExp(
    r'(?:RP|IDR)\.?\s*([0-9][0-9.,]{1,15})',
    caseSensitive: false,
  );

  static const List<String> _incomeKeywords = [
    'dana masuk',
    'transfer masuk',
    'saldo masuk',
    'uang masuk',
    'kredit',
    'diterima',
    'top up berhasil',
    'cashback',
    'menerima',
  ];

  static const List<String> _txKeywords = [
    'rp',
    'idr',
    'transaksi',
    'pembayaran',
    'bayar',
    'transfer',
    'debit',
    'qris',
    'berhasil',
    'keluar',
    'masuk',
    'top up',
  ];

  static NotificationDraft? parse({
    required String bankName,
    required String title,
    required String text,
    DateTime? timestamp,
  }) {
    final combined = '$title $text'.trim();
    if (combined.isEmpty) return null;

    final lower = combined.toLowerCase();
    if (!_txKeywords.any(lower.contains)) return null;

    final match = _amountRegex.firstMatch(combined);
    if (match == null) return null;

    var rawNum = match.group(1)!.trim();
    if (rawNum.contains(',') && rawNum.split(',').last.length == 2) {
      rawNum = rawNum.substring(0, rawNum.lastIndexOf(','));
    }
    final digits = rawNum.replaceAll(RegExp(r'[^0-9]'), '');
    final amount = int.tryParse(digits) ?? 0;
    if (amount <= 0) return null;

    final isIncome = _incomeKeywords.any(lower.contains);
    final noteSource = text.trim().isNotEmpty ? text.trim() : combined;
    final note = '$bankName: $noteSource';

    return NotificationDraft(
      id: '${bankName}_${amount}_${(timestamp ?? DateTime.now()).millisecondsSinceEpoch}',
      bankName: bankName,
      type: isIncome ? 'income' : 'expense',
      amount: amount,
      note: note.length > 90 ? note.substring(0, 90) : note,
      timestamp: timestamp ?? DateTime.now(),
    );
  }
}

class NotificationDraftService {
  static const MethodChannel _channel =
      MethodChannel('com.monetra.monetra/notif_listener');

  /// Hook opsional untuk pengujian unit/widget tanpa platform channel Android.
  static Future<List<NotificationDraft>> Function()? draftsOverride;
  static Future<bool> Function()? permissionOverride;

  static Future<bool> isPermissionGranted() async {
    if (permissionOverride != null) return permissionOverride!();
    if (!Platform.isAndroid) return false;
    try {
      final granted = await _channel.invokeMethod<bool>('isPermissionGranted');
      return granted ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openSettings() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('openSettings');
    } catch (_) {}
  }

  static Future<List<NotificationDraft>> getPendingDrafts() async {
    if (draftsOverride != null) return draftsOverride!();
    if (!Platform.isAndroid) return const [];
    try {
      final raw = await _channel.invokeMethod<String>('getPendingDrafts');
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(NotificationDraft.fromMap)
          .where((d) => d.amount > 0)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<void> removeDraft(String id) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('removeDraft', {'id': id});
    } catch (_) {}
  }

  static Future<void> clearAllDrafts() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('clearAllDrafts');
    } catch (_) {}
  }
}

final pendingNotificationDraftsProvider =
    FutureProvider<List<NotificationDraft>>((ref) async {
  ref.watch(homeRefreshTriggerProvider);
  return NotificationDraftService.getPendingDrafts();
});
