import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/ngam_surface_tokens.dart';
import '../../widgets/glass_toast.dart';
import '../../widgets/glass_bottom_sheet.dart';

/// NgamTeamsService — Centralized service to coordinate interactions
/// between Ngam Business (Owner / Manager) and Ngam Teams (Staff / Crew).
class NgamTeamsService {
  static const String appScheme = 'ngamteams://open';
  static const String apkDownloadUrl = 'https://github.com/Ngam-Teams/Ngam_Teams/releases';
  static const String packageName = 'com.ngam.teams';

  /// Attempts to launch the Ngam Teams application.
  /// If not installed or cannot be opened, gracefully redirects to the APK release page.
  static Future<void> launchTeamsApp(BuildContext context) async {
    try {
      final schemeUri = Uri.parse(appScheme);
      final apkUri = Uri.parse(apkDownloadUrl);

      bool launched = false;
      if (!kIsWeb && await canLaunchUrl(schemeUri)) {
        launched = await launchUrl(schemeUri, mode: LaunchMode.externalApplication);
      }

      if (!launched) {
        if (context.mounted) {
          showGlassToast(
            context,
            'Aplikasi Ngam Teams belum dipasang. Membuka pautan muat turun APK...',
          );
        }
        await launchUrl(apkUri, mode: LaunchMode.externalApplication);
      }
    } catch (e) {
      debugPrint('[NgamTeamsService] Error launching Ngam Teams: $e');
      final apkUri = Uri.parse(apkDownloadUrl);
      await launchUrl(apkUri, mode: LaunchMode.externalApplication);
    }
  }

  /// Directly opens the GitHub releases download page in external browser.
  static Future<void> openDownloadReleases(BuildContext context) async {
    try {
      final uri = Uri.parse(apkDownloadUrl);
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (e) {
      if (context.mounted) {
        showGlassToast(context, 'Gagal membuka pautan muat turun: $e', isError: true);
      }
    }
  }

  /// Copies a WhatsApp-ready invitation message with steps and APK download link.
  static void copyStaffInvite(
    BuildContext context, {
    String? businessName,
    String? staffName,
    String? staffCode,
    String? email,
  }) {
    final biz = businessName ?? 'perniagaan ini';
    final name = staffName != null && staffName.trim().isNotEmpty ? staffName.trim() : 'krew';
    final codeLine = staffCode != null && staffCode.trim().isNotEmpty
       ?'\n Kod Staf anda: $staffCode'
        : '';
    final emailLine = email != null && email.trim().isNotEmpty
       ?'\n E-mel berdaftar: $email'
        : '';

    final message = '''
 Halo $name! Anda dijemput menyertai pasukan"$biz"di aplikasi Ngam Teams.

 Muat Turun Aplikasi (Android APK):
$apkDownloadUrl
$codeLine$emailLine

Langkah-langkah Mudah:
1. Pasang aplikasi Ngam Teams menggunakan pautan di atas.
2. Log masuk menggunakan e-mel berdaftar anda, ATAU buka menu Profil dan masukkan Kod Staf di atas.
3. Anda akan terus dipautkan ke akaun kedai untuk mula bertugas!
'''.trim();

    Clipboard.setData(ClipboardData(text: message));
    showGlassToast(context, 'Mesej jemputan krew Ngam Teams berjaya disalin!');
  }

  /// Displays the interactive "Ngam Teams Hub" Bottom Sheet with Trio Quick Actions.
  static void showTeamsHubModal(BuildContext context, {String? businessName}) {
    showGlassModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final primaryText = NgamSurfaceTokens.textPrimary(isDark);
        final secondaryText = NgamSurfaceTokens.textSecondary(isDark);
        final mutedText = NgamSurfaceTokens.textMuted(isDark);
        final infoAccent = NgamSurfaceTokens.readableAccent(const Color(0xFF60A5FA), isDark);
        final shareAccent = NgamSurfaceTokens.readableAccent(const Color(0xFF25D366), isDark);

        return Padding(
          padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Handle bar
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 18),
                  decoration: BoxDecoration(
                    color: NgamSurfaceTokens.handleColor(isDark),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),

              // Header
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF6C5CE7), Color(0xFF3B82F6)],
                      ),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const HugeIcon(
                      icon: HugeIcons.strokeRoundedUserGroup,
                      color: Colors.white,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Hab Pasukan & Ngam Teams',
                          style: TextStyle(
                            color: primaryText,
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          businessName != null ? 'Operasi Krew — $businessName' : 'Pusat Akses Aplikasi Krew Lapangan',
                          style: TextStyle(
                            color: secondaryText,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: HugeIcon(icon: HugeIcons.strokeRoundedCancel01, color: secondaryText, size: 20),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),

              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF0C0C0C).withValues(alpha: 0.40)
                      : NgamSurfaceTokens.subCardBg(false),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.20)
                        : NgamSurfaceTokens.border(false),
                  ),
                ),
                child: Row(
                  children: [
                    HugeIcon(
                      icon: HugeIcons.strokeRoundedInformationCircle,
                      color: infoAccent,
                      size: 18,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Aplikasi Ngam Teams dikhaskan untuk krew (kaunter, dapur, servis) bagi tugasan harian, kehadiran & panggil giliran.',
                        style: TextStyle(
                          color: secondaryText,
                          fontSize: 11.5,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 18),
              Text(
                'ngam_teams.quick_actions'.tr(),
                style: TextStyle(
                  color: mutedText,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                ),
              ),
              const SizedBox(height: 10),

              // 3 Quick Action Cards
              _buildHubActionTile(
                isDark: isDark,
                icon: HugeIcons.strokeRoundedSmartPhone01,
                iconColor: const Color(0xFF38BDF8),
                title: 'ngam_teams.open_teams_app'.tr(),
                subtitle: 'Lancar app terus pada peranti ini atau semak APK terkini',
                onTap: () {
                  Navigator.pop(ctx);
                  launchTeamsApp(context);
                },
              ),
              const SizedBox(height: 8),

              _buildHubActionTile(
                isDark: isDark,
                icon: HugeIcons.strokeRoundedUserAdd01,
                iconColor: const Color(0xFFA78BFA),
                title: 'Urus Akaun Staf & QR Kod Jemputan',
                subtitle: 'Daftar staf, pautkan e-mel, atau jana QR imbasan pantas',
                onTap: () {
                  Navigator.pop(ctx);
                  context.push('/staff-management');
                },
              ),
              const SizedBox(height: 8),

              _buildHubActionTile(
                isDark: isDark,
                icon: HugeIcons.strokeRoundedCoins01,
                iconColor: const Color(0xFF34D399),
                title: 'Kiraan Komisen & Payroll Pasukan',
                subtitle: 'Pantau jualan staf, komisen perkhidmatan & bayaran gaji',
                onTap: () {
                  Navigator.pop(ctx);
                  context.push('/payroll');
                },
              ),

              const SizedBox(height: 18),
              Divider(color: NgamSurfaceTokens.divider(isDark), height: 1),
              const SizedBox(height: 14),

              // Bottom secondary buttons
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: shareAccent,
                        side: BorderSide(color: shareAccent.withValues(alpha: 0.5)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      icon: HugeIcon(
                        icon: HugeIcons.strokeRoundedShare01,
                        color: shareAccent,
                        size: 16,
                      ),
                      label: const Text(
                        'Salin Jemputan Krew',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                      onPressed: () {
                        copyStaffInvite(context, businessName: businessName);
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: primaryText,
                        side: BorderSide(color: NgamSurfaceTokens.borderStrong(isDark)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      icon: HugeIcon(
                        icon: HugeIcons.strokeRoundedDownload04,
                        color: primaryText,
                        size: 16,
                      ),
                      label: const Text(
                        'Muat Turun APK',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                      onPressed: () {
                        openDownloadReleases(context);
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  static Widget _buildHubActionTile({
    required bool isDark,
    required dynamic icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    final readableColor = NgamSurfaceTokens.readableAccent(iconColor, isDark);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: isDark
              ? const Color(0xFF0C0C0C).withValues(alpha: 0.40)
              : NgamSurfaceTokens.subCardBg(false),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isDark
                ? Colors.white.withValues(alpha: 0.20)
                : NgamSurfaceTokens.border(false),
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: readableColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: HugeIcon(icon: icon, color: readableColor, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: NgamSurfaceTokens.textPrimary(isDark),
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: NgamSurfaceTokens.textSecondary(isDark),
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
            HugeIcon(
              icon: HugeIcons.strokeRoundedArrowRight01,
              color: NgamSurfaceTokens.textMuted(isDark),
              size: 14,
            ),
          ],
        ),
      ),
    );
  }
}
