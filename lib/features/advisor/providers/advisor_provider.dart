import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../data/services/financial_advisor_service.dart';
import '../../home/providers/home_providers.dart';
import '../../profile/providers/profile_provider.dart';

final financialAdvisorProvider =
    FutureProvider<FinancialAdvisorReport>((ref) async {
  ref.watch(homeRefreshTriggerProvider);
  final isBusiness =
      ref.watch(activeProfileProvider).valueOrNull?.isBusiness ?? false;
  return FinancialAdvisorService.generateCurrentReport(
    isBusiness: isBusiness,
  );
});
