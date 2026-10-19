import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:videoplayer/Analytics/onboarding_analytics.dart';
import 'package:videoplayer/OnboardScreen/size_config.dart';
import 'package:animate_do/animate_do.dart';

import '../NotifyListeners/LanguageProvider/language_provider.dart';
import '../NotifyListeners/LanguageProvider/profile_strings.dart';
import '../Permission/permission_page.dart';
import '../ads/ads_manager.dart';
import '../Utils/brand_backdrop.dart';
import 'onboarding_contents.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  late PageController _controller;
  int _currentPage = 0;

  /// Skip se aakhri slide par pahunche ya swipe karke — funnel me dono alag
  /// dikhne chahiye, isliye yaad rakhna padta hai.
  bool _skippedAhead = false;

  // Same palette as the splash, so the two screens read as one flow.
  static const Color _bg = Color(0xFF081740);
  static const Color _purple = Color(0xFF4E14D1);
  static const Color _purpleLight = Color(0xFF8B5CF6);
  static const Color _blue = Color(0xFF3B82F6);
  static const LinearGradient _accent = LinearGradient(
    colors: [_purple, _blue],
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
  );

  bool get _isLast => _currentPage + 1 == contents.length;

  @override
  void initState() {
    super.initState();
    _controller = PageController();

    OnboardingAnalytics.begin();
    // Pehli slide bhi funnel ka step hai — warna drop-off "slide 2 se" shuru
    // dikhta hai aur jo log slide 1 par hi nikal gaye woh ginti me hi nahi
    // aate.
    OnboardingAnalytics.stepViewed(0, contents.length);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _skip() {
    // jumpToPage se pehle, warna onPageChanged _currentPage ko aakhri slide
    // bana deta hai aur asli drop-off point kho jaata hai.
    OnboardingAnalytics.skipped(_currentPage);
    _skippedAhead = true;
    _controller.jumpToPage(contents.length - 1);
  }

  void _next() {
    if (!_isLast) {
      _controller.nextPage(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
      return;
    }
    OnboardingAnalytics.completed(skipped: _skippedAhead);
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => const PermissionPage(),
        settings: const RouteSettings(name: 'PermissionScreen'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    SizeConfig().init(context);
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String key) => ProfileStrings.t(lang, key);

    // Light status-bar icons: the default dark ones vanish on this background.
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: _bg,
        body: Stack(
          children: [
            const Positioned.fill(child: BrandBackdrop()),
            SafeArea(
              bottom: false,
              child: Column(
                children: [
                  _header(t),

                  // Pages
                  Expanded(
                    child: PageView.builder(
                      physics: const BouncingScrollPhysics(),
                      controller: _controller,
                      onPageChanged: (value) {
                        setState(() => _currentPage = value);
                        OnboardingAnalytics.stepViewed(value, contents.length);
                      },
                      itemCount: contents.length,
                      itemBuilder: (context, i) => _page(contents[i], t),
                    ),
                  ),

                  // Dots and the Next / Get Started button. Sized to its
                  // content rather than a flex share: with the ad below, a
                  // fixed fraction of the screen no longer fits them.
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: List.generate(contents.length, _dot),
                        ),
                        const SizedBox(height: 16),
                        _nextButton(t),
                      ],
                    ),
                  ),

                  // Native ad below the Next button. A banner used to sit flush
                  // under it, and Next is tapped several times in a row — the
                  // accidental-click placement AdMob acts against — so this one
                  // keeps a clear 24dp gap from the button.
                  //
                  // One ad for all the pages. It used to be keyed by page, so
                  // every swipe disposed the ad and requested a new one, and a
                  // quick swipe threw ads away before they counted as shown.
                  // The fixed height keeps the button still while the ad
                  // loads, or if none comes: a button that jumps under the
                  // finger is how accidental clicks happen.
                  if (Ads.config.adsAllowed)
                    const SafeArea(
                      top: false,
                      child: SizedBox(
                        height: 24 + 120 + 4,
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: HybridAdSlot(
                            templateType: TemplateType.small,
                            sequence: [AdKind.native],
                            padding: EdgeInsets.only(top: 24, bottom: 4),
                          ),
                        ),
                      ),
                    )
                  else
                    const SafeArea(top: false, child: SizedBox(height: 20)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(String Function(String) t) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t('onboard_all_features'),
                  style: const TextStyle(
                    fontFamily: 'Poppins',
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${_currentPage + 1} / ${contents.length}',
                  style: TextStyle(
                    fontFamily: 'Poppins',
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: Colors.white.withValues(alpha: 0.5),
                    letterSpacing: 1,
                  ),
                ),
              ],
            ),
          ),
          // Hidden on the last page, where there is nothing left to skip.
          AnimatedOpacity(
            opacity: _isLast ? 0 : 1,
            duration: const Duration(milliseconds: 200),
            child: IgnorePointer(
              ignoring: _isLast,
              child: Material(
                color: Colors.white.withValues(alpha: 0.08),
                shape: StadiumBorder(
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
                ),
                child: InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: _skip,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 8,
                    ),
                    child: Text(
                      t('onboard_skip'),
                      style: const TextStyle(
                        fontFamily: 'Poppins',
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _page(OnboardingContents content, String Function(String) t) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
      child: Column(
        children: [
          // Hero image, whole (the artwork carries its own title, so no
          // cropping), with a soft purple glow.
          FadeInDown(
            duration: const Duration(milliseconds: 600),
            child: Center(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: _purple.withValues(alpha: 0.45),
                      blurRadius: 30,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: Image.asset(content.image, height: 165),
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),

          // "Your files stay on your phone." as a compact pill.
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: const Color(0xFF22C55E).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(30),
              border: Border.all(
                color: const Color(0xFF22C55E).withValues(alpha: 0.35),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.verified_user_rounded,
                  size: 15,
                  color: Color(0xFF4ADE80),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    t('onboard_data_safe'),
                    style: const TextStyle(
                      fontFamily: 'Poppins',
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFFBBF7D0),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Feature cards.
          ...List.generate(content.list.length, (index) {
            final feature = content.list[index];
            return FadeInUp(
              duration: Duration(milliseconds: 300 + (index * 90)),
              child: Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.08),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [_purple, _purpleLight],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(feature.icon, color: Colors.white, size: 20),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            feature.title,
                            style: const TextStyle(
                              fontFamily: 'Poppins',
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            feature.description,
                            style: TextStyle(
                              fontFamily: 'Poppins',
                              fontSize: 11.5,
                              height: 1.3,
                              color: Colors.white.withValues(alpha: 0.6),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _dot(int index) {
    final active = _currentPage == index;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
      margin: const EdgeInsets.symmetric(horizontal: 3),
      height: 8,
      width: active ? 28 : 8,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        gradient: active ? _accent : null,
        color: active ? null : Colors.white.withValues(alpha: 0.25),
      ),
    );
  }

  Widget _nextButton(String Function(String) t) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: _accent,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: _purple.withValues(alpha: 0.45),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: _next,
          child: SizedBox(
            height: 54,
            width: double.infinity,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  _isLast ? t('onboard_get_started') : t('onboard_next'),
                  style: const TextStyle(
                    fontFamily: 'Poppins',
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  _isLast
                      ? Icons.check_circle_rounded
                      : Icons.arrow_forward_rounded,
                  color: Colors.white,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
