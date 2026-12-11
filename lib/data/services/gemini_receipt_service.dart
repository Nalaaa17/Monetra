import 'dart:convert';

import '../models/category.dart';
import 'gemini_advisor_service.dart';

class ReceiptLineItem {
  final String name;
  final int amount;
  final int? categoryId;
  final String categoryName;

  const ReceiptLineItem({
    required this.name,
    required this.amount,
    this.categoryId,
    required this.categoryName,
  });
}

class ParsedReceiptBreakdown {
  final String? merchantName;
  final List<ReceiptLineItem> items;
  final int discountAmount;
  final int taxAmount;
  final int serviceAmount;

  const ParsedReceiptBreakdown({
    this.merchantName,
    required this.items,
    this.discountAmount = 0,
    this.taxAmount = 0,
    this.serviceAmount = 0,
  });

  int get subtotal => items.fold(0, (sum, item) => sum + item.amount);

  int get grandTotal =>
      (subtotal - discountAmount + taxAmount + serviceAmount).clamp(0, 1 << 60);

  double get taxPercent {
    final net = (subtotal - discountAmount).clamp(0, 1 << 60);
    if (net <= 0 || taxAmount <= 0) return 0;
    return double.parse(((taxAmount / net) * 100).toStringAsFixed(1));
  }

  double get servicePercent {
    final net = (subtotal - discountAmount).clamp(0, 1 << 60);
    if (net <= 0 || serviceAmount <= 0) return 0;
    return double.parse(((serviceAmount / net) * 100).toStringAsFixed(1));
  }
}

class GeminiReceiptService {
  static const List<String> _models = [
    'gemini-3.5-flash',
    'gemini-3.1-flash-lite',
    'gemini-3-flash-preview',
  ];

  static Future<ParsedReceiptBreakdown> parseReceiptItems({
    required String rawText,
    required List<Category> categories,
  }) async {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) {
      return const ParsedReceiptBreakdown(items: []);
    }

    await GeminiAdvisorService.loadSavedApiKey();
    if (GeminiAdvisorService.apiKey.isEmpty &&
        GeminiAdvisorService.httpPostOverride == null) {
      return parseFallback(rawText: trimmed, categories: categories);
    }

    final expenseCats = categories
        .where((c) => c.type == 'expense')
        .map((c) => c.name)
        .join(', ');
    final boundedRaw =
        trimmed.length > 1800 ? trimmed.substring(0, 1800) : trimmed;

    final payload = jsonEncode({
      'systemInstruction': {
        'parts': [
          {
            'text':
                'Ekstrak daftar item belanja dari teks struk menjadi JSON murni TANPA markdown. '
                'Format: {"merchant":string|null,"items":[{"name":string,"amount":int,"category":string}],"discount":int,"tax":int,"service":int}. '
                'Pilih category dari daftar: [$expenseCats].',
          }
        ],
      },
      'contents': [
        {
          'role': 'user',
          'parts': [
            {'text': boundedRaw}
          ],
        }
      ],
      'generationConfig': {
        'temperature': 0.1,
        'maxOutputTokens': 512,
      },
    });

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
          final text = GeminiAdvisorService.extractCandidateText(res.body);
          if (text != null && text.isNotEmpty) {
            final parsed = decodeBreakdownJson(
              rawJsonText: text,
              categories: categories,
            );
            if (parsed.items.isNotEmpty) return parsed;
          }
        }
        if (res.statusCode == 404 || res.statusCode == 503) continue;
        break;
      } catch (_) {
        break;
      }
    }

    return parseFallback(rawText: trimmed, categories: categories);
  }

  static ParsedReceiptBreakdown decodeBreakdownJson({
    required String rawJsonText,
    required List<Category> categories,
  }) {
    var s = rawJsonText.trim();
    if (s.startsWith('```')) {
      s = s.replaceFirst(RegExp(r'^```[a-zA-Z]*\s*'), '');
      s = s.replaceFirst(RegExp(r'\s*```$'), '');
    }
    final start = s.indexOf('{');
    final end = s.lastIndexOf('}');
    if (start != -1 && end != -1 && end >= start) {
      s = s.substring(start, end + 1);
    }

    final decoded = jsonDecode(s) as Map<String, dynamic>;
    final merchant = (decoded['merchant'] as String?)?.trim();
    final discount = (decoded['discount'] as num?)?.round() ?? 0;
    final tax = (decoded['tax'] as num?)?.round() ?? 0;
    final service = (decoded['service'] as num?)?.round() ?? 0;

    final rawItems = decoded['items'] as List<dynamic>? ?? const [];
    final items = <ReceiptLineItem>[];
    for (final entry in rawItems) {
      if (entry is! Map<String, dynamic>) continue;
      final name = (entry['name'] as String? ?? '').trim();
      final amount = (entry['amount'] as num?)?.round() ?? 0;
      if (name.isEmpty || amount <= 0) continue;

      final catHint = (entry['category'] as String? ?? '').trim();
      final matched = _matchExpenseCategory(catHint, categories);
      items.add(
        ReceiptLineItem(
          name: name,
          amount: amount,
          categoryId: matched?.id,
          categoryName:
              matched?.name ?? (catHint.isEmpty ? 'Lainnya' : catHint),
        ),
      );
    }

    return ParsedReceiptBreakdown(
      merchantName: merchant,
      items: items,
      discountAmount: discount < 0 ? 0 : discount,
      taxAmount: tax < 0 ? 0 : tax,
      serviceAmount: service < 0 ? 0 : service,
    );
  }

  /// Fallback offline parser jika tidak ada koneksi internet.
  static ParsedReceiptBreakdown parseFallback({
    required String rawText,
    required List<Category> categories,
  }) {
    final lines = rawText
        .split(RegExp(r'[\r\n]+'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    final skipWords = [
      'total',
      'subtotal',
      'tunai',
      'cash',
      'kembali',
      'change',
      'ppn',
      'tax',
      'pajak',
      'service',
      'diskon',
      'discount',
      'qris',
      'debit',
      'kredit',
    ];

    final lineAmountRegex = RegExp(r'([0-9]{1,3}(?:[.,][0-9]{3})+|[0-9]{4,})$');
    final items = <ReceiptLineItem>[];
    int tax = 0;
    int service = 0;
    int discount = 0;

    final defaultCat = _matchExpenseCategory('', categories);

    for (final line in lines) {
      final match = lineAmountRegex.firstMatch(line);
      if (match == null) continue;
      final digits = match.group(1)!.replaceAll(RegExp(r'[^0-9]'), '');
      final amount = int.tryParse(digits) ?? 0;
      if (amount < 500) continue;

      final namePart =
          line.substring(0, match.start).replaceAll(RegExp(r'[:\-]+$'), '').trim();
      if (namePart.isEmpty) continue;
      final lower = namePart.toLowerCase();

      if (lower.contains('ppn') || lower.contains('tax') || lower.contains('pajak')) {
        tax = amount;
        continue;
      }
      if (lower.contains('service')) {
        service = amount;
        continue;
      }
      if (lower.contains('diskon') || lower.contains('discount')) {
        discount = amount;
        continue;
      }
      if (skipWords.any(lower.contains)) continue;

      items.add(
        ReceiptLineItem(
          name: namePart,
          amount: amount,
          categoryId: defaultCat?.id,
          categoryName: defaultCat?.name ?? 'Belanja',
        ),
      );
    }

    return ParsedReceiptBreakdown(
      items: items,
      discountAmount: discount,
      taxAmount: tax,
      serviceAmount: service,
    );
  }

  static Category? _matchExpenseCategory(
    String hint,
    List<Category> categories,
  ) {
    final exp = categories.where((c) => c.type == 'expense').toList();
    if (exp.isEmpty) return null;
    if (hint.isNotEmpty) {
      final lower = hint.toLowerCase();
      for (final c in exp) {
        final cl = c.name.toLowerCase();
        if (cl == lower || cl.contains(lower) || lower.contains(cl)) {
          return c;
        }
      }
    }
    return exp.first;
  }
}
