import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/account.dart';
import '../models/category.dart';
import 'gemini_advisor_service.dart';

class ParsedSmartTransaction {
  final String type; // 'expense' | 'income'
  final int amount;
  final int? accountId;
  final String accountName;
  final int? categoryId;
  final String categoryName;
  final String note;

  const ParsedSmartTransaction({
    required this.type,
    required this.amount,
    this.accountId,
    required this.accountName,
    this.categoryId,
    required this.categoryName,
    required this.note,
  });
}

class GeminiTransactionParserService {
  static const List<String> _models = [
    'gemini-3.5-flash',
    'gemini-3.1-flash-lite',
    'gemini-3-flash-preview',
  ];

  static Future<List<ParsedSmartTransaction>> parse({
    required String input,
    required List<Account> accounts,
    required List<Category> categories,
  }) async {
    final trimmed = input.trim();
    if (trimmed.isEmpty) {
      throw const GeminiAdvisorException('Masukkan catatan transaksi.');
    }
    final boundedInput =
        trimmed.length > 220 ? trimmed.substring(0, 220) : trimmed;

    await GeminiAdvisorService.loadSavedApiKey();
    if (GeminiAdvisorService.apiKey.isEmpty &&
        GeminiAdvisorService.httpPostOverride == null) {
      return parseLocally(
        input: boundedInput,
        accounts: accounts,
        categories: categories,
      );
    }

    final accNames = accounts.map((a) => a.name).join(', ');
    final expenseCats = categories
        .where((c) => c.type == 'expense')
        .map((c) => c.name)
        .join(', ');
    final incomeCats = categories
        .where((c) => c.type == 'income')
        .map((c) => c.name)
        .join(', ');

    final payload = jsonEncode({
      'systemInstruction': {
        'parts': [
          {
            'text':
                'Ubah kalimat transaksi Indonesia menjadi JSON array murni TANPA markdown. '
                'Format tiap item: {"type":"expense|income","amount":int,"account":"nama_rekening","category":"nama_kategori","note":"catatan_singkat"}. '
                'Gunakan rekening dari daftar jika cocok: [$accNames]. '
                'Kategori expense: [$expenseCats]. Kategori income: [$incomeCats]. '
                'Jika bukan transaksi keuangan, kembalikan [].',
          }
        ],
      },
      'contents': [
        {
          'role': 'user',
          'parts': [
            {'text': boundedInput}
          ],
        }
      ],
      'generationConfig': {
        'temperature': 0.1,
        'maxOutputTokens': 320,
      },
    });

    GeminiAdvisorException? lastError;
    for (final model in _models) {
      final uri = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent',
      );
      try {
        final res = await GeminiAdvisorService.postJson(
          uri,
          {
            'Content-Type': 'application/json',
            'x-goog-api-key': GeminiAdvisorService.apiKey,
          },
          payload,
        );

        if (res.statusCode >= 200 && res.statusCode < 300) {
          final rawText = GeminiAdvisorService.extractCandidateText(res.body);
          if (rawText == null || rawText.isEmpty) {
            throw const GeminiAdvisorException(
              'AI tidak mengembalikan hasil.',
            );
          }
          return decodeResponseJson(
            rawText: rawText,
            accounts: accounts,
            categories: categories,
          );
        }

        lastError = GeminiAdvisorException('HTTP ${res.statusCode}');
        if (res.statusCode == 404 || res.statusCode == 503) continue;
        throw lastError;
      } on SocketException {
        throw const GeminiAdvisorException(
          'Tidak ada koneksi internet.',
        );
      } on TimeoutException {
        throw const GeminiAdvisorException('Koneksi ke Gemini timeout.');
      } on GeminiAdvisorException {
        rethrow;
      } catch (e) {
        throw GeminiAdvisorException('Gagal memproses input: $e');
      }
    }

    throw lastError ??
        const GeminiAdvisorException('Gagal menghubungi Gemini.');
  }

  /// Parser lokal 100% offline untuk kalimat transaksi Indonesia (multi-item).
  static List<ParsedSmartTransaction> parseLocally({
    required String input,
    required List<Account> accounts,
    required List<Category> categories,
  }) {
    final segments = input
        .split(RegExp(r'[,;\n]+|\s+(?:dan|lalu|terus)\s+', caseSensitive: false))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    final amountRegex = RegExp(
      r'(\d+(?:[.,]\d+)?)\s*(jt|juta|rb|ribu|k)?',
      caseSensitive: false,
    );
    const incomeWords = [
      'gaji',
      'gajian',
      'masuk',
      'terima',
      'dapat',
      'bonus',
      'omzet',
      'jual',
      'penjualan',
      'freelance',
      'dividen',
      'refund',
      'cashback',
    ];

    final results = <ParsedSmartTransaction>[];
    for (final seg in segments) {
      final matches = amountRegex.allMatches(seg).toList();
      if (matches.isEmpty) continue;

      int parsedAmount = 0;
      RegExpMatch? chosenMatch;
      for (final m in matches) {
        final rawNum = m.group(1)!.replaceAll(',', '.');
        final unit = (m.group(2) ?? '').toLowerCase();
        int amt = 0;
        if (unit == 'jt' || unit == 'juta') {
          final val = double.tryParse(rawNum) ?? 0;
          amt = (val * 1000000).round();
        } else if (unit == 'rb' || unit == 'ribu' || unit == 'k') {
          final val = double.tryParse(rawNum) ?? 0;
          amt = (val * 1000).round();
        } else {
          final digits = m.group(1)!.replaceAll(RegExp(r'[^0-9]'), '');
          amt = int.tryParse(digits) ?? 0;
        }
        if (amt >= 100) {
          parsedAmount = amt;
          chosenMatch = m;
          break;
        }
      }
      if (parsedAmount <= 0 || chosenMatch == null) continue;

      final lower = seg.toLowerCase();
      final type = incomeWords.any(lower.contains) ? 'income' : 'expense';

      Account? matchedAccount;
      for (final acc in accounts) {
        final accLower = acc.name.toLowerCase();
        if (accLower.isNotEmpty && lower.contains(accLower)) {
          matchedAccount = acc;
          break;
        }
      }
      matchedAccount ??= _matchAccount('', accounts);

      Category? matchedCategory;
      final sameTypeCats = categories.where((c) => c.type == type).toList();
      for (final cat in sameTypeCats) {
        final catWords = cat.name.toLowerCase().split(RegExp(r'[\s&/]+'));
        if (catWords.any((w) => w.length >= 3 && lower.contains(w))) {
          matchedCategory = cat;
          break;
        }
      }
      matchedCategory ??= _guessCategoryByKeyword(lower, sameTypeCats) ??
          _matchCategory('', type, categories);

      var note = seg.replaceRange(chosenMatch.start, chosenMatch.end, '').trim();
      note = note
          .replaceAll(
            RegExp(r'\b(beli|bayar|pakai|via|dari|ke|untuk|rp|idr)\b',
                caseSensitive: false),
            ' ',
          )
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (matchedAccount != null) {
        note = note
            .replaceAll(
              RegExp(RegExp.escape(matchedAccount.name), caseSensitive: false),
              '',
            )
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
      }
      if (note.isEmpty) {
        note = matchedCategory?.name ?? 'Transaksi';
      } else {
        note = note[0].toUpperCase() + note.substring(1);
      }

      results.add(
        ParsedSmartTransaction(
          type: type,
          amount: parsedAmount,
          accountId: matchedAccount?.id,
          accountName: matchedAccount?.name ?? 'Utama',
          categoryId: matchedCategory?.id,
          categoryName: matchedCategory?.name ?? 'Lainnya',
          note: note,
        ),
      );
    }
    return results;
  }

  static Category? _guessCategoryByKeyword(
    String lower,
    List<Category> sameTypeCats,
  ) {
    const keywordToCat = <String, List<String>>{
      'makan': ['makan', 'kopi', 'minum', 'bakso', 'nasi', 'snack', 'cafe', 'resto'],
      'transport': ['bensin', 'bbm', 'parkir', 'tol', 'ojol', 'gojek', 'grab', 'kereta'],
      'belanja': ['belanja', 'sabun', 'baju', 'indomaret', 'alfamart', 'shopee', 'tokped'],
      'tagihan': ['listrik', 'air', 'wifi', 'internet', 'pulsa', 'paket', 'pln', 'pdam'],
      'hiburan': ['nonton', 'bioskop', 'game', 'netflix', 'spotify'],
      'gaji': ['gaji', 'gajian', 'upah'],
      'bonus': ['bonus', 'thr', 'insentif'],
    };

    for (final entry in keywordToCat.entries) {
      if (entry.value.any(lower.contains)) {
        for (final cat in sameTypeCats) {
          if (cat.name.toLowerCase().contains(entry.key)) {
            return cat;
          }
        }
      }
    }
    return null;
  }

  static List<ParsedSmartTransaction> decodeResponseJson({
    required String rawText,
    required List<Account> accounts,
    required List<Category> categories,
  }) {
    final cleaned = _stripCodeFence(rawText);
    final decoded = jsonDecode(cleaned);
    if (decoded is! List) return const [];

    final results = <ParsedSmartTransaction>[];
    for (final entry in decoded) {
      if (entry is! Map<String, dynamic>) continue;
      final rawType = (entry['type'] as String? ?? 'expense').toLowerCase();
      final type = rawType == 'income' ? 'income' : 'expense';
      final amount = (entry['amount'] as num?)?.round() ?? 0;
      if (amount <= 0) continue;

      final accHint = (entry['account'] as String? ?? '').trim();
      final matchedAccount = _matchAccount(accHint, accounts);

      final catHint = (entry['category'] as String? ?? '').trim();
      final matchedCategory = _matchCategory(catHint, type, categories);

      final note = (entry['note'] as String? ?? '').trim();

      results.add(
        ParsedSmartTransaction(
          type: type,
          amount: amount,
          accountId: matchedAccount?.id,
          accountName: matchedAccount?.name ?? (accHint.isEmpty ? 'Utama' : accHint),
          categoryId: matchedCategory?.id,
          categoryName:
              matchedCategory?.name ?? (catHint.isEmpty ? 'Lainnya' : catHint),
          note: note.isEmpty ? (matchedCategory?.name ?? 'Transaksi') : note,
        ),
      );
    }
    return results;
  }

  static String _stripCodeFence(String text) {
    var s = text.trim();
    if (s.startsWith('```')) {
      s = s.replaceFirst(RegExp(r'^```[a-zA-Z]*\s*'), '');
      s = s.replaceFirst(RegExp(r'\s*```$'), '');
    }
    final start = s.indexOf('[');
    final end = s.lastIndexOf(']');
    if (start != -1 && end != -1 && end >= start) {
      return s.substring(start, end + 1);
    }
    return s;
  }

  static Account? _matchAccount(String hint, List<Account> accounts) {
    if (accounts.isEmpty) return null;
    if (hint.isNotEmpty) {
      final lower = hint.toLowerCase();
      for (final acc in accounts) {
        final accLower = acc.name.toLowerCase();
        if (accLower == lower ||
            accLower.contains(lower) ||
            lower.contains(accLower)) {
          return acc;
        }
      }
    }
    return accounts.firstWhere(
      (a) => !a.isSavings,
      orElse: () => accounts.first,
    );
  }

  static Category? _matchCategory(
    String hint,
    String type,
    List<Category> categories,
  ) {
    final sameType = categories.where((c) => c.type == type).toList();
    if (sameType.isEmpty) return null;
    if (hint.isNotEmpty) {
      final lower = hint.toLowerCase();
      for (final cat in sameType) {
        final catLower = cat.name.toLowerCase();
        if (catLower == lower ||
            catLower.contains(lower) ||
            lower.contains(catLower)) {
          return cat;
        }
      }
    }
    return sameType.first;
  }
}
