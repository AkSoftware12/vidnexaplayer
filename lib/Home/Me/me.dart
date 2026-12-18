import 'package:android_intent_plus/android_intent.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:image_picker/image_picker.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:videoplayer/features/gallery/presentation/pages/gallery_home_page.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'dart:io';

import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter/foundation.dart' show kDebugMode;
import '../../Billing/billing_service.dart';
import '../../Billing/paywall_screen.dart';
import '../../DarkMode/dark_mode.dart';
import '../../Utils/app_palette.dart';
import 'package:videoplayer/ads/ads_manager.dart';
import '../../DeviceSpace/device_space.dart';
import '../../LockScreen/LockScreen/lock_screen.dart';
import '../../NotifyListeners/AppBar/app_bar_color.dart';
import '../../NotifyListeners/LanguageProvider/language_picker_sheet.dart';
import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../WhatsNew/whats_new.dart';
import '../../NotifyListeners/LanguageProvider/profile_strings.dart';
import '../../NotifyListeners/UserData/user_data.dart';
import '../../StatusSaverScreen/whatsapp_download.dart';
import '../../NotifyListeners/LanguageProvider/equalizer_strings.dart';
import '../../features/equalizer/audio_effects_service.dart';
import '../../features/equalizer/domain/eq_models.dart';
import '../../features/equalizer/presentation/equalizer_sheet.dart';
import '../HomeBottomnavigation/home_bottomNavigation.dart';
import '../../Notification/new_media_digest.dart';
import '../../Notification/push_preference.dart';
import '../../NotifyListeners/LanguageProvider/app_language.dart';
import '../../DarkMode/accent_preset.dart';
import '../../NotifyListeners/LanguageProvider/home_strings.dart';
import '../../NotifyListeners/LanguageProvider/feature_strings.dart';
import '../../features/air_gesture/air_gesture_service.dart';
import '../../features/air_gesture/air_gesture_ui.dart';
import '../../features/audio_lang/audio_language.dart';
import '../../features/audio_lang/audio_language_sheet.dart';
import '../../features/recap/recap_strings.dart';
import '../../features/recap/recap_widgets.dart';
import '../../features/kids/kids_setup_page.dart';
import '../../features/kids/kids_strings.dart';
import '../../features/themes/themes_rows.dart';

// ─────────────────────────────────────────────────────────────────────────────
//  THEME  (Light / White)
// ─────────────────────────────────────────────────────────────────────────────
/// This screen's palette.
///
/// Was a block of `static const` colours, which is why the profile stayed
/// bright white after the app was switched to dark. The surface and text
/// entries now delegate to [AppPalette] so they follow the theme; the brand
/// colours below stay fixed, because a brand colour that changes with the
/// theme is no longer a brand colour.
class _T {
  // backgrounds — theme-aware
  static Color get white    => AppPalette.card;
  static Color get surface  => AppPalette.surface;

  // brand — deliberately constant in both themes
  static const Color accent    = Color(0xFFE8382C);

  // text — theme-aware
  static Color get textH => AppPalette.textH;
  static Color get textB => AppPalette.textB;
  static Color get textS => AppPalette.textS;

  // border — theme-aware
  static Color get border  => AppPalette.border;
  static Color get borderM =>
      AppPalette.isDark ? Colors.white24 : const Color(0xFFD1D5DB);

  // shadows
  static List<BoxShadow> get accentShadow => [
    BoxShadow(color: accent.withValues(alpha:0.25), blurRadius: 14, offset: const Offset(0, 4)),
  ];

  // gradients
  static LinearGradient get redGrad => const LinearGradient(
    colors: [Color(0xFFE8382C), Color(0xFFFF5722)],
    begin: Alignment.topLeft, end: Alignment.bottomRight,
  );

  // text styles
  static TextStyle orbitron({double size = 13, FontWeight w = FontWeight.w600, Color? color, double spacing = 0}) =>
      TextStyle(fontFamily: 'Outfit', fontSize: size.sp, fontWeight: w, color: color ?? textH, letterSpacing: spacing);

  static TextStyle outfit({double size = 13, FontWeight w = FontWeight.w500, Color? color}) =>
      TextStyle(fontFamily: 'Outfit', fontSize: size.sp, fontWeight: w, color: color ?? textB);
}

// ─────────────────────────────────────────────────────────────────────────────
//  MAIN PAGE
// ─────────────────────────────────────────────────────────────────────────────
class UserProfilePage extends StatefulWidget {
  const UserProfilePage({super.key});
  @override
  State<UserProfilePage> createState() => _UserProfilePageState();
}

class _UserProfilePageState extends State<UserProfilePage> with TickerProviderStateMixin {


  final TextEditingController _nameController = TextEditingController();
  File? _pickedImage;

  // Was a hardcoded 'v2.4.1' that never matched the actual installed build
  // (pubspec.yaml's real version). Filled in from the platform at runtime,
  // same as the app-update-check version display in HomeBottomnavigation.
  String _appVersion = '';

  late AnimationController _fadeCtrl, _slideCtrl;
  late Animation<double>   _fadeAnim;
  late Animation<Offset>   _slideAnim;

  @override
  void initState() {
    super.initState();

    // ✅ FIX 1: Animation duration increased for smooth feel
    _fadeCtrl  = AnimationController(vsync: this, duration: const Duration(milliseconds: 300));
    _slideCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 300));
    _fadeAnim  = CurvedAnimation(parent: _fadeCtrl,  curve: Curves.easeOut);
    _slideAnim = Tween<Offset>(begin: const Offset(0, 0.06), end: Offset.zero)
        .animate(CurvedAnimation(parent: _slideCtrl, curve: Curves.easeOut));

    // ✅ FIX 2: Animations start IMMEDIATELY — screen shows on click
    _fadeCtrl.forward();
    _slideCtrl.forward();

    // ✅ FIX 3: AppBar color loaded once here, NOT in build()
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        Provider.of<AppBarColorProvider>(context, listen: false).loadColor();
      }
    });

    _loadAppVersion();
  }

  Future<void> _loadAppVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      setState(() => _appVersion = info.version);
    } catch (e) {
      debugPrint('PackageInfo failed: $e');
    }
  }

  @override
  void dispose() {
    _fadeCtrl.dispose();
    _slideCtrl.dispose();
    _nameController.dispose();
    super.dispose();
  }

  /// True while the system picker is open. A second tap (the avatar and the
  /// Camera/Gallery chips all call [_pickImage]) used to start another
  /// request, which the plugin rejects with `already_active` — an uncaught
  /// PlatformException that Crashlytics logged as fatal.
  bool _picking = false;

  Future<void> _pickImage(StateSetter local, {ImageSource src = ImageSource.gallery}) async {
    if (_picking) return;
    _picking = true;
    final File saved;
    try {
      AdsManager.skipNextAppOpen();
      final f = await ImagePicker().pickImage(source: src);
      if (f == null) return;
      final dir  = await getApplicationDocumentsDirectory();
      final dest = File('${dir.path}/profile_${DateTime.now().millisecondsSinceEpoch}.png');
      saved = await File(f.path).copy(dest.path);
    } on PlatformException catch (e) {
      // already_active, camera_access_denied, photo_access_denied, … — the
      // user just stays on the sheet with the old picture.
      debugPrint('Profile image pick failed: ${e.code} ${e.message}');
      return;
    } on FileSystemException catch (e) {
      debugPrint('Profile image copy failed: $e');
      return;
    } finally {
      _picking = false;
    }
    // The Edit Profile sheet may have been dismissed while the picker/file
    // copy was still pending — `local` (its StatefulBuilder's StateSetter)
    // throws if called after the sheet's element is already gone.
    try {
      local(() => _pickedImage = saved);
    } catch (_) {}
    if (mounted) setState(() {});
  }

  // ── EDIT PROFILE SHEET ────────────────────────────────────────────────────
  void _openEditSheet(BuildContext ctx, UserModel user) {
    // `user.name` is non-nullable, so `?? ''` was dead.
    _nameController.text = user.name;
    final lang = context.read<LocaleProvider>().locale.languageCode;
    String t(String key) => ProfileStrings.t(lang, key);
    showModalBottomSheet(
      context: ctx,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => StatefulBuilder(
        builder: (sCtx, local) => Container(
          decoration: BoxDecoration(
            color: _T.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
          ),
          padding: EdgeInsets.only(bottom: MediaQuery.of(sCtx).viewInsets.bottom + 24),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Handle
                Container(
                  margin: const EdgeInsets.only(top: 12, bottom: 20),
                  width: 40, height: 4,
                  decoration: BoxDecoration(color: _T.borderM, borderRadius: BorderRadius.circular(2)),
                ),
                // Header
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(t('profile_edit_title'), style: _T.orbitron(size: 17, w: FontWeight.w700, spacing: 0.5)),
                      GestureDetector(
                        onTap: () => Navigator.pop(sCtx),
                        child: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: _T.surface, shape: BoxShape.circle,
                            border: Border.all(color: _T.border),
                          ),
                          child: Icon(Icons.close, color: _T.textS, size: 18),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                // Avatar
                Stack(
                  alignment: Alignment.bottomRight,
                  children: [
                    Container(
                      width: 100.sp, height: 100.sp,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        boxShadow: _T.accentShadow,
                        border: Border.all(color: _T.accent, width: 3),
                      ),
                      child: ClipOval(
                        child: _pickedImage != null
                            ? Image.file(_pickedImage!, fit: BoxFit.cover)
                            : user.imagePath != null
                            ? Image.file(File(user.imagePath!), fit: BoxFit.cover)
                            : Container(
                          color: _T.surface,
                          child: Icon(Icons.person, size: 46.sp, color: _T.textS),
                        ),
                      ),
                    ),
                    GestureDetector(
                      onTap: () => _pickImage(local),
                      child: Container(
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          gradient: _T.redGrad, shape: BoxShape.circle,
                          boxShadow: _T.accentShadow,
                        ),
                        child: const Icon(Icons.camera_alt, color: Colors.white, size: 15),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _Chip(icon: Icons.camera_alt_outlined,    label: t('profile_camera'),  onTap: () => _pickImage(local, src: ImageSource.camera)),
                    const SizedBox(width: 12),
                    _Chip(icon: Icons.photo_library_outlined, label: t('profile_gallery'), onTap: () => _pickImage(local, src: ImageSource.gallery)),
                  ],
                ),
                const SizedBox(height: 24),
                Divider(color: _T.border, height: 1),
                const SizedBox(height: 16),
                // Name field
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: TextField(
                    controller: _nameController,
                    style: _T.outfit(size: 15, color: _T.textH),
                    cursorColor: _T.accent,
                    decoration: InputDecoration(
                      labelText: t('profile_display_name'),
                      labelStyle: _T.outfit(size: 12, color: _T.textS),
                      prefixIcon: Icon(Icons.person_outline, color: _T.textS),
                      suffixIcon: _nameController.text.isNotEmpty
                          ? GestureDetector(
                          onTap: () { _nameController.clear(); local(() {}); },
                          child: Icon(Icons.clear, color: _T.textS, size: 18))
                          : null,
                      filled: true, fillColor: _T.surface,
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: _T.border),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: _T.accent, width: 2),
                      ),
                    ),
                    onChanged: (_) => local(() {}),
                  ),
                ),
                const SizedBox(height: 20),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: GestureDetector(
                    onTap: () {
                      user.updateUser(
                        _nameController.text.trim().isEmpty ? user.name : _nameController.text.trim(),
                        _pickedImage?.path ?? user.imagePath,
                      );
                      Navigator.pop(sCtx);
                      setState(() {});
                    },
                    child: Container(
                      width: double.infinity, height: 52,
                      decoration: BoxDecoration(
                        gradient: _T.redGrad,
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: _T.accentShadow,
                      ),
                      alignment: Alignment.center,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.check_circle_outline, color: Colors.white, size: 20),
                          const SizedBox(width: 10),
                          Text(t('profile_save_changes'), style: _T.outfit(size: 14, w: FontWeight.w700, color: Colors.white)),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ── BUILD ────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    AppPalette.sync(context);
    final theme = Provider.of<ThemeProvider>(context);
    final user  = Provider.of<UserModel>(context);
    final lang = context.watch<LocaleProvider>().locale.languageCode;

    // ✅ FIX 8: Removed addPostFrameCallback from build() — moved to initState()

    final accent = theme.accentColor;
    final premium = context.watch<BillingService>().isPremium;
    String t(String key) => ProfileStrings.t(lang, key);

    return Scaffold(
      backgroundColor: AppPalette.surface,
      body: FadeTransition(
        opacity: _fadeAnim,
        child: SlideTransition(
          position: _slideAnim,
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              _ProfileHeader(
                user: user,
                pickedImage: _pickedImage,
                headerColor: theme.accent.seed,
                accent: accent,
                onEdit: () => _openEditSheet(context, user),
              ),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 14.sp),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(height: 14.sp),
                    const _QuickTiles(),

                    _SectionTitle(t('profile_top_features')),
                    const _TopFeatures(),

                    // Its own card between two sections, away from the tap
                    // targets above and below; gone entirely for premium.
                    if (!premium) ...[
                      SizedBox(height: 16.sp),
                      const HybridAdSlot(templateType: TemplateType.small, padding: EdgeInsets.zero),
                    ],

                    SizedBox(height: 18.sp),
                    _PremiumCard(premium: premium),

                    _SectionTitle(t('profile_look_feel')),
                    _LookAndFeel(accent: accent),

                    _SectionTitle(t('profile_playback_alerts')),
                    _PlaybackAlerts(accent: accent),

                    SizedBox(height: 18.sp),
                    _RateCard(accent: accent),

                    // A second slot near the end, on its own between the
                    // rating card and the help grid with clear space on both
                    // sides, so neither the stars nor the help tiles sit
                    // against it. Gone for premium.
                    if (!premium) ...[
                      SizedBox(height: 20.sp),
                      const HybridAdSlot(templateType: TemplateType.small, padding: EdgeInsets.zero),
                      SizedBox(height: 4.sp),
                    ],

                    _SectionTitle(t('profile_help_more')),
                    const _HelpGrid(),

                    SizedBox(height: 18.sp),
                    _Footer(version: _appVersion, accent: accent),
                    SizedBox(height: 90.sp),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  HEADER — coloured band, title + share/bell, and the profile card
// ─────────────────────────────────────────────────────────────────────────────
class _ProfileHeader extends StatelessWidget {
  final UserModel user;
  final File? pickedImage;
  final Color headerColor;
  final Color accent;
  final VoidCallback onEdit;
  const _ProfileHeader({
    required this.user,
    required this.pickedImage,
    required this.headerColor,
    required this.accent,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    final premium = context.watch<BillingService>().isPremium;
    String t(String key) => ProfileStrings.t(lang, key);
    final top = MediaQuery.paddingOf(context).top;
    // "No Name" is UserModel's placeholder for someone who never set one —
    // greet them instead of showing it, or an "N" for an avatar.
    final raw = user.name.trim();
    final name = raw == 'No Name' ? '' : raw;

    // No band or title row: the home shell's own bar is already above this
    // page (with the bell), so the card starts the page directly.
    return Padding(
          padding: EdgeInsets.fromLTRB(16.sp, top + 6.sp, 16.sp, 0),
          child: Column(
            children: [
              // Card with the avatar sitting half over its top edge.
              Stack(
                alignment: Alignment.topCenter,
                clipBehavior: Clip.none,
                children: [
                  Container(
                    margin: EdgeInsets.only(top: 44.sp),
                    padding: EdgeInsets.fromLTRB(16.sp, 52.sp, 16.sp, 18.sp),
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: AppPalette.card,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: _profileBlue, width: 1.6),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: AppPalette.isDark ? 0.3 : 0.07),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        Text(
                          name.isEmpty ? t('profile_hi_there') : name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Poppins',
                            fontSize: 19.sp,
                            fontWeight: FontWeight.w700,
                            color: AppPalette.textH,
                          ),
                        ),
                        // Only for someone who actually paid — a free user
                        // labelled "premium" above an Upgrade card would be
                        // told they own what they are being sold.
                        if (premium) ...[
                          SizedBox(height: 6.sp),
                          Container(
                            padding: EdgeInsets.symmetric(horizontal: 10.sp, vertical: 4.sp),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEF3C7),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.workspace_premium_rounded,
                                    size: 13.sp, color: const Color(0xFFB45309)),
                                SizedBox(width: 4.sp),
                                Text(
                                  t('profile_premium_member'),
                                  style: TextStyle(
                                    fontFamily: 'Poppins',
                                    fontSize: 10.sp,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.4,
                                    color: const Color(0xFFB45309),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        SizedBox(height: 12.sp),
                        OutlinedButton(
                          onPressed: onEdit,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: accent,
                            side: BorderSide(color: accent, width: 1.4),
                            shape: const StadiumBorder(),
                            padding: EdgeInsets.symmetric(horizontal: 22.sp, vertical: 8.sp),
                          ),
                          child: Text(
                            t('profile_edit_profile'),
                            style: TextStyle(
                              fontFamily: 'Poppins',
                              fontSize: 13.sp,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  GestureDetector(
                    onTap: onEdit,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        // Blue ring, a thin gap of card colour, then the picture.
                        Container(
                          width: 92.sp,
                          height: 92.sp,
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: AppPalette.card,
                            border: Border.all(color: _profileBlue, width: 3),
                          ),
                          child: ClipOval(
                            child: ColoredBox(color: headerColor, child: _avatar(name)),
                          ),
                        ),
                        Positioned(
                          right: 2,
                          bottom: 2,
                          child: Container(
                            width: 24.sp,
                            height: 24.sp,
                            decoration: BoxDecoration(
                              color: const Color(0xFFF97316),
                              shape: BoxShape.circle,
                              border: Border.all(color: AppPalette.card, width: 2),
                            ),
                            child: Icon(Icons.camera_alt_rounded, size: 12.sp, color: Colors.white),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
    );
  }

  /// The chosen picture, else the name's first letter on the accent.
  Widget _avatar(String name) {
    final file = pickedImage ?? (user.imagePath != null ? File(user.imagePath!) : null);
    if (file != null) {
      return Image.file(file, fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => _initial(name));
    }
    return _initial(name);
  }

  Widget _initial(String name) => Center(
        child: name.isEmpty
            ? Icon(Icons.person_rounded, size: 40.sp, color: Colors.white)
            : Text(
                name.characters.first.toUpperCase(),
                style: TextStyle(
                  fontFamily: 'Poppins',
                  fontSize: 34.sp,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
      );
}

/// The outline around the profile card and the avatar.
const _profileBlue = Color(0xFF93C5FD);

void _shareApp() {
  AdsManager.skipNextAppOpen();
  SharePlus.instance.share(
    ShareParams(
      text: 'Check out Vidnexa Video Player: https://play.google.com/store/apps/details?id=com.vidnexa.videoplayer',
      subject: 'Download Vidnexa',
    ),
  );
}

Future<void> _openUrl(String url) async {
  final uri = Uri.parse(url);
  if (await canLaunchUrl(uri)) {
    AdsManager.skipNextAppOpen();
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}

const _privacyUrl = 'https://vidnexaplayer.com/privacy-policy.html';
const _termsUrl = 'https://vidnexaplayer.com/terms-of-use.html';

// ─────────────────────────────────────────────────────────────────────────────
//  SHARED PIECES
// ─────────────────────────────────────────────────────────────────────────────
class _SectionTitle extends StatelessWidget {
  final String text;
  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(2.sp, 20.sp, 0, 10.sp),
        child: Text(
          text,
          style: TextStyle(
            fontFamily: 'Poppins',
            fontSize: 15.sp,
            fontWeight: FontWeight.w700,
            color: AppPalette.textH,
          ),
        ),
      );
}

BoxDecoration _cardBox({double radius = 20}) => BoxDecoration(
      color: AppPalette.card,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: AppPalette.border),
    );

/// Switches the bottom bar to [tab] — Files, Gallery and Music are tabs of
/// their own, so pushing them would stack a second copy over the bar. Pushes
/// [route] only when this page is not inside the bar.
void _toTabOr(BuildContext context, int tab, Route<void> Function() route) {
  if (HomeBottomNavigation.goToTab(context, tab)) return;
  Navigator.push(context, route());
}

// ─────────────────────────────────────────────────────────────────────────────
//  QUICK TILES — Files, Gallery, Music, Vault
// ─────────────────────────────────────────────────────────────────────────────
class _QuickTiles extends StatelessWidget {
  const _QuickTiles();

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String key) => ProfileStrings.t(lang, key);

    Widget tile({
      required IconData icon,
      required List<Color> colors,
      required String label,
      required VoidCallback onTap,
    }) =>
        Expanded(
          child: Material(
            color: AppPalette.card,
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: onTap,
              child: Ink(
                decoration: _cardBox(radius: 18),
                padding: EdgeInsets.symmetric(vertical: 12.sp),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Center(
                      child: Column(
                        children: [
                          Container(
                            width: 42.sp,
                            height: 42.sp,
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: colors,
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                              borderRadius: BorderRadius.circular(13),
                            ),
                            child: Icon(icon, color: Colors.white, size: 21.sp),
                          ),
                          SizedBox(height: 7.sp),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                label,
                                maxLines: 1,
                                style: TextStyle(
                                  fontFamily: 'Poppins',
                                  fontSize: 11.5.sp,
                                  fontWeight: FontWeight.w600,
                                  color: AppPalette.textH,
                                ),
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
        );

    return Row(
      children: [
        tile(
          icon: Icons.folder_rounded,
          colors: const [Color(0xFF2563EB), Color(0xFF60A5FA)],
          label: t('profile_files'),
          onTap: () => _toTabOr(context, HomeBottomNavigation.filesTab,
              () => MaterialPageRoute(builder: (_) => const DeviceSpaceScreen(), settings: const RouteSettings(name: 'DeviceSpaceScreen'))),
        ),
        SizedBox(width: 10.sp),
        tile(
          icon: Icons.photo_rounded,
          colors: const [Color(0xFFDC2626), Color(0xFFF87171)],
          label: t('profile_gallery'),
          onTap: () => _toTabOr(context, HomeBottomNavigation.galleryTab,
              () => MaterialPageRoute(builder: (_) => const GalleryHomePage(), settings: const RouteSettings(name: 'GalleryHomeScreen'))),
        ),
        SizedBox(width: 10.sp),
        tile(
          icon: Icons.music_note_rounded,
          colors: const [Color(0xFF7C3AED), Color(0xFFA78BFA)],
          label: t('profile_music'),
          onTap: () => _toTabOr(context, HomeBottomNavigation.musicTab,
              () => MaterialPageRoute(builder: (_) => const HomeBottomNavigation(bottomIndex: HomeBottomNavigation.musicTab), settings: const RouteSettings(name: 'OfflineMusicScreen'))),
        ),
        SizedBox(width: 10.sp),
        tile(
          icon: Icons.lock_rounded,
          colors: const [Color(0xFF059669), Color(0xFF34D399)],
          label: t('profile_vault'),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const VaultScreen(), settings: const RouteSettings(name: 'VaultScreen'))),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  TOP FEATURES — Stream, Status Saver, Screen Cast
// ─────────────────────────────────────────────────────────────────────────────
class _TopFeatures extends StatelessWidget {
  const _TopFeatures();

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String key) => ProfileStrings.t(lang, key);

    Widget card({
      required IconData icon,
      required Color color,
      required String title,
      required String sub,
      required VoidCallback onTap,
    }) {
      final bg = color.withValues(alpha: AppPalette.isDark ? 0.18 : 0.09);
      return Expanded(
        child: Material(
          color: bg,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.all(11.sp),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 34.sp,
                        height: 34.sp,
                        decoration: BoxDecoration(
                          color: AppPalette.card,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(icon, color: color, size: 18.sp),
                      ),
                      const Spacer(),
                    ],
                  ),
                  SizedBox(height: 14.sp),
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Poppins',
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w700,
                      color: AppPalette.isDark ? Color.lerp(color, Colors.white, 0.4) : color,
                    ),
                  ),
                  Text(
                    sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontFamily: 'Poppins', fontSize: 10.5.sp, color: AppPalette.textS),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        card(
          icon: Icons.download_rounded,
          color: const Color(0xFF16A34A),
          title: t('profile_status_saver_title'),
          sub: t('profile_status_card_sub'),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const StatusSaverHomePage(), settings: const RouteSettings(name: 'StatusSaverScreen'))),
        ),
        // Android only: it opens the system's own cast picker.
        if (Platform.isAndroid) ...[
          SizedBox(width: 10.sp),
          card(
            icon: Icons.connected_tv_rounded,
            color: const Color(0xFF7C3AED),
            title: t('profile_screen_cast_title'),
            sub: t('profile_cast_card_sub'),
            onTap: () => openCastSettings(context, lang),
          ),
        ],
      ],
    );
  }
}

/// Opens Android's own Cast picker, which mirrors the whole screen.
///
/// Deliberately the system picker rather than an in-app Chromecast session:
/// mirroring covers every screen this app has — the player, the gallery, the
/// online tab — where a cast SDK would only ever carry the video player, and
/// would need a receiver app and native config to do that much.
///
/// `CAST_SETTINGS` is not present on every OEM build, so a failure falls back
/// to the general Settings screen, and a failure of *that* says so plainly
/// instead of leaving the tap looking broken.
Future<void> openCastSettings(BuildContext context, String lang) async {
  final messenger = ScaffoldMessenger.of(context);

  for (final action in const [
    'android.settings.CAST_SETTINGS',
    'android.settings.SETTINGS',
  ]) {
    try {
      await AndroidIntent(action: action).launch();
      return;
    } catch (e) {
      debugPrint('Cast intent $action failed: $e');
    }
  }

  messenger.showSnackBar(
    SnackBar(
      duration: const Duration(seconds: 3),
      content: Text(ProfileStrings.t(lang, 'profile_screen_cast_failed')),
    ),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
//  LOOK & FEEL — theme, accent colour, text size
// ─────────────────────────────────────────────────────────────────────────────
class _LookAndFeel extends StatelessWidget {
  final Color accent;
  const _LookAndFeel({required this.accent});

  static const _sizeKeys = [
    'profile_text_size_small',
    'profile_text_size_default',
    'profile_text_size_large',
    'profile_text_size_larger',
  ];

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String key) => ProfileStrings.t(lang, key);
    final scaleIndex = ThemeProvider.textScales.indexOf(theme.textScale).clamp(0, 3);
    final own = theme.usesThemeColours;

    return Container(
      decoration: _cardBox(),
      padding: EdgeInsets.all(14.sp),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              for (final (mode, key) in const [
                (ThemeMode.light, 'profile_theme_light'),
                (ThemeMode.dark, 'profile_theme_dark'),
                (ThemeMode.system, 'profile_theme_system'),
              ]) ...[
                if (mode != ThemeMode.light) SizedBox(width: 10.sp),
                Expanded(
                  child: _ThemeOption(
                    mode: mode,
                    label: t(key),
                    selected: theme.chosenMode == mode,
                    accent: accent,
                    onTap: () => context.read<ThemeProvider>().setMode(mode),
                  ),
                ),
              ],
            ],
          ),
          SizedBox(height: 18.sp),
          _rowLabel(t('profile_accent_colour'),
              trailing: own ? null : theme.accent.label),
          SizedBox(height: 10.sp),
          // A new theme has its own accent: dots dimmed, a tap goes back to
          // classic light/dark with that accent.
          Opacity(
            opacity: own ? 0.4 : 1,
            child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final preset in AccentPreset.values)
                GestureDetector(
                  onTap: () => context.read<ThemeProvider>().setAccent(preset),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: 52.sp,
                    height: 52.sp,
                    padding: EdgeInsets.all(!own && preset == theme.accent ? 3.sp : 0),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: !own && preset == theme.accent ? preset.seed : Colors.transparent,
                        width: 2,
                      ),
                    ),
                    child: Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          colors: [preset.seed, Color.lerp(preset.seed, Colors.white, 0.25)!],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                      ),
                      child: !own && preset == theme.accent
                          ? Icon(Icons.check_rounded, color: Colors.white, size: 22.sp)
                          : null,
                    ),
                  ),
                ),
            ],
          ),
          ),
          if (own) ...[
            SizedBox(height: 6.sp),
            Text(
              ownColourNote(lang),
              style: TextStyle(fontFamily: 'Poppins', fontSize: 11.5.sp, color: AppPalette.textS),
            ),
          ],
          SizedBox(height: 18.sp),
          Row(
            children: [
              Text(
                t('profile_text_size_title'),
                style: TextStyle(
                  fontFamily: 'Poppins',
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w600,
                  color: AppPalette.textH,
                ),
              ),
              const Spacer(),
              Text(
                t(_sizeKeys[scaleIndex]),
                style: TextStyle(fontFamily: 'Poppins', fontSize: 12.sp, color: AppPalette.textS),
              ),
            ],
          ),
          SizedBox(height: 8.sp),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 12.sp),
            decoration: BoxDecoration(
              color: AppPalette.surface,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Text('A',
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(fontFamily: 'Poppins', fontSize: 12, fontWeight: FontWeight.w600, color: AppPalette.textB)),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 5,
                      activeTrackColor: accent,
                      inactiveTrackColor: accent.withValues(alpha: 0.18),
                      thumbColor: accent,
                      overlayColor: accent.withValues(alpha: 0.12),
                      tickMarkShape: SliderTickMarkShape.noTickMark,
                    ),
                    child: Slider(
                      value: scaleIndex.toDouble(),
                      min: 0,
                      max: (ThemeProvider.textScales.length - 1).toDouble(),
                      divisions: ThemeProvider.textScales.length - 1,
                      onChanged: (v) {
                        WhatsNew.instance.markSeen(NewFeature.textSize);
                        context.read<ThemeProvider>().setTextScale(ThemeProvider.textScales[v.round()]);
                      },
                    ),
                  ),
                ),
                Text('A',
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(fontFamily: 'Poppins', fontSize: 20, fontWeight: FontWeight.w700, color: AppPalette.textH)),
              ],
            ),
          ),
          // Themes: the one new line under Text size.
          SizedBox(height: 12.sp),
          const ThemesLookRow(),
        ],
      ),
    );
  }

  Widget _rowLabel(String text, {String? trailing}) => Row(
        children: [
          Text(
            text,
            style: TextStyle(
              fontFamily: 'Poppins',
              fontSize: 13.sp,
              fontWeight: FontWeight.w600,
              color: AppPalette.textH,
            ),
          ),
          const Spacer(),
          if (trailing != null)
            Text(trailing, style: TextStyle(fontFamily: 'Poppins', fontSize: 12.sp, color: AppPalette.textS)),
        ],
      );
}

/// One of Light / Dark / System, drawn as a tiny screen in that look.
class _ThemeOption extends StatelessWidget {
  final ThemeMode mode;
  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;
  const _ThemeOption({
    required this.mode,
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: EdgeInsets.all(6.sp),
        decoration: BoxDecoration(
          color: selected ? accent.withValues(alpha: 0.08) : AppPalette.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: selected ? accent : AppPalette.border, width: selected ? 2 : 1),
        ),
        child: Column(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                height: 54.sp,
                child: switch (mode) {
                  ThemeMode.light => _mock(light: true),
                  ThemeMode.dark => _mock(light: false),
                  ThemeMode.system => Row(
                      children: [
                        Expanded(child: _mock(light: true)),
                        Expanded(child: _mock(light: false)),
                      ],
                    ),
                },
              ),
            ),
            SizedBox(height: 6.sp),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (selected) ...[
                  Icon(Icons.check_rounded, size: 14.sp, color: accent),
                  SizedBox(width: 3.sp),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Poppins',
                      fontSize: 12.sp,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected ? accent : AppPalette.textB,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// A few bars on a light or dark ground, standing in for a screen.
  Widget _mock({required bool light}) {
    final bg = light ? Colors.white : const Color(0xFF1F2333);
    final bar = light ? const Color(0xFFE5E7EB) : const Color(0xFF3A3F55);
    Widget line(double w, Color c) => Container(
          width: w,
          height: 5,
          margin: const EdgeInsets.only(bottom: 4),
          decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3)),
        );
    return Container(
      color: bg,
      padding: const EdgeInsets.all(7),
      alignment: Alignment.topLeft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              line(14, accent),
              const SizedBox(width: 4),
              line(14, accent.withValues(alpha: 0.6)),
            ],
          ),
          line(26, bar),
          line(18, bar),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  PLAYBACK & ALERTS — equalizer, notifications, reminder, language
// ─────────────────────────────────────────────────────────────────────────────
class _PlaybackAlerts extends StatelessWidget {
  final Color accent;
  const _PlaybackAlerts({required this.accent});

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String key) => ProfileStrings.t(lang, key);
    final effects = context.watch<AudioEffectsService>();
    final videoOn = effects.settingsFor(MediaType.video).enabled;
    final musicOn = effects.settingsFor(MediaType.music).enabled;
    final language = kAppLanguages.firstWhere(
      (l) => l.code == lang,
      orElse: () => kAppLanguages.first,
    );

    Widget toggle(bool on, ValueChanged<bool> onChanged) => Switch(
          value: on,
          onChanged: onChanged,
          activeThumbColor: Colors.white,
          activeTrackColor: accent,
          inactiveThumbColor: Colors.white,
          inactiveTrackColor: AppPalette.border,
          trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
        );

    final rows = <Widget>[
      // Monthly Recap: the last 12 months.
      _SettingRow(
        icon: Icons.auto_awesome_rounded,
        color: const Color(0xFF7C3AED),
        title: RecapStrings.t(lang, 'rc_settings'),
        sub: RecapStrings.t(lang, 'rc_settings_sub'),
        trailing: Icon(Icons.chevron_right_rounded, color: AppPalette.textS),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            settings: const RouteSettings(name: 'RecapListScreen'),
            builder: (_) => const RecapListPage(),
          ),
        ),
      ),
      // Kids Mode setup (a parent's feature).
      _SettingRow(
        icon: Icons.child_care_rounded,
        color: const Color(0xFFF59E0B),
        title: KidsStrings.t(lang, 'kd_title'),
        sub: KidsStrings.t(lang, 'kd_settings_sub'),
        trailing: Icon(Icons.chevron_right_rounded, color: AppPalette.textS),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            settings: const RouteSettings(name: 'KidsSetupScreen'),
            builder: (_) => const KidsSetupPage(),
          ),
        ),
      ),
      // Shared by the video and music players; the chips show which of the
      // two has it switched on, since they are separate.
      _SettingRow(
        icon: Icons.graphic_eq_rounded,
        color: const Color(0xFF16A34A),
        title: EqStrings.t(lang, 'eq_title'),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _StateChip(t('profile_eq_video'), videoOn),
            SizedBox(width: 6.sp),
            _StateChip(t('profile_eq_music'), musicOn),
          ],
        ),
        onTap: () => openEqualizerPage(context),
      ),
      // Air Gesture: wave over the earpiece to control the players.
      ValueListenableBuilder<AirGestureSettings>(
        valueListenable: AirGestureService.instance.settings,
        builder: (context, s, _) => _SettingRow(
          icon: Icons.waving_hand_rounded,
          color: const Color(0xFF059669),
          title: FeatureStrings.t(lang, 'air_title'),
          sub: FeatureStrings.t(lang, 'air_row_sub'),
          trailing: _StateChip(s.enabled ? 'On' : 'Off', s.enabled),
          onTap: () => openAirGestureSettings(context),
        ),
      ),
      // Playback: every movie with this audio language opens in it.
      ValueListenableBuilder<String?>(
        valueListenable: AudioLangPrefs.instance.preferred,
        builder: (context, code, _) => _SettingRow(
          icon: Icons.headphones_rounded,
          color: const Color(0xFF7C3AED),
          title: FeatureStrings.t(lang, 'audio_pref_row'),
          sub: audioLanguageFor(code)?.label ?? FeatureStrings.t(lang, 'audio_pref_none'),
          trailing: Icon(Icons.chevron_right_rounded, color: AppPalette.textS),
          onTap: () => showPreferredAudioLanguageSheet(context),
        ),
      ),
      ValueListenableBuilder<bool>(
        valueListenable: PushPreference.enabled,
        builder: (context, on, _) => _SettingRow(
          icon: Icons.notifications_none_rounded,
          color: const Color(0xFFE11D48),
          title: t('profile_push_title'),
          sub: t('profile_push_sub'),
          trailing: toggle(on, PushPreference.setEnabled),
          onTap: () => PushPreference.setEnabled(!on),
        ),
      ),
      // The evening "new photos & videos today" reminder; WorkManager, so
      // Android only.
      if (Platform.isAndroid)
        ValueListenableBuilder<bool>(
          valueListenable: NewMediaDigest.enabled,
          builder: (context, on, _) => GestureDetector(
            // Debug builds only — see NewMediaDigest.debugRunNow.
            onLongPress: kDebugMode ? NewMediaDigest.debugRunNow : null,
            child: _SettingRow(
              icon: Icons.photo_library_outlined,
              color: const Color(0xFFDB2777),
              title: HomeStrings.t(lang, 'new_media_setting_title'),
              sub: t('profile_reminder_sub'),
              trailing: toggle(on, NewMediaDigest.setEnabled),
              onTap: () => NewMediaDigest.setEnabled(!on),
            ),
          ),
        ),
      _SettingRow(
        icon: Icons.language_rounded,
        color: const Color(0xFF0891B2),
        title: t('profile_language_title'),
        trailing: Container(
          constraints: BoxConstraints(maxWidth: 120.sp),
          padding: EdgeInsets.symmetric(horizontal: 10.sp, vertical: 5.sp),
          decoration: BoxDecoration(
            color: AppPalette.surface,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            language.nativeName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'Poppins',
              fontSize: 11.5.sp,
              fontWeight: FontWeight.w600,
              color: AppPalette.textB,
            ),
          ),
        ),
        onTap: () => showLanguagePickerSheet(context),
      ),
    ];

    return Container(
      decoration: _cardBox(),
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Divider(height: 1, indent: 64.sp, color: AppPalette.border),
            rows[i],
          ],
        ],
      ),
    );
  }
}

class _SettingRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String? sub;
  final Widget trailing;
  final VoidCallback onTap;
  const _SettingRow({
    required this.icon,
    required this.color,
    required this.title,
    this.sub,
    required this.trailing,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 14.sp, vertical: 12.sp),
        child: Row(
          children: [
            Container(
              width: 38.sp,
              height: 38.sp,
              decoration: BoxDecoration(
                color: color.withValues(alpha: AppPalette.isDark ? 0.2 : 0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: color, size: 19.sp),
            ),
            SizedBox(width: 12.sp),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Poppins',
                            fontSize: 13.5.sp,
                            fontWeight: FontWeight.w600,
                            color: AppPalette.textH,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (sub != null)
                    Text(
                      sub!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontFamily: 'Poppins', fontSize: 11.sp, color: AppPalette.textS),
                    ),
                ],
              ),
            ),
            SizedBox(width: 8.sp),
            trailing,
          ],
        ),
      ),
    );
  }
}

/// "Video" / "Music" on the equalizer row: green when that player has it on.
class _StateChip extends StatelessWidget {
  final String label;
  final bool on;
  const _StateChip(this.label, this.on);

  @override
  Widget build(BuildContext context) {
    const green = Color(0xFF16A34A);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 9.sp, vertical: 4.sp),
      decoration: BoxDecoration(
        color: on ? green.withValues(alpha: 0.12) : AppPalette.surface,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: 'Poppins',
          fontSize: 11.sp,
          fontWeight: FontWeight.w600,
          color: on ? green : AppPalette.textS,
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  PREMIUM CARD
// ─────────────────────────────────────────────────────────────────────────────
class _PremiumCard extends StatelessWidget {
  final bool premium;
  const _PremiumCard({required this.premium});

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String key) => ProfileStrings.t(lang, key);

    return Material(
      color: const Color(0xFF141B3D),
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        // Premium users land on the paywall's "manage subscription" state, so
        // nobody is sold what they already own.
        onTap: () => PaywallScreen.show(context),
        child: Stack(
          children: [
            Positioned(
              right: -30,
              top: -30,
              child: Container(
                width: 120,
                height: 120,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.06),
                ),
              ),
            ),
            Positioned(
              left: -40,
              bottom: -50,
              child: Container(
                width: 140,
                height: 140,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFFF59E0B).withValues(alpha: 0.08),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(20.sp, 24.sp, 20.sp, 20.sp),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 64.sp,
                    height: 64.sp,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFFFCD34D), Color(0xFFF59E0B)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFFF59E0B).withValues(alpha: 0.35),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Icon(Icons.workspace_premium_rounded, color: const Color(0xFF78350F), size: 34.sp),
                  ),
                  SizedBox(height: 16.sp),
                  Text(
                    t(premium ? 'profile_premium_you' : 'profile_go_premium'),
                    style: TextStyle(
                      fontFamily: 'Poppins',
                      fontSize: 21.sp,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                  SizedBox(height: 4.sp),
                  Text(
                    t(premium ? 'profile_premium_you_sub' : 'profile_go_premium_sub'),
                    style: TextStyle(fontFamily: 'Poppins', fontSize: 13.sp, height: 1.4, color: Colors.white70),
                  ),
                  SizedBox(height: 18.sp),
                  Container(
                    width: double.infinity,
                    height: 50.sp,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      t(premium ? 'profile_manage' : 'profile_upgrade'),
                      style: TextStyle(
                        fontFamily: 'Poppins',
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF141B3D),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  RATE CARD
// ─────────────────────────────────────────────────────────────────────────────
class _RateCard extends StatefulWidget {
  final Color accent;
  const _RateCard({required this.accent});

  @override
  State<_RateCard> createState() => _RateCardState();
}

class _RateCardState extends State<_RateCard> {
  /// Starts empty. Five pre-filled stars read as a suggested score, and Play's
  /// ratings policy is strict about nudging what users rate. Every star opens
  /// the store the same way, so no rating is filtered either.
  int _rating = 0;

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String key) => ProfileStrings.t(lang, key);

    return Container(
      decoration: _cardBox(radius: 22),
      padding: EdgeInsets.fromLTRB(14.sp, 24.sp, 14.sp, 22.sp),
      child: Column(
        children: [
          Container(
            width: 56.sp,
            height: 56.sp,
            decoration: const BoxDecoration(
              color: Color(0xFFFEF3C7),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.favorite_rounded, color: const Color(0xFFF59E0B), size: 28.sp),
          ),
          SizedBox(height: 14.sp),
          Text(
            t('profile_rate_question'),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Poppins',
              fontSize: 18.sp,
              fontWeight: FontWeight.w800,
              color: AppPalette.textH,
            ),
          ),
          SizedBox(height: 18.sp),
          // Equal shares of the width, so five bigger boxes still fit.
          Row(
            children: [
              for (var i = 0; i < 5; i++) ...[
                if (i > 0) SizedBox(width: 8.sp),
                Expanded(
                  child: GestureDetector(
                    onTap: () {
                      setState(() => _rating = i + 1);
                      _openUrl('https://play.google.com/store/apps/details?id=com.vidnexa.videoplayer');
                    },
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        decoration: BoxDecoration(
                          color: i < _rating ? const Color(0xFFFEF3C7) : AppPalette.surface,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: i < _rating ? const Color(0xFFFBBF24) : AppPalette.border,
                          ),
                        ),
                        child: Icon(
                          i < _rating ? Icons.star_rounded : Icons.star_outline_rounded,
                          color: i < _rating ? const Color(0xFFF59E0B) : AppPalette.textS,
                          size: 32.sp,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          SizedBox(height: 16.sp),
          Text(
            t('profile_rate_tap'),
            style: TextStyle(fontFamily: 'Poppins', fontSize: 12.5.sp, color: AppPalette.textS),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  HELP & MORE
// ─────────────────────────────────────────────────────────────────────────────
class _HelpGrid extends StatelessWidget {
  const _HelpGrid();

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String key) => ProfileStrings.t(lang, key);

    Widget cell(IconData icon, Color color, String label, VoidCallback onTap) => Expanded(
          child: Material(
            color: AppPalette.card,
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: onTap,
              child: Ink(
                decoration: _cardBox(radius: 18),
                padding: EdgeInsets.symmetric(horizontal: 12.sp, vertical: 13.sp),
                child: Row(
                  children: [
                    Container(
                      width: 34.sp,
                      height: 34.sp,
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: AppPalette.isDark ? 0.2 : 0.1),
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: Icon(icon, color: color, size: 18.sp),
                    ),
                    SizedBox(width: 10.sp),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Poppins',
                          fontSize: 12.5.sp,
                          fontWeight: FontWeight.w600,
                          color: AppPalette.textH,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

    return Column(
      children: [
        Row(
          children: [
            cell(Icons.help_outline_rounded, const Color(0xFF0284C7), t('profile_help'),
                () => showHelpSupportSheet(context)),
            SizedBox(width: 10.sp),
            // Same inbox as the drawer's Feedback entry.
            cell(Icons.chat_bubble_outline_rounded, const Color(0xFF16A34A), t('profile_feedback'), () {
              AdsManager.skipNextAppOpen();
              launchUrl(Uri(
                scheme: 'mailto',
                path: 'vidnexaplayer@gmail.com',
                query: 'subject=App Feedback',
              ));
            }),
          ],
        ),
        SizedBox(height: 10.sp),
        Row(
          children: [
            cell(Icons.share_outlined, const Color(0xFF7C3AED), t('profile_share_app'), _shareApp),
            SizedBox(width: 10.sp),
            cell(Icons.shield_outlined, const Color(0xFF64748B), t('profile_privacy_data'),
                () => _openPrivacy(context, lang)),
          ],
        ),
      ],
    );
  }

  /// The privacy policy — and, for users UMP asked for consent (EEA/UK/CH),
  /// the ad privacy choices it requires the app to offer.
  static Future<void> _openPrivacy(BuildContext context, String lang) async {
    final adChoices = await AdsManager.privacyOptionsRequired();
    if (!context.mounted) return;
    if (!adChoices) {
      await _openUrl(_privacyUrl);
      return;
    }
    String t(String key) => ProfileStrings.t(lang, key);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppPalette.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 12.sp),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.description_outlined),
                title: Text(t('profile_privacy_policy'), style: const TextStyle(fontFamily: 'Poppins')),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _openUrl(_privacyUrl);
                },
              ),
              ListTile(
                leading: const Icon(Icons.privacy_tip_outlined),
                title: Text(t('profile_ad_choices'), style: const TextStyle(fontFamily: 'Poppins')),
                onTap: () {
                  Navigator.pop(sheetContext);
                  AdsManager.showPrivacyOptions();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  final String version;
  final Color accent;
  const _Footer({required this.version, required this.accent});

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String key) => ProfileStrings.t(lang, key);
    Widget link(String label, String url) => GestureDetector(
          onTap: () => _openUrl(url),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'Poppins',
              fontSize: 11.5.sp,
              fontWeight: FontWeight.w600,
              color: AppPalette.textB,
              decoration: TextDecoration.underline,
              decorationColor: AppPalette.textS,
            ),
          ),
        );
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            link(t('profile_privacy_policy'), _privacyUrl),
            SizedBox(width: 18.sp),
            link(t('profile_terms'), _termsUrl),
          ],
        ),
        SizedBox(height: 8.sp),
        Text(
          version.isEmpty ? 'Vidnexa Player' : 'Vidnexa Player · v$version',
          style: TextStyle(fontFamily: 'Poppins', fontSize: 10.5.sp, color: AppPalette.textS),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  SOURCE CHIP
// ─────────────────────────────────────────────────────────────────────────────
class _Chip extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _Chip({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      decoration: BoxDecoration(
        color: _T.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _T.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: _T.accent, size: 15),
          const SizedBox(width: 6),
          Text(label, style: _T.outfit(size: 12, w: FontWeight.w500, color: _T.textH)),
        ],
      ),
    ),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
//  HELP & SUPPORT SHEET
// ─────────────────────────────────────────────────────────────────────────────
void showHelpSupportSheet(BuildContext context) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _HelpSupportSheet(),
  );
}

class _HelpSupportSheet extends StatelessWidget {
  const _HelpSupportSheet();

  /// Same inbox and subject as the drawer's Help & Support entry.
  static void _emailSupport() {
    AdsManager.skipNextAppOpen();
    launchUrl(Uri(
      scheme: 'mailto',
      path: 'vidnexaplayer@gmail.com',
      query: 'subject=${Uri.encodeComponent('Help & Support')}',
    ));
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String key) => ProfileStrings.t(lang, key);
    return DraggableScrollableSheet(
      initialChildSize: 0.75,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      builder: (_, controller) {
        return Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Column(
            children: [
              const SizedBox(height: 12),
              Container(
                width: 40, height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFE2E8F0),
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              const SizedBox(height: 20),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Row(
                  children: [
                    Container(
                      width: 48, height: 48,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE0F2FE),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(Icons.help_outline_rounded, color: Color(0xFF0284C7), size: 26),
                    ),
                    const SizedBox(width: 14),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(t('profile_help_support_title'),
                            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
                        Text(t('profile_help_support_sub'),
                            style: const TextStyle(fontSize: 13, color: Color(0xFF64748B))),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              Expanded(
                child: ListView(
                  controller: controller,
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  children: [
                    Text(t('profile_quick_actions'),
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600,
                            color: Color(0xFF64748B), letterSpacing: 0.5)),
                    const SizedBox(height: 12),
                    // Email is the only support channel that actually exists —
                    // no chat, no phone line — so it is the only action shown.
                    Row(
                      children: [
                        _QuickActionCard(icon: Icons.email_outlined, label: t('profile_email'),
                            color: const Color(0xFF9333EA), bg: const Color(0xFFF3E8FF),
                            onTap: _emailSupport),
                      ],
                    ),
                    const SizedBox(height: 28),
                    Text(t('profile_frequently_asked'),
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600,
                            color: Color(0xFF64748B), letterSpacing: 0.5)),
                    const SizedBox(height: 12),
                    _FaqTile(
                      question: t('profile_faq_q1'),
                      answer: t('profile_faq_a1'),
                    ),
                    _FaqTile(
                      question: t('profile_faq_q2'),
                      answer: t('profile_faq_a2'),
                    ),
                    _FaqTile(
                      question: t('profile_faq_q3'),
                      answer: t('profile_faq_a3'),
                    ),
                    _FaqTile(
                      question: t('profile_faq_q4'),
                      answer: t('profile_faq_a4'),
                    ),
                    _FaqTile(
                      question: t('profile_faq_q5'),
                      answer: t('profile_faq_a5'),
                    ),
                    const SizedBox(height: 28),
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF0284C7), Color(0xFF0EA5E9)],
                          begin: Alignment.topLeft, end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(t('profile_still_need_help'),
                                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16)),
                                const SizedBox(height: 4),
                                Text(t('profile_support_reply'),
                                    style: const TextStyle(color: Color(0xFFBAE6FD), fontSize: 13)),
                              ],
                            ),
                          ),
                          ElevatedButton(
                            onPressed: _emailSupport,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: const Color(0xFF0284C7),
                              elevation: 0,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                            ),
                            child: Text(t('profile_contact'), style: const TextStyle(fontWeight: FontWeight.w700)),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 30),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ── Quick Action Card ──────────────────────────────────────────────────────────
class _QuickActionCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color, bg;
  final VoidCallback onTap;

  const _QuickActionCard({
    required this.icon, required this.label,
    required this.color, required this.bg, required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(16)),
          child: Column(
            children: [
              Icon(icon, color: color, size: 26),
              const SizedBox(height: 8),
              Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color)),
            ],
          ),
        ),
      ),
    );
  }
}

// ── FAQ Expandable Tile ────────────────────────────────────────────────────────
class _FaqTile extends StatefulWidget {
  final String question, answer;
  const _FaqTile({required this.question, required this.answer});
  @override
  State<_FaqTile> createState() => _FaqTileState();
}

class _FaqTileState extends State<_FaqTile> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => setState(() => _expanded = !_expanded),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeInOut,
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: _expanded ? const Color(0xFFF0F9FF) : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: _expanded ? const Color(0xFFBAE6FD) : const Color(0xFFE2E8F0),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(widget.question,
                      style: TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w600,
                        color: _expanded ? const Color(0xFF0284C7) : const Color(0xFF1E293B),
                      )),
                ),
                AnimatedRotation(
                  turns: _expanded ? 0.5 : 0,
                  duration: const Duration(milliseconds: 250),
                  child: Icon(Icons.keyboard_arrow_down_rounded,
                      color: _expanded ? const Color(0xFF0284C7) : const Color(0xFF94A3B8)),
                ),
              ],
            ),
            if (_expanded) ...[
              const SizedBox(height: 10),
              Text(widget.answer,
                  style: const TextStyle(fontSize: 13, color: Color(0xFF475569), height: 1.5)),
            ],
          ],
        ),
      ),
    );
  }
}
