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
    'gemini-2.5-flash',
    'gemini-2.0-flash',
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
        'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=${GeminiAdvisorService.apiKey}',
      );
      try {
        final res = await GeminiAdvisorService.postJson(
          uri,
          const {'Content-Type': 'application/json'},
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
        if (res.statusCode == 404) continue;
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
