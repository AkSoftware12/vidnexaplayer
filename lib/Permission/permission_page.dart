import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lottie/lottie.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../Home/HomeBottomnavigation/home_bottomNavigation.dart';
import '../NotifyListeners/LanguageProvider/language_provider.dart';
import '../NotifyListeners/LanguageProvider/profile_strings.dart';
import 'package:videoplayer/ads/ads_manager.dart';
import 'package:videoplayer/Utils/brand_backdrop.dart';

class PermissionPage extends StatefulWidget {
  const PermissionPage({super.key});

  @override
  State<PermissionPage> createState() => _PermissionPageState();
}

class _PermissionPageState extends State<PermissionPage> with TickerProviderStateMixin {
  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;
  late Animation<Offset> _slideAnimation;

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      duration: const Duration(milliseconds: 1000),
      vsync: this,
    );
    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeInOut),
    );
    _slideAnimation = Tween<Offset>(begin: const Offset(0, 0.3), end: Offset.zero).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeOutBack),
    );
    _animationController.forward();
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }
  bool _requesting = false;

  /// Permissions this app genuinely needs, chosen per Android version.
  ///
  /// Deliberately excludes `Permission.camera` (a video player has no camera
  /// feature) and `Permission.manageExternalStorage` (All-Files Access needs a
  /// Play Console declaration and is not required to read media).
  Future<List<Permission>> _requiredPermissions() async {
    if (!Platform.isAndroid) {
      return [Permission.photos, Permission.videos, Permission.notification];
    }

    final info = await DeviceInfoPlugin().androidInfo;
    final sdk = info.version.sdkInt;

    if (sdk >= 33) {
      // Android 13+: granular media permissions.
      return [
        Permission.videos,
        Permission.audio,
        Permission.photos,
        Permission.notification,
      ];
    }

    // Android 12 and below: the single legacy storage permission.
    return [Permission.storage, Permission.notification];
  }

  Future<void> requestPermissions() async {
    if (_requesting) return;
    setState(() => _requesting = true);

    try {
      final permissions = await _requiredPermissions();
      final Map<Permission, PermissionStatus> statuses =
          await permissions.request();

      // `statuses[p]` can legitimately be absent on some platforms — the old
      // code used `statuses[p]!` and crashed there.
      final denied = permissions
          .where((p) => !(statuses[p]?.isGranted ?? false))
          // A missing notification permission should not block the app.
          .where((p) => p != Permission.notification)
          .toList();

      final permanentlyDenied = denied
          .any((p) => statuses[p]?.isPermanentlyDenied ?? false);

      if (!mounted) return;

      if (denied.isEmpty) {
        // ✅ Everything granted — this is the success path. The old code did
        // nothing here, so users who granted permissions were stuck on this
        // screen forever while users who denied them got sent to the home page.
        await _continueToApp();
        return;
      }

      if (permanentlyDenied) {
        await _showOpenSettingsDialog();
        return;
      }

      if (!mounted) return;
      final lang = context.read<LocaleProvider>().locale.languageCode;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ProfileStrings.t(lang, 'perm_media_access_snackbar'),
          ),
        ),
      );
    } catch (e) {
      debugPrint('Permission request failed: $e');
    } finally {
      if (mounted) setState(() => _requesting = false);
    }
  }

  /// Marks onboarding complete and replaces this route with the home screen.
  Future<void> _continueToApp() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // Historical key name; means "onboarding finished".
      await prefs.setBool('isLoggedIn', true);
    } catch (_) {
      // Non-fatal — worst case onboarding shows once more.
    }

    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => const HomeBottomNavigation(bottomIndex: 0),
        settings: const RouteSettings(name: 'HomeScreen'),

      ),
    );
  }

  /// Actually opens app settings — the old `openAppSettingsDialog()` just
  /// navigated to the home screen despite its name.
  Future<void> _showOpenSettingsDialog() async {
    final lang = context.read<LocaleProvider>().locale.languageCode;
    final open = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(ProfileStrings.t(lang, 'perm_permission_needed_title')),
        content: Text(
          ProfileStrings.t(lang, 'perm_permission_needed_body'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(ProfileStrings.t(lang, 'perm_not_now')),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(ProfileStrings.t(lang, 'perm_open_settings')),
          ),
        ],
      ),
    );

    if (open == true) {
      AdsManager.skipNextAppOpen();
      await openAppSettings();
    }
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String key) => ProfileStrings.t(lang, key);

    // Light status-bar icons: the default dark ones vanish on this background.
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: BrandBackdrop.background,
        // Native ad pinned to the bottom, as on onboarding. The buttons above
        // end with a clear 24dp gap before it, and the fixed height stops
        // them shifting while the ad loads. Nothing reserved for a premium
        // user.
        bottomNavigationBar: Ads.config.adsAllowed
            ? const SafeArea(
                top: false,
                child: SizedBox(
                  height: 120 + 8,
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: HybridAdSlot(
                      templateType: TemplateType.small,
                      sequence: [AdKind.native],
                      padding: EdgeInsets.symmetric(vertical: 4),
                    ),
                  ),
                ),
              )
            : null,
        body: Stack(
          children: [
            const Positioned.fill(child: BrandBackdrop()),
            SafeArea(
              bottom: false,
              child: FadeTransition(
                opacity: _fadeAnimation,
                child: SlideTransition(
                  position: _slideAnimation,
                  child: Column(
                    children: [
                      Expanded(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                          child: Column(
                            children: [
                              _hero(),
                              const SizedBox(height: 8),
                              Text(
                                t('perm_grant_permissions_title'),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontFamily: 'Poppins',
                                  fontSize: 24,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                t('perm_grant_permissions_sub'),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontFamily: 'Poppins',
                                  fontSize: 13.5,
                                  height: 1.45,
                                  color: Colors.white.withValues(alpha: 0.65),
                                ),
                              ),
                              const SizedBox(height: 22),
                              _buildFeatureCard(
                                iconPath: 'assets/video_camera.png',
                                title: t('perm_all_video_formats_title'),
                                subtitle: t('perm_all_video_formats_sub'),
                              ),
                              const SizedBox(height: 10),
                              _buildFeatureCard(
                                iconPath: 'assets/music_img.png',
                                title: t('perm_music_photos_title'),
                                subtitle: t('perm_music_photos_sub'),
                              ),
                            ],
                          ),
                        ),
                      ),

                      // Continue and Skip, pinned above the ad.
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            BrandButton(
                              label: t('perm_grant_all_button'),
                              icon: Icons.shield_rounded,
                              busy: _requesting,
                              onTap: requestPermissions,
                            ),
                            const SizedBox(height: 6),
                            // Also marks onboarding as done — the old version
                            // skipped straight to home without setting the
                            // flag, so onboarding reappeared on every launch.
                            TextButton(
                              onPressed: _continueToApp,
                              style: TextButton.styleFrom(
                                foregroundColor:
                                    Colors.white.withValues(alpha: 0.7),
                              ),
                              child: Text(
                                t('perm_skip_for_now'),
                                style: const TextStyle(
                                  fontFamily: 'Poppins',
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The lock animation on a soft purple glow.
  Widget _hero() {
    return SizedBox(
      height: 220,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: 210,
            height: 210,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  BrandBackdrop.purple.withValues(alpha: 0.45),
                  BrandBackdrop.purple.withValues(alpha: 0),
                ],
              ),
            ),
          ),
          Container(
            width: 150,
            height: 150,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: 0.05),
              border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
            ),
          ),
          SizedBox(
            height: 130,
            child: Lottie.asset('assets/permisssion.json'),
          ),
        ],
      ),
    );
  }

  Widget _buildFeatureCard({
    required String iconPath,
    required String title,
    required String subtitle,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              gradient: BrandBackdrop.tile,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Image.asset(iconPath, color: Colors.white),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontFamily: 'Poppins',
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontFamily: 'Poppins',
                    fontSize: 12,
                    color: Colors.white.withValues(alpha: 0.6),
                  ),
                ),
              ],
            ),
          ),
          Icon(
            Icons.check_circle_rounded,
            size: 20,
            color: const Color(0xFF4ADE80).withValues(alpha: 0.85),
          ),
        ],
      ),
    );
  }
}
