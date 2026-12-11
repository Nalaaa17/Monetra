import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_typography.dart';
import '../../../core/utils/app_snack_bar.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../data/services/financial_advisor_service.dart';
import '../../../data/services/gemini_advisor_service.dart';
import '../../../shared/widgets/app_error_view.dart';
import '../../../shared/widgets/app_shimmer.dart';
import '../../home/providers/home_providers.dart';
import '../providers/advisor_provider.dart';

class FinancialAdvisorScreen extends ConsumerStatefulWidget {
  const FinancialAdvisorScreen({super.key});

  @override
  ConsumerState<FinancialAdvisorScreen> createState() =>
      _FinancialAdvisorScreenState();
}

class _FinancialAdvisorScreenState
    extends ConsumerState<FinancialAdvisorScreen> {
  final _aiQuestionCtrl = TextEditingController();
  bool _isAskingAi = false;
  String? _lastQuestion;
  String? _aiAnswer;
  String? _aiError;

  @override
  void dispose() {
    _aiQuestionCtrl.dispose();
    super.dispose();
  }

  Future<void> _askGemini(
    FinancialAdvisorReport report, [
    String? presetQuestion,
  ]) async {
    final q = (presetQuestion ?? _aiQuestionCtrl.text).trim();
    if (q.isEmpty || _isAskingAi) return;

    FocusScope.of(context).unfocus();
    setState(() {
      _isAskingAi = true;
      _lastQuestion = q;
      _aiError = null;
      if (presetQuestion == null) {
        _aiQuestionCtrl.clear();
      }
    });

    try {
      final answer = await GeminiAdvisorService.askAdvisor(
        report: report,
        question: q,
      );
      if (!mounted) return;
      setState(() {
        _aiAnswer = answer;
        _isAskingAi = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _aiError = e.toString();
        _isAskingAi = false;
      });
    }
  }

  Future<void> _showApiKeyDialog(BuildContext context) async {
    await GeminiAdvisorService.loadSavedApiKey();
    if (!context.mounted) return;
    final ctrl = TextEditingController(text: GeminiAdvisorService.apiKey);

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Gemini API Key (Opsional)'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
            hintText: 'AIza... (kosongkan untuk mode offline)',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await GeminiAdvisorService.saveCustomApiKey('');
              if (ctx.mounted) Navigator.pop(ctx);
              if (context.mounted) {
                AppSnackBar.showInfo(context, 'Mode AI Offline aktif');
              }
            },
            child: const Text('Pakai Offline'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.black,
            ),
            onPressed: () async {
              await GeminiAdvisorService.saveCustomApiKey(ctrl.text);
              if (ctx.mounted) Navigator.pop(ctx);
              if (context.mounted) {
                AppSnackBar.showSuccess(context, 'API Key disimpan');
              }
            },
            child: const Text(
              'Simpan',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
    Future<void>.delayed(const Duration(milliseconds: 300), ctrl.dispose);
  }

  Color _scoreColor(AdvisorHealthStatus status) {
    switch (status) {
      case AdvisorHealthStatus.sehat:
        return AppColors.tertiary;
      case AdvisorHealthStatus.waspada:
        return AppColors.primaryDark;
      case AdvisorHealthStatus.ketat:
        return AppColors.danger;
    }
  }

  @override
  Widget build(BuildContext context) {
    final advisorAsync = ref.watch(financialAdvisorProvider);

    return Scaffold(
      backgroundColor: AppColors.surfaceOf(context),
      appBar: AppBar(
        title: Text(
          'AI Advisor',
          style: AppTypography.titleLarge.copyWith(
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimaryOf(context),
          ),
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          IconButton(
            tooltip: 'API Key Opsional',
            icon: const Icon(Icons.vpn_key_outlined, size: 20),
            onPressed: () => _showApiKeyDialog(context),
          ),
          IconButton(
            tooltip: 'Muat Ulang',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () {
              ref.read(homeRefreshTriggerProvider.notifier).state++;
            },
          ),
        ],
      ),
      body: advisorAsync.when(
        data: (report) => Column(
          children: [
            _buildMetricsStrip(context, report),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.primary,
                onRefresh: () async {
                  ref.read(homeRefreshTriggerProvider.notifier).state++;
                  final f = ref.refresh(financialAdvisorProvider.future);
                  await f;
                },
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  children: [
                    _buildResponseArea(context, report),
                  ],
                ),
              ),
            ),
            _buildBottomComposer(context, report),
          ],
        ),
        loading: () => ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
          children: const [
            HeroCardSkeleton(height: 88),
            SizedBox(height: 16),
            HeroCardSkeleton(height: 160),
          ],
        ),
        error: (err, _) => AppErrorView(
          title: 'Gagal memuat AI Advisor',
          message: '$err',
          onRetry: () {
            ref.read(homeRefreshTriggerProvider.notifier).state++;
          },
        ),
      ),
    );
  }

  Widget _buildMetricsStrip(
    BuildContext context,
    FinancialAdvisorReport report,
  ) {
    final scoreColor = _scoreColor(report.healthStatus);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Row(
        children: [
          Expanded(
            child: _buildMetricChip(
              context,
              label: 'Saldo Bebas',
              value: CurrencyFormatter.format(report.dailyFreeBalance),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _buildMetricChip(
              context,
              label: 'Aman/Hr',
              value: CurrencyFormatter.format(report.safeToSpendPerDay),
            ),
          ),
          const SizedBox(width: 8),
          _buildMetricChip(
            context,
            label: 'Skor',
            value: '${report.cashHealthScore}/100',
            valueColor: scoreColor,
          ),
        ],
      ),
    );
  }

  Widget _buildMetricChip(
    BuildContext context, {
    required String label,
    required String value,
    Color? valueColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.cardOf(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.dividerOf(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.labelSmall.copyWith(
              fontSize: 10.5,
              color: AppColors.textSecondaryOf(context),
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: AppTypography.labelMedium.copyWith(
                fontWeight: FontWeight.w800,
                color: valueColor ?? AppColors.textPrimaryOf(context),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResponseArea(
    BuildContext context,
    FinancialAdvisorReport report,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (_isAskingAi) {
      return Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: AppColors.cardOf(context),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.dividerOf(context)),
        ),
        child: Row(
          children: [
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2.2,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Menganalisis data keuangan...',
                style: AppTypography.bodyMedium.copyWith(
                  color: AppColors.textSecondaryOf(context),
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (_aiError != null) {
      return AppErrorView(
        compact: true,
        title: 'Gagal memuat jawaban AI',
        message: _aiError,
        onRetry: () => _askGemini(report, _lastQuestion),
      );
    }

    if (_aiAnswer == null) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 36),
        decoration: BoxDecoration(
          color: AppColors.cardOf(context),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.dividerOf(context)),
        ),
        child: Column(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.14),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.auto_awesome_rounded,
                color: isDark ? AppColors.primary : AppColors.primaryDark,
                size: 24,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Tanya AI Keuangan',
              style: AppTypography.titleSmall.copyWith(
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimaryOf(context),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.cardOf(context),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.dividerOf(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.auto_awesome_rounded,
                size: 16,
                color: isDark ? AppColors.primary : AppColors.primaryDark,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _lastQuestion ?? 'Jawaban AI',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.labelMedium.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimaryOf(context),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Salin',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  Icons.copy_rounded,
                  size: 18,
                  color: AppColors.textSecondaryOf(context),
                ),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: _aiAnswer!));
                  AppSnackBar.showSuccess(context, 'Jawaban disalin');
                },
              ),
              IconButton(
                tooltip: 'Reset',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: AppColors.textSecondaryOf(context),
                ),
                onPressed: () {
                  setState(() {
                    _aiAnswer = null;
                    _lastQuestion = null;
                  });
                },
              ),
            ],
          ),
          const Divider(height: 16),
          SelectableText(
            _aiAnswer!,
            style: AppTypography.bodyMedium.copyWith(
              color: AppColors.textPrimaryOf(context),
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomComposer(
    BuildContext context,
    FinancialAdvisorReport report,
  ) {
    const presets = [
      'Evaluasi Bulan Ini',
      'Cara Hemat',
      'Prioritas Utang & Target',
      'Batas Jajan Harian',
    ];

    return Container(
      decoration: BoxDecoration(
        color: AppColors.cardOf(context),
        border: Border(top: BorderSide(color: AppColors.dividerOf(context))),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 34,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: presets.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final label = presets[index];
                    return ActionChip(
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                      label: Text(
                        label,
                        style: AppTypography.labelSmall.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      backgroundColor: AppColors.surfaceOf(context),
                      side: BorderSide(color: AppColors.dividerOf(context)),
                      onPressed: _isAskingAi
                          ? null
                          : () => _askGemini(report, label),
                    );
                  },
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _aiQuestionCtrl,
                      maxLength: 220,
                      buildCounter: (
                        _, {
                        required currentLength,
                        required isFocused,
                        maxLength,
                      }) =>
                          null,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _askGemini(report),
                      decoration: InputDecoration(
                        hintText: 'Tanya seputar keuanganmu...',
                        isDense: true,
                        filled: true,
                        fillColor: AppColors.surfaceOf(context),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide:
                              BorderSide(color: AppColors.dividerOf(context)),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide:
                              BorderSide(color: AppColors.dividerOf(context)),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Material(
                    color: AppColors.primary,
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: _isAskingAi ? null : () => _askGemini(report),
                      child: const SizedBox(
                        width: 46,
                        height: 46,
                        child: Icon(
                          Icons.send_rounded,
                          color: Colors.black,
                          size: 20,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
