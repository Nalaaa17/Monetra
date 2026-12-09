import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_typography.dart';
import '../../../core/utils/app_snack_bar.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../data/models/transaction.dart';
import '../../../data/services/gemini_transaction_parser_service.dart';
import '../../../shared/providers/repository_providers.dart';
import '../../../shared/widgets/app_error_view.dart';
import '../../home/providers/home_providers.dart';

class SmartInputSheet extends ConsumerStatefulWidget {
  final ValueChanged<ParsedSmartTransaction>? onFillSingle;

  const SmartInputSheet({super.key, this.onFillSingle});

  static Future<bool?> show(
    BuildContext context, {
    ValueChanged<ParsedSmartTransaction>? onFillSingle,
  }) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SmartInputSheet(onFillSingle: onFillSingle),
    );
  }

  @override
  ConsumerState<SmartInputSheet> createState() => _SmartInputSheetState();
}

class _SmartInputSheetState extends ConsumerState<SmartInputSheet> {
  final _inputCtrl = TextEditingController();
  bool _isParsing = false;
  bool _isSaving = false;
  String? _error;
  List<ParsedSmartTransaction> _items = const [];

  @override
  void dispose() {
    _inputCtrl.dispose();
    super.dispose();
  }

  Future<void> _parseInput() async {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty || _isParsing) return;

    FocusScope.of(context).unfocus();
    setState(() {
      _isParsing = true;
      _error = null;
    });

    try {
      final accounts =
          await ref.read(accountRepositoryProvider).getAllAccounts();
      final categories =
          await ref.read(categoryRepositoryProvider).getAllCategories();

      final parsed = await GeminiTransactionParserService.parse(
        input: text,
        accounts: accounts,
        categories: categories,
      );

      if (!mounted) return;
      if (parsed.isEmpty) {
        setState(() {
          _items = const [];
          _error = 'Tidak ada transaksi terdeteksi. Coba tulis nominal & item.';
          _isParsing = false;
        });
        return;
      }

      setState(() {
        _items = parsed;
        _isParsing = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _isParsing = false;
      });
    }
  }

  Future<void> _saveAll() async {
    if (_items.isEmpty || _isSaving) return;
    setState(() => _isSaving = true);

    try {
      final txRepo = ref.read(transactionRepositoryProvider);
      final now = DateTime.now();

      for (final item in _items) {
        if (item.accountId == null) continue;
        await txRepo.insertTransaction(
          TransactionModel(
            type: item.type,
            amount: item.amount,
            accountId: item.accountId!,
            categoryId: item.categoryId,
            note: item.note,
            date: now,
            createdAt: now,
          ),
        );
      }

      ref.read(homeRefreshTriggerProvider.notifier).state++;
      if (!mounted) return;
      Navigator.pop(context, true);
      AppSnackBar.showSuccess(
        context,
        '${_items.length} transaksi berhasil dicatat!',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Gagal menyimpan: $e';
        _isSaving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom +
        MediaQuery.of(context).padding.bottom;

    return Container(
      decoration: BoxDecoration(
        color: AppColors.cardOf(context),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(20, 12, 20, bottomInset + 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                const Icon(
                  Icons.auto_awesome_rounded,
                  size: 18,
                  color: AppColors.primaryDark,
                ),
                const SizedBox(width: 8),
                Text(
                  'AI Smart Input',
                  style: AppTypography.titleMedium.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const Spacer(),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close_rounded, size: 20),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _inputCtrl,
                    maxLength: 220,
                    buildCounter: (
                      _, {
                      required currentLength,
                      required isFocused,
                      maxLength,
                    }) =>
                        null,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _parseInput(),
                    decoration: InputDecoration(
                      hintText: 'Contoh: bensin 50rb BCA, kopi 25rb GoPay',
                      isDense: true,
                      filled: true,
                      fillColor: AppColors.surfaceOf(context),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide:
                            BorderSide(color: AppColors.dividerOf(context)),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 13,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: _isParsing ? null : _parseInput,
                  child: _isParsing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.black,
                          ),
                        )
                      : const Text(
                          'Proses',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              AppErrorView(
                compact: true,
                title: 'Gagal memproses',
                message: _error,
                onRetry: _parseInput,
              ),
            ],
            if (_items.isNotEmpty) ...[
              const SizedBox(height: 14),
              ...List.generate(_items.length, (i) {
                final item = _items[i];
                final isExp = item.type == 'expense';
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceOf(context),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.dividerOf(context)),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        isExp
                            ? Icons.arrow_upward_rounded
                            : Icons.arrow_downward_rounded,
                        size: 16,
                        color: isExp ? AppColors.danger : AppColors.tertiary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.note,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.bodyMedium.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              '${item.categoryName} • ${item.accountName}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.labelSmall.copyWith(
                                color: AppColors.textSecondaryOf(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        CurrencyFormatter.format(item.amount),
                        style: AppTypography.labelMedium.copyWith(
                          fontWeight: FontWeight.w800,
                          color: isExp ? AppColors.danger : AppColors.tertiary,
                        ),
                      ),
                      if (_items.length > 1)
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.close_rounded, size: 16),
                          onPressed: () {
                            setState(() {
                              _items = List.of(_items)..removeAt(i);
                            });
                          },
                        ),
                    ],
                  ),
                );
              }),
              const SizedBox(height: 8),
              Row(
                children: [
                  if (_items.length == 1 && widget.onFillSingle != null) ...[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _isSaving
                            ? null
                            : () {
                                Navigator.pop(context, false);
                                widget.onFillSingle!(_items.first);
                              },
                        child: const Text('Isi Form'),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    flex: 2,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: _isSaving ? null : _saveAll,
                      child: Text(
                        _items.length == 1
                            ? 'Simpan Langsung'
                            : 'Simpan (${_items.length})',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
