import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_typography.dart';
import '../../../core/utils/app_snack_bar.dart';
import '../../../data/services/biometric_service.dart';
import '../../security/providers/security_providers.dart';

class SecuritySettingsScreen extends ConsumerWidget {
  const SecuritySettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isBiometricEnabled = ref.watch(biometricLockEnabledProvider);
    final isLockOnResume = ref.watch(lockOnResumeEnabledProvider);
    final hardwareSupportedAsync = ref.watch(
      biometricHardwareSupportedProvider,
    );

    return Scaffold(
      backgroundColor: AppColors.surfaceOf(context),
      appBar: AppBar(
        title: Text(
          'Keamanan & Biometrik',
          style: AppTypography.titleLarge.copyWith(
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimaryOf(context),
          ),
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        children: [
          // 1. Badge Status Hardware Biometrik
          hardwareSupportedAsync.when(
            data: (isSupported) => Align(
              alignment: Alignment.centerLeft,
              child: _buildHardwareStatusBadge(context, isSupported, isDark),
            ),
            loading: () => const SizedBox.shrink(),
            error: (_, _) => const SizedBox.shrink(),
          ),
          const SizedBox(height: 14),

          // 2. Pengaturan Kunci
          Container(
            decoration: BoxDecoration(
              color: AppColors.cardOf(context),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isDark ? Colors.grey.shade800 : Colors.grey.shade200,
              ),
            ),
            child: Column(
              children: [
                SwitchListTile(
                  value: isBiometricEnabled,
                  activeThumbColor: AppColors.primary,
                  secondary: Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.fingerprint_rounded,
                      color: isDark ? AppColors.primary : AppColors.primaryDark,
                      size: 22,
                    ),
                  ),
                  title: Text(
                    'Kunci Sidik Jari / PIN',
                    style: AppTypography.titleSmall.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: Text(
                    'Wajibkan saat aplikasi dibuka',
                    style: AppTypography.bodySmall.copyWith(
                      color: AppColors.textSecondaryOf(context),
                      fontSize: 12,
                    ),
                  ),
                  onChanged: (val) async {
                    if (val) {
                      // Verifikasi sidik jari/PIN terlebih dahulu sebelum mengaktifkan
                      final ok = await BiometricService.authenticate(
                        localizedReason: 'Konfirmasi sidik jari atau PIN untuk mengaktifkan kunci aplikasi',
                      );
                      if (ok) {
                        await ref
                            .read(biometricLockEnabledProvider.notifier)
                            .setEnabled(true);
                        if (context.mounted) {
                          AppSnackBar.showSuccess(
                            context,
                            'Kunci biometrik berhasil diaktifkan',
                          );
                        }
                      }
                    } else {
                      // Mematikan kunci
                      final ok = await BiometricService.authenticate(
                        localizedReason: 'Konfirmasi sidik jari atau PIN untuk menonaktifkan kunci aplikasi',
                      );
                      if (ok) {
                        await ref
                            .read(biometricLockEnabledProvider.notifier)
                            .setEnabled(false);
                        if (context.mounted) {
                          AppSnackBar.showInfo(
                            context,
                            'Kunci biometrik dinonaktifkan',
                          );
                        }
                      }
                    }
                  },
                ),
                if (isBiometricEnabled) ...[
                  const Divider(height: 1),
                  SwitchListTile(
                    value: isLockOnResume,
                    activeThumbColor: AppColors.primary,
                    secondary: Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: Colors.blue.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.screen_lock_portrait_rounded,
                        color: Colors.blue,
                        size: 20,
                      ),
                    ),
                    title: Text(
                      'Kunci Saat Keluar',
                      style: AppTypography.titleSmall.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      'Kunci otomatis saat pindah aplikasi',
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.textSecondaryOf(context),
                        fontSize: 12,
                      ),
                    ),
                    onChanged: (val) async {
                      await ref
                          .read(lockOnResumeEnabledProvider.notifier)
                          .setEnabled(val);
                    },
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),

          // 3. Tombol Uji Coba Sensor
          OutlinedButton.icon(
            onPressed: () async {
              final ok = await BiometricService.authenticate(
                localizedReason: 'Uji coba verifikasi biometrik Monetra',
              );
              if (context.mounted) {
                if (ok) {
                  AppSnackBar.showSuccess(
                    context,
                    'Sensor biometrik berfungsi normal',
                  );
                } else {
                  AppSnackBar.showWarning(
                    context,
                    'Verifikasi dibatalkan atau tidak cocok',
                  );
                }
              }
            },
            icon: const Icon(Icons.touch_app_rounded, size: 20),
            label: const Text('Tes Sensor'),
            style: OutlinedButton.styleFrom(
              foregroundColor: isDark ? AppColors.primary : AppColors.primaryDark,
              side: BorderSide(
                color: isDark ? AppColors.primary : AppColors.primaryDark,
                width: 1.2,
              ),
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHardwareStatusBadge(
    BuildContext context,
    bool isSupported,
    bool isDark,
  ) {
    final badgeColor = isSupported
        ? (isDark ? Colors.greenAccent.shade200 : const Color(0xFF059669))
        : (isDark ? Colors.amber.shade200 : Colors.amber.shade900);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: (isSupported ? const Color(0xFF059669) : Colors.amber)
            .withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isSupported
                ? Icons.verified_user_rounded
                : Icons.lock_outline_rounded,
            color: badgeColor,
            size: 15,
          ),
          const SizedBox(width: 6),
          Text(
            isSupported ? 'Biometrik Aktif' : 'PIN / Pola Layar',
            style: AppTypography.labelSmall.copyWith(
              fontWeight: FontWeight.w700,
              color: badgeColor,
              fontSize: 11.5,
            ),
          ),
        ],
      ),
    );
  }
}
