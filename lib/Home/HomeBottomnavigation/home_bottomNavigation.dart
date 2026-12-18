import 'dart:async';
import 'dart:io';
import 'dart:ui';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_svg/svg.dart';
import 'package:new_version_plus/new_version_plus.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:videoplayer/Analytics/screen_analytics.dart';
import '../../features/gallery/presentation/pages/gallery_home_page.dart';
import 'package:videoplayer/Utils/color.dart';
import 'package:videoplayer/Utils/internet_banner.dart';
import 'package:videoplayer/Utils/rating_popup.dart';
import '../../Billing/billing_service.dart';
import '../../Billing/paywall_screen.dart';
import '../../Billing/premium_launch_popup.dart';
import '../../NotifyListeners/LanguageProvider/paywall_strings.dart';
import '../../NotifyListeners/LanguageProvider/profile_strings.dart';
import '../../DarkMode/theme_settings_section.dart';
import '../../Utils/app_palette.dart';
import '../../DeviceSpace/device_space.dart';
import '../../LocalMusic/MiniPlayer/mini_player.dart';
import '../../Notification/notification.dart';
import '../../Notification/notification_store.dart';
import '../../NotifyListeners/AppBar/app_bar_color.dart';
import '../../NotifyListeners/LanguageProvider/app_strings.dart';
import '../../NotifyListeners/LanguageProvider/equalizer_strings.dart';
import '../../NotifyListeners/LanguageProvider/language_picker_sheet.dart';
import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../WhatsNew/whats_new.dart';
import '../../NotifyListeners/UserData/user_data.dart';
import '../../SplashScreen/splash_screen.dart';
import '../../StatusSaverScreen/whatsapp_download.dart';
import '../../Utils/textSize.dart';
import 'package:videoplayer/ads/ads_manager.dart';
import '../../app_store/app_store.dart';
import '../../features/equalizer/audio_effects_service.dart';
import '../../features/equalizer/domain/eq_models.dart';
import '../../features/kids/kids_setup_page.dart';
import '../../features/kids/kids_strings.dart';
import '../../features/equalizer/presentation/equalizer_sheet.dart';
import '../HomeScreen/home2.dart';
import '../Me/me.dart';
import '../OfflineMusic/offline_music_tab.dart';
import '../../Notification/new_media_digest.dart';
import '../../features/themes/theme_strings.dart';
import '../../features/themes/themes_entry.dart';
import '../../features/themes/themes_new_badge.dart';
import '../../features/themes/theme_backdrop.dart';
import '../../features/themes/app_theme_controller.dart';

class HomeBottomNavigation extends StatefulWidget {
  final int bottomIndex;

  const HomeBottomNavigation({super.key, this.bottomIndex = 0});

  /// Tab indices, for [goToTab].
  static const int musicTab = 1;
  static const int galleryTab = 2;
  static const int filesTab = 3;

  /// Switches the enclosing bottom bar to [index], as if its button had been
  /// tapped. Returns false when [context] is not inside one — a screen pushed
  /// on top of the shell, say — so the caller can fall back to pushing.
  static bool goToTab(BuildContext context, int index) {
    final shell = context.findAncestorStateOfType<_HomeBottomNavigationState>();
    if (shell == null) return false;
    shell._selectTab(index);
    return true;
  }

  @override
  State<HomeBottomNavigation> createState() => _HomeBottomNavigationState();
}

class _HomeBottomNavigationState extends State<HomeBottomNavigation> {
  final GlobalKey<CustomBottomBarState> bottomNavigationKey =
  GlobalKey<CustomBottomBarState>();

  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  int currentPage = 0;

  /// The Gallery tab's index — named because the app bar also checks it.
  static const int _galleryTab = HomeBottomNavigation.galleryTab;
  String currentVersion = '';

  /// Guards against stacking exit dialogs on rapid back presses.
  bool _exitDialogOpen = false;

  String? userName;
  String userImage = "";


  // NOTE: the old `_toggleTheme()` here was dead code that only wrote a
  // SharedPreferences flag and called `markNeedsBuild()` — it never told
  // ThemeProvider anything, so nothing on screen changed. The working toggle
  // lives in Home/Me/me.dart and goes through ThemeProvider.toggleTheme().

  @override
  void initState() {
    super.initState();

    checkForVersion();

    _getUsername();

    currentPage = widget.bottomIndex;

    final newVersion = NewVersionPlus(
      iOSId: 'com.vidnexa.videoplayer',
      androidId: 'com.vidnexa.videoplayer',
      androidPlayStoreCountry: "in",
      androidHtmlReleaseNotes: true,
    );

    advancedStatusCheck(newVersion);


    // ⭐ Rating prompt now lives HERE (on the home screen) as a bottom sheet,
    // instead of on the splash screen. A small delay lets the home settle (and
    // any update dialog resolve) before the sheet slides up.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future.delayed(const Duration(milliseconds: 900));
      if (!mounted) return;
      // The launch Premium sheet goes first (it has its own rules); when it
      // shows, the review request waits for another session.
      final premiumShown = await PremiumLaunchPopup.maybeShow(context);
      if (!mounted || premiumShown) return;
      await RatingPopup.onAppOpen(context);
    });

    // Moved out of build(): it used to run there unconditionally, so every
    // rebuild of this shell (e.g. every tab switch) re-triggered a
    // SharedPreferences read. Needed once, at startup.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Provider.of<AppBarColorProvider>(context, listen: false).loadColor();
    });

    // A tap on the evening "new photos & videos" reminder lands on Gallery —
    // whether it launched the app (taken here) or arrived while it was open.
    NewMediaDigest.openGalleryRequests.addListener(_openGalleryFromReminder);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _openGalleryFromReminder();
    });

    // Same for a tapped push, which lands on the notification list.
    NotificationStore.instance.openListRequests
        .addListener(_openNotificationsFromPush);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _openNotificationsFromPush();
    });
  }

  void _openNotificationsFromPush() {
    if (!mounted || !NotificationStore.instance.takeOpenListRequest()) return;
    // Back to the shell first, as for the reminder above; that also closes
    // an already-open list, so the one pushed below loads the new entry.
    final shellRoute = ModalRoute.of(context);
    if (shellRoute != null && !shellRoute.isCurrent) {
      Navigator.of(context).popUntil((route) => route == shellRoute);
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        settings: const RouteSettings(name: 'NotificationScreen'),
        builder: (context) => const NotificationScreen(),
      ),
    );
  }

  void _openGalleryFromReminder() {
    if (!mounted || !NewMediaDigest.takeGalleryRequest()) return;
    // Pop anything pushed over the shell (a player, a settings page) so the
    // tab switch is actually visible — back to this shell's own route, never
    // past it.
    final shellRoute = ModalRoute.of(context);
    if (shellRoute != null && !shellRoute.isCurrent) {
      Navigator.of(context).popUntil((route) => route == shellRoute);
    }
    _selectTab(HomeBottomNavigation.galleryTab);
  }

  @override
  void dispose() {
    NewMediaDigest.openGalleryRequests.removeListener(_openGalleryFromReminder);
    NotificationStore.instance.openListRequests
        .removeListener(_openNotificationsFromPush);
    super.dispose();
  }

  Future<void> advancedStatusCheck(NewVersionPlus newVersion) async {
    try {
      final status = await newVersion.getVersionStatus();
      if (status == null || !status.canUpdate) return;

      // Use our own State's context — it is guaranteed to be mounted here.
      // (The old code used a navigatorKey that was never attached to any
      //  Navigator, so `currentContext!` threw as soon as an update existed.)
      if (!mounted) return;

      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => CustomUpgradeDialog(
          currentVersion: status.localVersion,
          newVersion: status.storeVersion,
          releaseNotes: [
            if (status.releaseNotes != null &&
                status.releaseNotes!.trim().isNotEmpty)
              status.releaseNotes!.trim()
            else
              'Bug fixes and performance improvements.',
          ],
        ),
      );
    } catch (e) {
      debugPrint('Update check failed: $e');
    }
  }

  Future<void> checkForVersion() async {
    try {
      final packageInfo = await PackageInfo.fromPlatform();
      if (!mounted) return;
      setState(() => currentVersion = packageInfo.version);
    } catch (e) {
      debugPrint('PackageInfo failed: $e');
    }
  }

  /// The VIDNEXA PLAYER wordmark in the app bar.
  Widget _logo() {
    return Image.network(
      'https://cdn.vidnexaplayer.com/images/logo_text.webp',
      fit: BoxFit.contain,
      // Offline (or CDN down) an Image.network with no errorBuilder rethrows
      // its SocketException through FlutterError.onError, and Crashlytics
      // logs that as a fatal. Same mark ships in the APK, so falling back to
      // it is invisible to the user and cannot fail.
      errorBuilder: (_, __, ___) => Image.asset('assets/logo_blue_text.png'),
    );
  }

  /// Shows the "exit app?" confirmation with a bounce-in animation,
  /// blurred backdrop. It carries a small native ad at the top, kept clear
  /// of the buttons so an Exit tap cannot land on it. No interstitial here:
  /// a full-screen ad on the way out is AdMob's "ad after the app has closed".
  ///
  /// Called from [PopScope.onPopInvokedWithResult]; `WillPopScope` is never
  /// invoked with `android:enableOnBackInvokedCallback="true"` (Android 13+),
  /// which is why the dialog stopped appearing.
  Future<bool> _confirmExit() async {
    return (await showGeneralDialog<bool>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Exit',
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 450),
      pageBuilder: (context, anim1, anim2) => const SizedBox.shrink(),
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        // Elastic bounce + fade + background blur
        final curvedValue = Curves.easeOutBack.transform(animation.value);
        return BackdropFilter(
          filter: ImageFilter.blur(
            sigmaX: 5 * animation.value,
            sigmaY: 5 * animation.value,
          ),
          child: Transform.scale(
            scale: curvedValue,
            child: Opacity(
              opacity: animation.value.clamp(0.0, 1.0),
              child: _buildExitDialog(context),
            ),
          ),
        );
      },
    )) ??
        false;
  }

  /// Clean white exit dialog — white background, black text,
  /// subtle border, red Exit button. Sirf ye method replace karo.
  Widget _buildExitDialog(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: EdgeInsets.symmetric(horizontal: 24.sp),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          // Subtle grey border for clean outline
          border: Border.all(
            color: Colors.black.withValues(alpha: 0.12),
            width: 1.5,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.25),
              blurRadius: 30,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        padding: EdgeInsets.all(18.sp),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Icon in soft red circle
            Container(
              padding: EdgeInsets.all(12.sp),
              decoration: BoxDecoration(
                color: Colors.redAccent.withValues(alpha: 0.1),
                shape: BoxShape.circle,
                border: Border.all(
                  color: Colors.redAccent.withValues(alpha: 0.35),
                  width: 1.2,
                ),
              ),
              child: Icon(
                Icons.power_settings_new_rounded,
                color: Colors.redAccent,
                size: 28.sp,
              ),
            ),
            SizedBox(height: 12.sp),

            Text(
              'Exit App',
              style: (TextStyle(
                  color: Colors.black,
                  fontSize: TextSizes.textlarge,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.2,
                )).copyWith(fontFamily: 'OpenSans'),
            ),
            SizedBox(height: 6.sp),
            Text(
              'Are you sure you want to exit the app?',
              style: (TextStyle(
                  color: Colors.black54,
                  fontSize: TextSizes.textmedium,
                )).copyWith(fontFamily: 'OpenSans'),
              textAlign: TextAlign.center,
            ),

            // Thin divider line for clean look
            Padding(
              padding: EdgeInsets.symmetric(vertical: 12.sp),
              child: Divider(
                color: Colors.black.withValues(alpha: 0.08),
                thickness: 1,
                height: 1,
              ),
            ),

            Row(
              children: [
                // Cancel — outlined, white bg, black border & text
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      backgroundColor: Colors.white,
                      side: BorderSide(
                        color: Colors.black.withValues(alpha: 0.3),
                        width: 1.4,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      padding: EdgeInsets.symmetric(vertical: 11.sp),
                    ),
                    onPressed: () => Navigator.of(context).pop(false),
                    child: Text(
                      'Cancel',
                      style: (TextStyle(
                          color: Colors.black87,
                          fontSize: TextSizes.textmedium,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.5,
                        )).copyWith(fontFamily: 'OpenSans'),
                    ),
                  ),
                ),
                SizedBox(width: 10.sp),
                // Exit — solid RED bg, white text
                Expanded(
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.redAccent,
                      foregroundColor: Colors.white,
                      elevation: 6,
                      shadowColor: Colors.redAccent.withValues(alpha: 0.4),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      padding: EdgeInsets.symmetric(vertical: 11.sp),
                    ),
                    onPressed: () => Navigator.of(context).pop(true),
                    child: Text(
                      'Exit',
                      style: (TextStyle(
                          color: Colors.white,
                          fontSize: TextSizes.textmedium,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.5,
                        )).copyWith(fontFamily: 'OpenSans'),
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
  @override
  Widget build(BuildContext context) {
    AppPalette.sync(context);
    return PopScope(
      // Block the automatic pop so we can ask first.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (_exitDialogOpen) return; // ignore repeated back presses
        _exitDialogOpen = true;

        final bool shouldExit;
        try {
          shouldExit = await _confirmExit();
        } finally {
          _exitDialogOpen = false;
        }

        if (!shouldExit) return;

        // This screen is the ROOT route (splash used pushReplacement), so
        // `Navigator.pop()` has nothing to pop back to — it either no-ops or
        // leaves a black screen. `SystemNavigator.pop()` is what actually
        // hands control back to Android and closes the app.
        await SystemNavigator.pop();
      },
      child: Scaffold(
        key: _scaffoldKey,
        // Assign the key to the Scaffold
        backgroundColor: AppPalette.surface,
        // The Gallery tab brings its own header (title, search, and the
        // Photos / Albums / Tools tabs); stacking this one above it would
        // spend two bars of height on chrome.
        appBar: currentPage == _galleryTab ? null : AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          surfaceTintColor: Colors.transparent,
          automaticallyImplyLeading: false,
          // Blue at the very top (behind the status bar) fading down into the
          // screen's own background, so the bar has no visible bottom edge —
          // it just runs into the page. White status-bar icons on the blue.
          // SizedBox.expand: a childless DecoratedBox sizes itself to nothing
          // here and the gradient never showed.
          //
          // Light: the "deep blue to white" reference, sampled stop by stop.
          // Dark: the same blue thinning out over the dark page instead —
          // the pale blues of the light ramp glare there.
          flexibleSpace: SizedBox.expand(
            child: DecoratedBox(
              decoration: BoxDecoration(
                // A new app theme: its own glow fading into its page colour.
                gradient: ThemeBackdrop.appBarGradient() ?? (AppPalette.isDark
                    ? LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          const Color(0xFF064DC8),
                          const Color(0xFF025FED).withValues(alpha: 0.75),
                          const Color(0xFF1274FD).withValues(alpha: 0.35),
                          AppPalette.surface,
                        ],
                        stops: const [0.0, 0.2, 0.5, 0.85],
                      )
                    : LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          const Color(0xFF064DC8),
                          const Color(0xFF025FED),
                          const Color(0xFF1274FD),
                          const Color(0xFF539DFD),
                          const Color(0xFF9FC8FD),
                          const Color(0xFFDEEAFB),
                          AppPalette.surface,
                        ],
                        stops: const [0.0, 0.15, 0.25, 0.40, 0.55, 0.70, 0.82],
                      )),
              ),
            ),
          ),
          systemOverlayStyle: AppPalette.hasThemeRoles && !AppPalette.isDark
              ? SystemUiOverlayStyle.dark
              : SystemUiOverlayStyle.light,
          title: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  // The purple folder button that used to sit beside this one —
                  // an unlabelled square shortcut to DeviceSpaceScreen — now
                  // lives in the Media Categories row as a "Files" tile, where
                  // it has a name next to it. The drawer's File Manager entry
                  // is unchanged.
                  //
                  // With it gone, the menu button stands alone, so it takes
                  // over the gradient that pair used to share: a flat
                  // `grey.shade200` square with a black glyph looked like a
                  // disabled control next to the coloured logo, and — being
                  // hardcoded — stayed pale grey with a black icon in dark
                  // mode too.
                  Material(
                    color: Colors.transparent,
                    borderRadius: BorderRadius.circular(14),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => _scaffoldKey.currentState?.openDrawer(),
                      child: Ink(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          gradient: const LinearGradient(
                            colors: [Color(0xFF3B82F6), Color(0xFF9333EA)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF6D28D9)
                                  .withValues(alpha: 0.28),
                              blurRadius: 10,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        padding: const EdgeInsets.all(9),
                        child: const Icon(
                          Icons.grid_view_rounded,
                          size: 20,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              // Flexible, not a bare SizedBox: the wordmark has no width
              // constraint of its own, so once the PRO button grew a label the
              // three fixed-width clusters could add up to more than the app
              // bar on a narrow screen. Letting the logo give way is the right
              // thing to squeeze — it is the one element here that reads fine
              // slightly smaller.
              Flexible(
                child: SizedBox(
                  height: 35.sp,
                  child: _logo(),
                ),
              ),

              Row(
                children: [
                  // Kids Mode: starts straight away once a parent has set
                  // it up, otherwise opens the setup.
                  // Same pale square as the language button, so it reads on
                  // the light end of the bar gradient too.
                  Tooltip(
                    message: KidsStrings.t(context.watch<LocaleProvider>().locale.languageCode, 'kd_icon_tip'),
                    child: GestureDetector(
                      onTap: () => openKidsMode(context),
                      child: Container(
                        decoration: BoxDecoration(
                          color: _headerButtonFill,
                          border: Border.all(color: _headerButtonBorder),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.all(8),
                        child: Icon(Icons.child_care_rounded, color: _headerButtonIcon),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // ✦ PRO — first in the right-hand cluster rather than last,
                  // so the notification bell keeps the far-right corner users
                  // already reach for. Hidden once bought: there is nothing
                  // left to sell, and the space is better given back.
                  if (!context.watch<BillingService>().isPremium) ...[
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                    GestureDetector(
                      onTap: () => PaywallScreen.show(context),
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFFFFB800), Color(0xFFFF8C00)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFFFFB800)
                                  .withValues(alpha: 0.35),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        // The medal on its own said "something premium" but
                        // never which word to look for, and it sat next to
                        // three other icon-only squares. The label is what
                        // makes it read as the upgrade button.
                        padding: const EdgeInsets.fromLTRB(8, 9, 10, 9),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.workspace_premium_rounded,
                              size: 18,
                              color: Colors.white,
                            ),
                            SizedBox(width: 3),
                            Text(
                              'PRO',
                              style: TextStyle(
                                fontFamily: 'Poppins',
                                fontSize: 12,
                                height: 1.1,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.4,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                      ],
                    ),
                    const SizedBox(width: 8),
                  ],


                  // 🌐 Language — quick access to the same picker as the drawer.
                  Stack(
                    children: [
                      GestureDetector(
                        onTap: () => showLanguagePickerSheet(context),
                        child: Container(
                          decoration: BoxDecoration(
                            color: _headerButtonFill,
                            // Faint outline so the pale button keeps its shape on the
                            // light end of the bar gradient.
                            border: Border.all(color: _headerButtonBorder),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          padding: const EdgeInsets.all(8),
                          child: Icon(Icons.language_rounded, color: _headerButtonIcon),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 8),
                  Stack(
                    children: [
                      GestureDetector(
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              settings: const RouteSettings(name: 'NotificationScreen'),
                              builder: (context) => const NotificationScreen(),
                            ),
                          );
                        },
                        child: Container(
                          decoration: BoxDecoration(
                            color: _headerButtonFill,
                            // Faint outline so the pale button keeps its shape on the
                            // light end of the bar gradient.
                            border: Border.all(color: _headerButtonBorder),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          padding: const EdgeInsets.all(8),
                          child: Icon(Icons.notifications_none,
                              color: _headerButtonIcon),
                        ),
                      ),
                      // Unread count, straight from the store. Rebuilds on its
                      // own when a push arrives or the list is read, so this
                      // screen never has to poll.
                      Positioned(
                        top: 0,
                        right: 0,
                        child: ValueListenableBuilder<int>(
                          valueListenable:
                              NotificationStore.instance.unreadCount,
                          builder: (context, unread, _) {
                            if (unread == 0) return const SizedBox.shrink();
                            return Container(
                              constraints: const BoxConstraints(minWidth: 16),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.red.shade600,
                                borderRadius: BorderRadius.circular(9),
                                border: Border.all(
                                  color: AppPalette.surface,
                                  width: 1.5,
                                ),
                              ),
                              child: Text(
                                unread > 99 ? '99+' : '$unread',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(width: 0),

                ],
              ),
            ],
          ),
        ),

        body: Stack(
          children: [
            // The page colour, or a new theme's gradient and background
            // animation (Home draws over it with a transparent page).
            ThemeBackdrop(
              child: Center(
                child: _getPage(currentPage),
              ),
            ),

            // 🌐 Internet on/off banner — floats at the top, non-blocking.
            const Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: InternetStatusBanner(),
            ),
          ],
        ),

        bottomNavigationBar: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Gap keeps the ad's button off the tab bar (accidental clicks).
            const BottomBannerBar(
              padding: EdgeInsets.only(bottom: 8),
              safeArea: false,
            ),

            const MiniPlayer(),   // 👈 YAHI ADD KARNA HAI

            /// 🔥 Bottom Navigation
            CustomBottomBar(
              initialSelection: widget.bottomIndex,
              key: bottomNavigationKey,
              onTabChangedListener: _onTabChanged,
            ),

          ],
        ),

        drawer: Drawer(
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.zero,
            ),
            width: MediaQuery.sizeOf(context).width * .7,
            // backgroundColor: ColorSelect.maineColor,
            child: SettingsScreen(
              user: userName ?? 'User Name',
              userImage: userImage, currentVersion: currentVersion,
            )),
      ),
    );
  }

  // Header squares (Kids, Language, Bell): pale with a black glyph as before;
  // with a new app theme, its card and icon colours.
  Color get _headerButtonFill =>
      AppPalette.hasThemeRoles ? AppPalette.card : Colors.grey.shade100;
  Color get _headerButtonBorder =>
      AppPalette.hasThemeRoles ? AppPalette.border : const Color(0xFFDDE3EE);
  Color get _headerButtonIcon =>
      AppPalette.hasThemeRoles ? AppPalette.icon : Colors.black;

  void _onTabChanged(int position) {
    setState(() {
      currentPage = position;
    });
    // Tab switch koi naya route nahi banata, isliye Firebase ko
    // naam yahan se bhejna padta hai — warna chaaron tab ek hi
    // screen ke andar chhup jaate.
    ScreenAnalytics.instance.setScreen(_tabScreenName(position));
  }

  /// A tab change that did not come from the bar itself (see
  /// [HomeBottomNavigation.goToTab]): moves the bar's highlight too.
  void _selectTab(int index) {
    if (index == currentPage) return;
    bottomNavigationKey.currentState?.select(index);
    _onTabChanged(index);
  }

  Widget _getPage(int page) {
    switch (page) {
      case 0:
        return const DemoHomeScreen();
    // case 1:
    //   return Container();
      case 1:
        return const OfflineMusicTabScreen();
      case _galleryTab:
        return const GalleryHomePage(embedded: true);
      case 3:
        return const DeviceSpaceScreen(embedded: true);
      case 4:
        return const UserProfilePage();
      default:
        return const DemoHomeScreen(); // Fallback to HomeScreen
    }
  }

  /// Firebase "Screens" report ke naam — [_getPage] ke saath hi rakha hai
  /// taaki naya tab jodte waqt dono ek saath dikhein.
  static String _tabScreenName(int page) {
    switch (page) {
      case 1:
        return 'OfflineMusicScreen';
      case _galleryTab:
        return 'GalleryTabScreen';
      case 3:
        return 'FilesTabScreen';
      case 4:
        return 'ProfileScreen';
      case 0:
      default:
        return 'HomeScreen';
    }
  }

  void _getUsername() async {
    AppStore appStore = AppStore();
    String name = await appStore.getUserName();
    if (!mounted) return;
    setState(() {
      userName = name;
    });
  }
}

class CustomBottomBar extends StatefulWidget {
  final int initialSelection;
  final ValueChanged<int> onTabChangedListener;
  @override
  final GlobalKey<CustomBottomBarState> key;

  const CustomBottomBar({
    required this.initialSelection,
    required this.onTabChangedListener,
    required this.key,
  }) : super(key: key);

  @override
  CustomBottomBarState createState() => CustomBottomBarState();
}

class CustomBottomBarState extends State<CustomBottomBar> {
  late int _currentIndex;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialSelection;
  }

  /// Highlights [index] without reporting it back — the shell already knows.
  void select(int index) => setState(() => _currentIndex = index);

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;

    return BottomNavigationBar(
      currentIndex: _currentIndex,
      onTap: (index) {
        setState(() {
          _currentIndex = index;
        });
        widget.onTabChangedListener(index);
      },
      backgroundColor: ColorSelect.maineColor2,
      selectedItemColor: ColorSelect.textcolor,
      unselectedItemColor:
          AppThemeController.instance.effectiveSpecial?.onBottomBarMuted ??
              Colors.grey,
      showUnselectedLabels: true,
      type: BottomNavigationBarType.fixed,
      selectedLabelStyle: (TextStyle(
          color: Theme.of(context).colorScheme.secondary,
          fontSize: 11.sp,
          fontWeight: FontWeight.w600,
        )).copyWith(fontFamily: 'OpenSans'),
      unselectedLabelStyle: (TextStyle(
          color: Theme.of(context).colorScheme.secondary,
          fontSize: 11.sp,
          fontWeight: FontWeight.w600,
        )).copyWith(fontFamily: 'OpenSans'),
      items: [
        _navItem(_svg('assets/home.svg'), AppStrings.t(lang, 'nav_home')),
        _navItem(_svg('assets/music.svg'), AppStrings.t(lang, 'nav_music')),
        // No SVGs for gallery or files in assets/, so Material icons at the
        // same 20px.
        _navItem(_material(Icons.photo_library_rounded),
            AppStrings.t(lang, 'nav_gallery')),
        _navItem(_material(Icons.folder_rounded),
            AppStrings.t(lang, 'nav_files'),
            feature: NewFeature.files),
        _navItem(_svg('assets/account.svg'), AppStrings.t(lang, 'nav_profile')),
      ],
    );
  }

  /// One tab. The idle and the selected icon sit in the same-sized circle —
  /// only its fill changes. The selected one used to gain padding the idle
  /// one did not have (5sp on Home, 3sp elsewhere), so every tap grew the
  /// tallest item and the whole bar jumped up or down with it.
  BottomNavigationBarItem _navItem(
    Widget Function(Color color) glyph,
    String label, {
    NewFeature? feature,
  }) {
    Widget circle(Color fill, Color iconColor) {
      final icon = Container(
        padding: EdgeInsets.all(4.sp),
        decoration: BoxDecoration(color: fill, shape: BoxShape.circle),
        child: glyph(iconColor),
      );
      if (feature == null) return icon;
      // Same footprint either way, so the dot appearing or going never
      // moves the bar.
      return Stack(
        clipBehavior: Clip.none,
        children: [
          icon,
          Positioned(top: -1, right: -1, child: NewDot(feature)),
        ],
      );
    }

    // The round Home button takes the app theme's own colours.
    final t = AppThemeController.instance.effectiveSpecial;
    return BottomNavigationBarItem(
      icon: circle(Colors.transparent, t?.onBottomBarMuted ?? Colors.grey),
      activeIcon: circle(
        t?.homeButton ?? ColorSelect.maineColor,
        t?.onHomeButton ?? Colors.white,
      ),
      label: label,
    );
  }

  static Widget Function(Color) _svg(String asset) => (color) => SvgPicture.asset(
        asset,
        colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
        height: 20,
        width: 20,
      );

  static Widget Function(Color) _material(IconData icon) =>
      (color) => Icon(icon, color: color, size: 20);
}

class SettingsScreen extends StatefulWidget {
  final String user;
  final String userImage;
  final String currentVersion;

  const SettingsScreen({
    super.key,
    required this.user,
    required this.userImage,
    required this.currentVersion,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  /// Follows the real theme instead of a local flag.
  ///
  /// This screen was already written with a full dark palette — every tile,
  /// divider and label had an `isNightMode ? ... : ...` branch. The flag it
  /// read was just a `bool` that nothing ever set to true (the switch that
  /// used to flip it only called `setState` and never reached ThemeProvider),
  /// so the dark half of this file had never once been drawn.
  bool get isNightMode => Theme.of(context).brightness == Brightness.dark;

  /// [classic] as before, or [themed] while one of the new app themes is on.
  Color _c(Color classic, Color themed) =>
      AppPalette.hasThemeRoles ? themed : classic;




  @override
  Widget build(BuildContext context) {
    AppPalette.sync(context);
    final userModel = Provider.of<UserModel>(context);
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String key) => AppStrings.t(lang, key);

    return Scaffold(
      backgroundColor: _c(isNightMode ? const Color(0xff0F172A) : const Color(0xffF6F8FC), AppPalette.surface),
      body: SafeArea(
        child: Column(
          children: [
            _buildTopBar(context),
            Expanded(
              child: ListView(
                padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 6.h),
                children: [
                  _buildProfileCard(context, userModel),
                  SizedBox(height: 12.h),

                  // Only shown to someone who can still buy it. A subscriber
                  // already sees their status on the Profile tab, and an
                  // "Upgrade" card sitting in the drawer of a paying user is
                  // the kind of thing that gets refunded.
                  if (!context.watch<BillingService>().isPremium) ...[
                    _buildProCard(context, lang),
                    SizedBox(height: 12.h),
                  ],

                  _buildSectionTitle(t('drawer_main_features')),
                  SizedBox(height: 6.h),

                  _buildSettingsTile(
                    context,
                    icon: Icons.dashboard_customize_rounded,
                    iconBg: const Color(0xff7C3AED),
                    title: t('drawer_dashboard'),
                    subtitle: t('drawer_dashboard_sub'),
                    onTap: () {
                      Navigator.of(context).pop();
                    },
                  ),

                  _buildSettingsTile(
                    context,
                    iconWidget: Image.asset(
                      'assets/image-gallery.png',
                      width: 15.w,
                      height: 15.w,
                      color: Colors.white,
                    ),
                    iconBg: const Color(0xffB45309),
                    title: t('drawer_all_photos'),
                    subtitle: t('drawer_all_photos_sub'),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          settings: const RouteSettings(name: 'GalleryHomeScreen'),
                          builder: (context) => const GalleryHomePage(),
                        ),
                      );
                    },
                  ),

                  _buildSettingsTile(
                    context,
                    iconWidget: Image.asset(
                      'assets/music_img.png',
                      width: 15.w,
                      height: 15.w,
                      color: Colors.white,
                    ),
                    iconBg: const Color(0xff9333EA),
                    title: t('drawer_all_musics'),
                    subtitle: t('drawer_all_musics_sub'),
                    // Switches to the Music tab and closes the drawer, rather
                    // than pushing a second shell with its own bottom bar.
                    onTap: () {
                      if (HomeBottomNavigation.goToTab(
                          context, HomeBottomNavigation.musicTab)) {
                        Navigator.pop(context);
                        return;
                      }
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          settings: const RouteSettings(name: 'OfflineMusicScreen'),
                          builder: (context) => const HomeBottomNavigation(
                            bottomIndex: HomeBottomNavigation.musicTab,
                          ),
                        ),
                      );
                    },
                  ),

                  _buildSettingsTile(
                    context,
                    iconWidget: Image.asset(
                      'assets/folder_img.png',
                      width: 15.w,
                      height: 15.w,
                      color: Colors.white,
                    ),
                    iconBg: const Color(0xff0F766E),
                    title: t('drawer_file_manager'),
                    subtitle: t('drawer_file_manager_sub'),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          settings: const RouteSettings(name: 'DeviceSpaceScreen'),
                          builder: (context) => const DeviceSpaceScreen(),
                        ),
                      );
                    },
                  ),

                  _buildSettingsTile(
                    context,
                    icon: Icons.download_for_offline_rounded,
                    iconBg: const Color(0xff16A34A),
                    title: t('drawer_status_saver'),
                    subtitle: t('drawer_status_saver_sub'),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          settings: const RouteSettings(name: 'StatusSaverScreen'),
                          builder: (context) => const StatusSaverHomePage(),
                        ),
                      );
                    },
                  ),

                  SizedBox(height: 12.h),
                  _buildSectionTitle(t('drawer_preferences')),
                  SizedBox(height: 6.h),

                  // Same shared equalizer the two players open. Its own Builder
                  // so the live on/off state only rebuilds this tile, not the
                  // whole drawer.
                  //
                  // Video and music keep separate master switches, so the
                  // subtitle names both — "on" alone would be wrong half the
                  // time.
                  Builder(builder: (tileContext) {
                    final effects = tileContext.watch<AudioEffectsService>();
                    final video = effects.settingsFor(MediaType.video).enabled;
                    final music = effects.settingsFor(MediaType.music).enabled;
                    final anyOn = video || music;

                    return _buildSettingsTile(
                      tileContext,
                      icon: Icons.graphic_eq_rounded,
                      iconBg: anyOn
                          ? const Color(0xff16A34A)
                          : const Color(0xff0EA5E9),
                      title: EqStrings.t(lang, 'eq_title'),
                      subtitle: anyOn
                          ? '${EqStrings.t(lang, 'eq_media_video')}: '
                              '${EqStrings.t(lang, video ? 'eq_on' : 'eq_off')}'
                              '  ·  ${EqStrings.t(lang, 'eq_media_music')}: '
                              '${EqStrings.t(lang, music ? 'eq_on' : 'eq_off')}'
                          : EqStrings.t(lang, 'eq_entry_sub'),
                      onTap: () {
                        // Close the drawer first, otherwise the equalizer opens
                        // behind it and the scrim stays over the page.
                        Navigator.pop(tileContext);
                        openEqualizerPage(tileContext);
                      },
                    );
                  }),

                  // Replaces a dark-mode switch that only ever wrote a local
                  // `setState` flag — it never reached ThemeProvider, so
                  // flipping it changed nothing. This drives the real theme,
                  // and adds "follow system" and the accent picker, which a
                  // two-state switch could not express.
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: 4.w,
                      vertical: 6.h,
                    ),
                    child: const ThemeSettingsSection(showHeader: false),
                  ),

                  const SizedBox(
                    height: 10,
                  ),

                  // Themes: after the accent colours, before Language.
                  _buildSettingsTile(
                    context,
                    iconWidget: ThemesRowIcon(size: 34.w, radius: 10.r),
                    iconBg: Colors.transparent,
                    title: ThemeStrings.t(lang, 'tm_title'),
                    subtitle: ThemeStrings.t(lang, 'tm_row_sub'),
                    badge: const ThemesNewBadge(),
                    onTap: () {
                      // Close the drawer first, like the equalizer tile.
                      Navigator.pop(context);
                      openThemesPage(context);
                    },
                  ),

                  _buildSettingsTile(
                    context,
                    icon: Icons.language_rounded,
                    iconBg: const Color(0xff0891B2),
                    title: t('drawer_language'),
                    subtitle: t('drawer_language_sub'),
                    onTap: () {
                      showLanguagePickerSheet(context, isDark: isNightMode);
                    },
                  ),

                  SizedBox(height: 12.h),
                  _buildSectionTitle(t('drawer_support_more')),
                  SizedBox(height: 6.h),

                  _buildSettingsTile(
                    context,
                    icon: Icons.notifications_none_rounded,
                    iconBg: const Color(0xffEC4899),
                    title: t('drawer_notifications'),
                    subtitle: t('drawer_notifications_sub'),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          settings: const RouteSettings(name: 'NotificationScreen'),
                          builder: (context) => const NotificationScreen(),
                        ),
                      );
                    },
                  ),

                  _buildSettingsTile(
                    context,
                    iconWidget: SvgPicture.asset(
                      'assets/privacy.svg',
                      colorFilter: const ColorFilter.mode(
                        Colors.white,
                        BlendMode.srcIn,
                      ),
                      width: 15.w,
                      height: 15.w,
                    ),
                    iconBg: const Color(0xff334155),
                    title: t('drawer_privacy'),
                    subtitle: t('drawer_privacy_sub'),
                    onTap: () async {
                      final Uri url = Uri.parse(
                        'https://vidnexaplayer.com/privacy-policy.html',
                      );
                      AdsManager.skipNextAppOpen();
                      if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
                        throw 'Could not launch $url';
                      }
                    },
                  ),

                  _buildSettingsTile(
                    context,
                    icon: Icons.star_rate_rounded,
                    iconBg: const Color(0xffF97316),
                    title: t('drawer_rate_us'),
                    subtitle: t('drawer_rate_us_sub'),
                    onTap: () async {
                      final Uri url = Uri.parse(
                        'https://play.google.com/store/apps/details?id=com.vidnexa.videoplayer',
                      );
                      AdsManager.skipNextAppOpen();
                      if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
                        throw 'Could not launch $url';
                      }
                    },
                  ),

                  _buildSettingsTile(
                    context,
                    icon: Icons.support_agent_rounded,
                    iconBg: const Color(0xff0EA5E9),
                    title: t('drawer_help_support'),
                    subtitle: t('drawer_help_support_sub'),
                    onTap: () async {
                      final Uri emailLaunchUri = Uri(
                        scheme: 'mailto',
                        path: 'vidnexaplayer@gmail.com',
                        query: 'subject=${Uri.encodeComponent('Help & Support')}',
                      );
                      AdsManager.skipNextAppOpen();
                      await launchUrl(emailLaunchUri);
                    },
                  ),

                  _buildSettingsTile(
                    context,
                    icon: Icons.feedback_rounded,
                    iconBg: const Color(0xff8B5CF6),
                    title: t('drawer_feedback'),
                    subtitle: t('drawer_feedback_sub'),
                    onTap: () async {
                      final Uri emailLaunchUri = Uri(
                        scheme: 'mailto',
                        path: 'vidnexaplayer@gmail.com',
                        query: 'subject=App Feedback',
                      );
                      AdsManager.skipNextAppOpen();
                      await launchUrl(emailLaunchUri);
                    },
                  ),

                  _buildSettingsTile(
                    context,
                    icon: Icons.share_rounded,
                    iconBg: const Color(0xff0284C7),
                    title: t('drawer_share_app'),
                    subtitle: t('drawer_share_app_sub'),
                    onTap: () {
                      AdsManager.skipNextAppOpen();
                      SharePlus.instance.share(
                        ShareParams(
                          text:
                          'Check out this Vidnexa Video Player App: https://play.google.com/store/apps/details?id=com.vidnexa.videoplayer&pcampaignid=web_share',
                          subject: 'Download this App',
                        ),
                      );
                    },
                  ),

                  SizedBox(height: 14.h),
                  _buildVersionCard(),
                  SizedBox(height: 10.h),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(12.w, 4.h, 12.w, 8.h),
      child: Row(
        children: [
          SizedBox(
            height: 28.h,
          child: Image.network(
                    'https://cdn.vidnexaplayer.com/images/logo_text.webp',
                    // Offline (or CDN down) an Image.network with no
                    // errorBuilder rethrows its SocketException through
                    // FlutterError.onError, and Crashlytics logs that as a
                    // fatal. Same mark ships in the APK, so falling back to
                    // it is invisible to the user and cannot fail.
                    errorBuilder: (_, __, ___) =>
                        Image.asset('assets/logo_blue_text.png'),
                  )),

          const Spacer(),
          GestureDetector(
            onTap: () => Navigator.of(context).pop(),
            child: Container(
              height: 32.h,
              width: 32.h,
              decoration: BoxDecoration(
                color: _c(isNightMode ? const Color(0xff1E293B) : Colors.white, AppPalette.card),
                borderRadius: BorderRadius.circular(10.r),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.05),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Icon(
                Icons.close_rounded,
                color: _c(isNightMode ? Colors.white : Colors.black87, AppPalette.icon),
                size: 16.sp,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProfileCard(BuildContext context, UserModel user) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(12.w),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16.r),
        gradient: const LinearGradient(
          colors: [
            Color(0xff2563EB),
            Color(0xff7C3AED),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xff7C3AED).withValues(alpha: 0.18),
            blurRadius: 12,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: [
          user.imagePath != null
              ? CircleAvatar(
            radius: 22.r,
            backgroundImage: FileImage(File(user.imagePath!)),
          )
              : CircleAvatar(
            radius: 22.r,
            backgroundColor: Colors.white.withValues(alpha: 0.18),
            child: Icon(
              Icons.person,
              size: 22.sp,
              color: Colors.white,
            ),
          ),
          SizedBox(width: 10.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  // `user.name` is non-nullable, so the old null check and `!`
                  // were dead code — only the emptiness check matters.
                  user.name.trim().isNotEmpty ? user.name : 'User',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: (TextStyle(
                      color: Colors.white,
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w700,
                    )).copyWith(fontFamily: 'RadioCanada'),
                ),
                // Only for real subscribers: a "Premium Member" label on a
                // free account is a misleading claim about what they have.
                if (context.watch<BillingService>().isPremium) ...[
                  SizedBox(height: 4.h),
                  Text(
                    ProfileStrings.t(
                        context.watch<LocaleProvider>().locale.languageCode,
                        'profile_premium_member'),
                    style: (TextStyle(
                        color: Colors.white70,
                        fontSize: 10.sp,
                        fontWeight: FontWeight.w600,
                      )).copyWith(fontFamily: 'OpenSans'),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Gold upsell card at the top of the drawer.
  ///
  /// Styled to match the "Remove Ads" tile on the Profile tab rather than the
  /// neutral `_buildSettingsTile` rows around it — this is the one entry here
  /// that is selling something, so it should not read as another setting.
  Widget _buildProCard(BuildContext context, String lang) {
    const gold = Color(0xFFFFB800);
    const goldGrad = LinearGradient(
      colors: [Color(0xFFFFB800), Color(0xFFFF8C00)],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    );

    return GestureDetector(
      onTap: () {
        // Close the drawer first: leaving it open puts the paywall behind a
        // scrim the user then has to dismiss twice.
        Navigator.of(context).pop();
        PaywallScreen.show(context);
      },
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 12.h),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              gold.withValues(alpha: isNightMode ? 0.18 : 0.10),
              const Color(0xFFE8382C).withValues(alpha: 0.06),
            ],
          ),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: gold.withValues(alpha: 0.35)),
        ),
        child: Row(
          children: [
            Container(
              width: 34.w,
              height: 34.w,
              decoration: BoxDecoration(
                gradient: goldGrad,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                Icons.workspace_premium_rounded,
                color: Colors.white,
                size: 18.w,
              ),
            ),
            SizedBox(width: 10.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    PaywallStrings.t(lang, 'paywall_title'),
                    style: TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w700,
                      color: _c(isNightMode ? Colors.white : const Color(0xFF111827), AppPalette.textH),
                    ),
                  ),
                  SizedBox(height: 2.h),
                  Text(
                    PaywallStrings.t(lang, 'paywall_subtitle'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: 10.sp,
                      color: _c(isNightMode ? Colors.white70 : const Color(0xFF6B7280), AppPalette.textB),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(width: 6.w),
            Container(
              padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 5.h),
              decoration: BoxDecoration(
                gradient: goldGrad,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Text(
                'PRO',
                style: TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: 10.sp,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                  letterSpacing: 0.8,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: EdgeInsets.only(left: 2.w),
      child: Text(
        title,
        style: (TextStyle(
            color: _c(isNightMode ? Colors.white : const Color(0xff0F172A), AppPalette.textH),
            fontSize: 11.sp,
            fontWeight: FontWeight.w700,
          )).copyWith(fontFamily: 'OpenSans'),
      ),
    );
  }

  Widget _buildSettingsTile(
      BuildContext context, {
        IconData? icon,
        Widget? iconWidget,
        required Color iconBg,
        required String title,
        required String subtitle,
        required VoidCallback onTap,
        Widget? badge,
      }) {
    return Container(
      margin: EdgeInsets.only(bottom: 8.h),
      decoration: BoxDecoration(
        color: _c(isNightMode ? const Color(0xff1E293B) : Colors.white, AppPalette.card),
        borderRadius: BorderRadius.circular(14.r),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.035),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: ListTile(
        minLeadingWidth: 0,
        dense: true,
        visualDensity: const VisualDensity(vertical: -2),
        contentPadding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 2.h),
        leading: Container(
          height: 34.h,
          width: 34.w,
          decoration: BoxDecoration(
            color: iconBg,
            borderRadius: BorderRadius.circular(10.r),
          ),
          child: Center(
            child: iconWidget ??
                Icon(
                  icon,
                  color: Colors.white,
                  size: 17.sp,
                ),
          ),
        ),
        title: Row(
          children: [
            Flexible(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: (TextStyle(
                    color: _c(isNightMode ? Colors.white : const Color(0xff111827), AppPalette.textH),
                    fontSize: 11.5.sp,
                    fontWeight: FontWeight.w700,
                  )).copyWith(fontFamily: 'OpenSans'),
              ),
            ),
            if (badge != null) ...[const SizedBox(width: 6), badge],
          ],
        ),
        subtitle: Text(
          subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: (TextStyle(
              color: _c(isNightMode ? Colors.white70 : Colors.grey.shade600, AppPalette.textB),
              fontSize: 9.5.sp,
              fontWeight: FontWeight.w500,
            )).copyWith(fontFamily: 'OpenSans'),
        ),
        trailing: Icon(
          Icons.arrow_forward_ios_rounded,
          size: 12.sp,
          color: _c(isNightMode ? Colors.white54 : Colors.grey.shade500, AppPalette.textS),
        ),
        onTap: onTap,
      ),
    );
  }


  Widget _buildVersionCard() {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 10.h),
      decoration: BoxDecoration(
        color: _c(isNightMode ? const Color(0xff1E293B) : Colors.white, AppPalette.card),
        borderRadius: BorderRadius.circular(14.r),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.035),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        children: [
          SizedBox(
            height: 18.h,
            child: Image.asset('assets/logo_blue_text.png'),
          ),
          SizedBox(height: 5.h),
          Text(
            'Version : ${widget.currentVersion}',
            style: (TextStyle(
                color: _c(isNightMode ? Colors.white70 : Colors.grey.shade700, AppPalette.textB),
                fontSize: 9.5.sp,
                fontWeight: FontWeight.w600,
              )).copyWith(fontFamily: 'RadioCanada'),
          ),

        ],
      ),
    );
  }


}
