import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:videoplayer/Utils/color.dart';
import '../HexColorCode/HexColor.dart';
import '../Home/HomeBottomnavigation/home_bottomNavigation.dart';
import '../LocalMusic/AUDIOCONTROLLER/global_audio_controller.dart';
import '../NotifyListeners/LanguageProvider/language_provider.dart';
import '../NotifyListeners/LanguageProvider/profile_strings.dart';
import '../OnboardScreen/onboarding_screen.dart';
import '../VideoPLayer/4kPlayer/4k_player.dart';
import '../Billing/billing_service.dart';
import '../ads/ad_units.dart';
import '../ads/ads_manager.dart';
import '../video_intent_service.dart';
import '../features/kids/kids_home_page.dart';
import '../features/kids/kids_mode.dart';
import '../features/tv/tv_home_page.dart';
import '../features/tv/tv_mode.dart';


class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  /// One-shot entrance: glow, then the name, tagline and loader. Started a
  /// beat after the first frame — MainActivity keeps the system splash over
  /// this screen until then (plus ~250ms), so starting at once would play it
  /// unseen behind the splash.
  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  /// Loops for as long as the splash is up: pulse ring, glow drift, loader.
  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  )..repeat();

  String _version = '';

  @override
  void initState() {
    super.initState();
    unawaited(_startAdsThenContinue());
    unawaited(_loadVersion());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future<void>.delayed(const Duration(milliseconds: 350), () {
        if (mounted) _intro.forward();
      });
    });
  }

  Future<void> _loadVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted) setState(() => _version = 'v${info.version}');
    } catch (_) {}
  }

  @override
  void dispose() {
    _intro.dispose();
    _loop.dispose();
    super.dispose();
  }

  /// Consent + SDK + preload, then the App Open ad (or straight on after
  /// ~1.5s if none is ready). Every launch — "Open with", notification taps —
  /// comes through this screen, so this is the only init site.
  Future<void> _startAdsThenContinue() async {
    // Cached entitlement, loaded in main() before runApp.
    configureAds(isPremium: BillingService.instance.isPremium);
    // Android TV: known before ads are configured (no ads on TV).
    await TvMode.init();
    // Kids Mode left on: its flag must be set before any ad is requested.
    await KidsMode.instance.load();
    // Opened from a file manager or WhatsApp to play one file: straight to
    // the video, no App Open. The first ad can come when they back out.
    // Settled before init so that App Open isn't even loaded for that case.
    await VideoIntentService.launchUriSettled();
    if (!mounted) return;
    try {
      await AdsManager.init(deferAppOpen: VideoIntentService.hasPendingVideo);
    } catch (e) {
      Ads.log('Splash', 'init failed: $e');
    }
    if (!mounted) return;
    if (VideoIntentService.hasPendingVideo) {
      AppOpenManager.instance.markSplashDone();
      checkLoginStatus();
      return;
    }
    AppOpenManager.instance.show(
      fromSplash: true,
      onDone: () {
        if (mounted) checkLoginStatus();
      },
    );
  }

  Future<void> checkLoginStatus() async {
    if (!mounted) return;

    final prefs = await SharedPreferences.getInstance();
    // Historical key name — it actually means "onboarding already completed".
    // Kept as-is so existing installs don't get shown onboarding again.
    final onboardingDone = prefs.getBool('isLoggedIn') ?? false;

    if (!mounted) return;

    final navigator = Navigator.of(context);

    // Not awaited: pushReplacement's Future only completes once the pushed
    // route (Home) is later POPPED, not once it finishes pushing — Home is
    // the app's root route and is essentially never popped, so awaiting it
    // here silently stalled everything below forever, including the pending
    // video push.
    navigator.pushReplacement(
      MaterialPageRoute(
        builder: (_) => TvMode.isTv
            ? const TvHomePage()
            : KidsMode.instance.active.value
            ? const KidsHomePage()
            : onboardingDone
            ? const HomeBottomNavigation()
            : const OnboardingScreen(),
        // Naam wahi jo yahan se khul raha hai — splash apne aap ko report
        // nahi karta, woh MaterialApp ka `home:` route hai.
        settings: RouteSettings(
          name: TvMode.isTv
              ? 'TvHomeScreen'
              : KidsMode.instance.active.value
              ? 'KidsHomeScreen'
              : onboardingDone ? 'HomeScreen' : 'OnboardingScreen',
        ),
      ),
    );

    // From this point on, a proactively-pushed video (native "Open with"
    // arriving while the app is already alive) is safe to push directly —
    // see VideoIntentService._bootComplete for why that matters.
    VideoIntentService.markBootComplete();

    // If the app was launched via "Open with", open the media on top of Home so
    // pressing back returns to the app instead of an empty splash route.
    final pending = VideoIntentService.consumePendingVideo();
    if (pending == null) return;
    // The native side also proactively pushes "newVideoIntent" now — in a
    // narrow boot-timing race both this poll-based path and that push could
    // otherwise deliver the same uri and open the player twice.
    if (!VideoIntentService.claimForOpening(pending.uri)) return;

    debugPrint('OPEN WITH URI => ${pending.uri} (${pending.mimeType})');

    if (pending.isAudio) {
      // Home was just pushed above — play in the mini player there instead
      // of opening the full-screen video player.
      unawaited(
        GlobalAudioController().playExternalUri(pending.uri, title: pending.name),
      );
      return;
    }

    navigator.push(
      MaterialPageRoute(
        settings: const RouteSettings(name: 'VideoPlayerScreen'),
        builder: (_) => FullScreenVideoPlayerFixed(
          videos: const [],
          initialIndex: 0,
          // media_kit opens content:// and file:// uris directly.
          initialUrl: pending.uri,
          openedFromOtherApp: true,
        ),
      ),
    );
  }


  @override
  Widget build(BuildContext context) {
    // The Android 12+ system splash in front of this draws the same logo box
    // at the same spot on the same #081740 (res/drawable/splash_icon.xml),
    // so this screen starts as exactly that picture and builds up from it.
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    final size = MediaQuery.sizeOf(context);

    // Entrance phases, each a slice of _intro.
    final glowIn = CurvedAnimation(
        parent: _intro, curve: const Interval(0.0, 0.5, curve: Curves.easeOut));
    final textIn = CurvedAnimation(
        parent: _intro, curve: const Interval(0.35, 0.75, curve: Curves.easeOutCubic));
    final footIn = CurvedAnimation(
        parent: _intro, curve: const Interval(0.6, 1.0, curve: Curves.easeOut));

    return Scaffold(
      backgroundColor: ColorSelect.maineColor2,
      body: AnimatedBuilder(
        animation: Listenable.merge([_intro, _loop]),
        builder: (context, _) {
          final t = _loop.value;
          final drift = math.sin(t * 2 * math.pi);
          return Stack(
            fit: StackFit.expand,
            children: [
              // Soft light behind the logo, fading up from the flat
              // system-splash colour.
              Opacity(
                opacity: glowIn.value,
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment(0, -0.1),
                      radius: 1.0,
                      colors: [Color(0xFF1C2F78), _bg],
                    ),
                  ),
                ),
              ),
              // Two colour blobs drifting slowly.
              _blob(
                alignment: Alignment(0.9 + drift * 0.05, -0.75 + drift * 0.04),
                color: _purple,
                size: 320,
                opacity: 0.35 * glowIn.value,
              ),
              _blob(
                alignment: Alignment(-0.9 - drift * 0.05, 0.8 - drift * 0.04),
                color: _blue,
                size: 300,
                opacity: 0.28 * glowIn.value,
              ),

              // Logo dead centre and fully visible from the first frame —
              // exactly where and how the system splash drew it — with the
              // pulse ring and glow growing in around it.
              Center(
                child: SizedBox(
                  width: 200,
                  height: 200,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Opacity(
                        opacity: (1 - t) * 0.45 * glowIn.value,
                        child: Container(
                          width: _logoBox + 70 * t,
                          height: _logoBox + 70 * t,
                          decoration: BoxDecoration(
                            borderRadius:
                                BorderRadius.circular(_logoRadius + 20 * t),
                            border: Border.all(color: _purpleLight, width: 2),
                          ),
                        ),
                      ),
                      Container(
                        width: _logoBox,
                        height: _logoBox,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(_logoRadius),
                          boxShadow: [
                            BoxShadow(
                              color: _purple.withValues(
                                  alpha: (0.55 + 0.15 * drift) * glowIn.value),
                              blurRadius: 40,
                              spreadRadius: 2,
                            ),
                          ],
                        ),
                        child: Image.asset(
                          'assets/appblue.png',
                          width: _logoSize,
                          height: _logoSize,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Name, tagline: fade and rise in below the logo, which they
              // never push off centre.
              Positioned(
                top: size.height / 2 + 100 + 18,
                left: 16,
                right: 16,
                child: Opacity(
                      opacity: textIn.value,
                      child: Transform.translate(
                        offset: Offset(0, 16 * (1 - textIn.value)),
                        child: Column(
                          children: [
                            const Text(
                              'Vidnexa',
                              style: TextStyle(
                                fontFamily: 'Poppins',
                                fontSize: 34,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                                height: 1.1,
                                letterSpacing: 0.5,
                              ),
                            ),
                            Text(
                              'PLAYER',
                              style: TextStyle(
                                fontFamily: 'Poppins',
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: Colors.white.withValues(alpha: 0.75),
                                letterSpacing: 8,
                              ),
                            ),
                            const SizedBox(height: 14),
                            Text(
                              ProfileStrings.t(lang, 'splash_tagline'),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: 'Poppins',
                                fontSize: 12.5,
                                color: Colors.white.withValues(alpha: 0.6),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

              // Loader and version at the bottom.
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: SafeArea(
                  top: false,
                  child: Opacity(
                    opacity: footIn.value,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 36),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _loader(t),
                          const SizedBox(height: 14),
                          Text(
                            _version,
                            style: TextStyle(
                              fontFamily: 'Poppins',
                              fontSize: 11,
                              color: Colors.white.withValues(alpha: 0.4),
                              letterSpacing: 1,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// A soft, blurred colour spot for the background.
  Widget _blob({
    required Alignment alignment,
    required Color color,
    required double size,
    required double opacity,
  }) {
    return Align(
      alignment: alignment,
      child: IgnorePointer(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [
                color.withValues(alpha: opacity),
                color.withValues(alpha: 0),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Thin track with a gradient segment sweeping across it.
  Widget _loader(double t) {
    const width = 140.0;
    const segment = 56.0;
    final x = (width + segment) * t - segment;
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: Container(
        width: width,
        height: 4,
        color: Colors.white.withValues(alpha: 0.12),
        child: Stack(
          children: [
            Positioned(
              left: x,
              top: 0,
              bottom: 0,
              width: segment,
              child: const DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.all(Radius.circular(4)),
                  gradient: LinearGradient(colors: [_blue, _purpleLight]),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Must match res/drawable/splash_icon.xml (see its note on scaling).
  static const double _logoBox = 120;
  static const double _logoSize = 84;
  static const double _logoRadius = 30;
  static const Color _bg = Color(0xFF081740);
  static const Color _purple = Color(0xFF4E14D1);
  static const Color _purpleLight = Color(0xFF8B5CF6);
  static const Color _blue = Color(0xFF3B82F6);
}


class CustomUpgradeDialog extends StatelessWidget {
  final String androidAppUrl = 'https://play.google.com/store/apps/details?id=com.vidnexa.videoplayer&pcampaignid=web_share';
  final String iosAppUrl = 'https://apps.apple.com/app/idYOUR_IOS_APP_ID'; // Replace with your iOS app URL
  final String currentVersion; // Old version
  final String newVersion; // New version
  final List<String> releaseNotes; // Release notes

  const CustomUpgradeDialog({
    super.key,
    required this.currentVersion,
    required this.newVersion,
    required this.releaseNotes,
  });

  /// Opens the correct store listing.
  ///
  /// Uses [defaultTargetPlatform] instead of `Theme.of(context).platform` so it
  /// never depends on a context that may already be gone.
  Future<void> _launchStore(BuildContext context) async {
    final isIOS = defaultTargetPlatform == TargetPlatform.iOS;
    final Uri uri = Uri.parse(isIOS ? iosAppUrl : androidAppUrl);

    bool opened = false;
    try {
      AdsManager.skipNextAppOpen();
      opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      opened = false;
    }

    if (!opened && context.mounted) {
      final lang = context.read<LocaleProvider>().locale.languageCode;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ProfileStrings.t(lang, 'splash_could_not_open_store'))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String key) => ProfileStrings.t(lang, key);
    return Dialog(
      insetPadding: EdgeInsets.symmetric(horizontal: 10.sp, vertical: 20.sp),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(25.sp)),
      elevation: 12,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 420),
        padding: EdgeInsets.all(25.sp),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [ColorSelect.maineColor2,ColorSelect.maineColor2],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(25.sp),
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      HexColor('#FFFFFF'),
                      ColorSelect.maineColor2.withValues(alpha:0.9),
                    ],
                    radius: 0.55,
                    center: Alignment.center,
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Colors.white60,
                      blurRadius: 30,
                      spreadRadius: 4,
                    ),
                  ],
                ),
                padding: EdgeInsets.all(10.sp),
                child: Icon(
                  Icons.rocket_launch_outlined,
                  size: 52.sp,
                  color: ColorSelect.maineColor2,
                ),
              ),
              SizedBox(height: 10.sp),
              Text(
                t('splash_new_update_available'),
                style: TextStyle(fontFamily: 'Poppins', color: Colors.white,
                  fontSize: 16.sp,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.2,
                  shadows: [
                    Shadow(
                      color: Colors.black.withValues(alpha:0.4),
                      offset: const Offset(1, 1),
                      blurRadius: 3,
                    ),
                  ],
                ),
                textAlign: TextAlign.center,
              ),
              SizedBox(height: 10.sp),
              Center(
                child: Text(
                  t('splash_update_body')
                      .replaceAll('{new}', newVersion)
                      .replaceAll('{current}', currentVersion),
                  style: TextStyle(fontFamily: 'Poppins', color: Colors.white,
                    fontSize: 10.sp,
                    fontWeight: FontWeight.w500,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
              SizedBox(height: 5.sp),

              Center(
                child: Text(
                  t('splash_update_prompt'),
                  style: TextStyle(fontFamily: 'Poppins', color: Colors.white,
                    fontSize: 11.sp,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),

              SizedBox(height: 5.sp),
              Container(
                width: double.infinity,
                padding: EdgeInsets.all(10.sp),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha:0.1),
                  borderRadius: BorderRadius.circular(15.sp),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t('splash_whats_new').replaceAll('{version}', newVersion),
                      style: TextStyle(fontFamily: 'Poppins', color: Colors.white,
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(height: 10.sp),
                    ...releaseNotes.asMap().entries.map((entry) => Padding(
                      padding: EdgeInsets.only(bottom: 8.sp),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            "• ",
                            style: TextStyle(fontFamily: 'Poppins', color: Colors.white,
                              fontSize: 12.sp,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          Expanded(
                            child: Text(
                              entry.value,
                              style: TextStyle(fontFamily: 'Poppins', color: Colors.white.withValues(alpha:0.9),
                                fontSize: 10.sp,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    )),
                  ],
                ),
              ),
              SizedBox(height: 15.sp),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor:ColorSelect.maineColor,
                  foregroundColor: Colors.blue,
                  padding: EdgeInsets.symmetric(horizontal: 28.sp, vertical: 12.sp),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20.sp),
                    side: BorderSide(color: Colors.white, width: 1.sp),
                  ),
                ),
                icon: Icon(Icons.rocket_launch, size: 20.sp,color: Colors.white,),
                label: Text(
                  t('splash_update_now').toUpperCase(),
                  style: TextStyle(fontFamily: 'Poppins', fontSize: 14.sp,
                    fontWeight: FontWeight.w700,
                    color: Colors.white
                  ),
                ),
                onPressed: () async {
                  await _launchStore(context);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
