import 'package:videoplayer/Utils/pm_filter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:provider/provider.dart';
import '../../NotifyListeners/LanguageProvider/home_strings.dart';
import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../Utils/app_palette.dart';
import 'package:videoplayer/ads/ads_manager.dart';
import 'BannerSlider/banner_slider.dart';
import 'all_folders_screen.dart';
import 'folder_colors.dart';
import 'hidden_folders.dart';
import 'home_sections.dart';
import '../../features/cleanup/smart_cleanup_service.dart';
import '../../features/series/series_repository.dart';
import '../../features/recap/recap_widgets.dart';
import '../../features/themes/theme_backdrop.dart';

class VideoProvider with ChangeNotifier {
  static const _key = 'recently_played_videos';
  static const int _max = 20;

  List<String> _recentlyPlayed = [];

  /// Read-only view — callers used to mutate this list directly, which changed
  /// the UI but never touched storage.
  List<String> get recentlyPlayed => List.unmodifiable(_recentlyPlayed);

  Future<void> loadRecentlyPlayed() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _recentlyPlayed = prefs.getStringList(_key) ?? [];
      notifyListeners();
    } catch (_) {
      _recentlyPlayed = [];
      notifyListeners();
    }
  }

  Future<void> addToRecentlyPlayed(String assetId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      List<String> list = prefs.getStringList(_key) ?? [];

      list.remove(assetId);
      list.insert(0, assetId);

      if (list.length > _max) list = list.sublist(0, _max);

      await prefs.setStringList(_key, list);
      _recentlyPlayed = list;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> removeFromRecentlyPlayed(String assetId) async {
    // Update in memory first so the UI reacts immediately…
    if (!_recentlyPlayed.remove(assetId)) return;
    notifyListeners();

    // …then persist. Without this the entry came back after a restart.
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_key, _recentlyPlayed);
    } catch (_) {
      // Non-fatal; the in-memory list is still correct for this session.
    }
  }

  /// Alias kept for existing call sites.
  Future<void> removeRecentlyPlayed(String id) =>
      removeFromRecentlyPlayed(id);

  Future<void> removeRecentAt(int index) async {
    if (index < 0 || index >= _recentlyPlayed.length) return;
    await removeFromRecentlyPlayed(_recentlyPlayed[index]);
  }

  Future<void> clearRecentlyPlayed() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_key);
      _recentlyPlayed = [];
      notifyListeners();
    } catch (_) {}
  }
}

class DemoHomeScreen extends StatefulWidget {
  const DemoHomeScreen({super.key});

  @override
  State<DemoHomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<DemoHomeScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  List<AssetPathEntity> _albums = [];

  bool _isLoading = true;
  bool _hasPermission = false;

  late AnimationController _controller;
  late Animation<double> _fadeAnimation;

  final GlobalKey<HomeStatusRowState> _statusRowKey = GlobalKey();

  /// Keeps the two feed natives across reloads. Pull-to-refresh and coming
  /// back from All Folders flip `_isLoading`, which unmounts both slots; each
  /// remount used to throw its ad away and request a new one.
  final FeedAdController _homeAds = FeedAdController();

  /// Folders for the Folders list: everything except what the user hid.
  List<AssetPathEntity> get _visibleAlbums =>
      _albums.where((a) => !HiddenFolders.isHidden(a.id)).toList();

  void _onHiddenChanged() {
    if (mounted) setState(() {});
  }

  /// The device-wide video album (All Videos).
  AssetPathEntity? get _allVideosAlbum {
    for (final album in _albums) {
      if (album.isAll) return album;
    }
    return _albums.isEmpty ? null : _albums.first;
  }

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);
    HiddenFolders.ids.addListener(_onHiddenChanged);
    HiddenFolders.load();
    FolderColors.load();
    HomeFolderView.load();

    _controller = AnimationController(
      duration: const Duration(milliseconds: 800),
      vsync: this,
    );
    _fadeAnimation = CurvedAnimation(parent: _controller, curve: Curves.easeIn);
    _requestPermissionAndLoadAlbums();
  }

  /// Re-checks access on resume **without** re-prompting.
  ///
  /// `requestPermissionExtend()` shows the system dialog; calling it on every
  /// resume nagged the user repeatedly. `getPermissionState` only reads the
  /// current state.
  Future<void> _checkPermissionStatus() async {
    try {
      final ps = await PhotoManager.getPermissionState(
        requestOption: const PermissionRequestOption(
          androidPermission: AndroidPermission(
            type: RequestType.video,
            mediaLocation: false,
          ),
        ),
      );
      if (!mounted) return;
      // `hasAccess` is true for Android 14 "Selected photos" too, where
      // `isAuth` is false — treating that as denied left users stuck on the
      // "Permissions Required" card forever.
      if (ps.hasAccess && !_hasPermission) {
        await _requestPermissionAndLoadAlbums();
      }
    } catch (e) {
      debugPrint('Permission re-check failed: $e');
    }
  }

  Future<void> _requestPermissionAndLoadAlbums() async {
    if (!mounted) return;
    setState(() => _isLoading = true);

    try {
      final PermissionState ps = await PhotoManager.requestPermissionExtend();
      if (!mounted) return;

      if (!ps.hasAccess) {
        setState(() {
          _hasPermission = false;
          _isLoading = false;
        });
        return;
      }

      final albums = await PhotoManager.getAssetPathList(
        type: RequestType.video,
        filterOption: await PmFilter.option(),
      );
      if (!mounted) return;

      setState(() {
        _hasPermission = true;
        _albums = albums;
        _isLoading = false;
      });
      _controller.forward();
    } catch (e) {
      debugPrint('Loading albums failed: $e');
      if (!mounted) return;
      setState(() => _isLoading = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    HiddenFolders.ids.removeListener(_onHiddenChanged);
    _controller.dispose();
    _homeAds.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkPermissionStatus();
    }
  }

  Widget _buildPermissionCard(String lang) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(16.sp),
        child: Card(
          elevation: 4,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          child: Padding(
            padding: EdgeInsets.all(16.sp),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.lock_outline, color: Colors.red, size: 48.sp),
                SizedBox(height: 16.sp),
                Text(
                  HomeStrings.t(lang, 'home_permission_required_title'),
                  style: (TextStyle(
                      fontSize: 18.sp,
                      fontWeight: FontWeight.bold,
                      color: AppPalette.textH,
                    )).copyWith(fontFamily: 'Poppins'),
                ),
                SizedBox(height: 8.sp),
                Text(
                  HomeStrings.t(lang, 'home_permission_required_desc'),
                  style: (TextStyle(
                      fontSize: 14.sp,
                      color: AppPalette.textS,
                    )).copyWith(fontFamily: 'Poppins'),
                  textAlign: TextAlign.center,
                ),
                SizedBox(height: 16.sp),

                SizedBox(height: 16.sp),
                ElevatedButton(
                  onPressed: () async {
                    AdsManager.skipNextAppOpen();
                    await PhotoManager.openSetting();
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.blue,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(
                    HomeStrings.t(lang, 'home_allow_permissions'),
                    style: (TextStyle(
                        fontSize: 16.sp,
                        fontWeight: FontWeight.w600,
                      )).copyWith(fontFamily: 'Poppins'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    AppPalette.sync(context);
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    return Scaffold(
      // Transparent with a new app theme: the shell paints its gradient and
      // background animation behind Home.
      backgroundColor: ThemeBackdrop.pageColor,
      body: RefreshIndicator(
        onRefresh: () async {
          // Pull-to-refresh now also rescans the device for new folders —
          // previously it only re-read the recently-played list.
          await Future.wait([
            Provider.of<VideoProvider>(context, listen: false)
                .loadRecentlyPlayed(),
            _requestPermissionAndLoadAlbums(),
            _statusRowKey.currentState?.reload() ?? Future<void>.value(),
            SmartCleanupService.instance.scan(force: true),
            SeriesRepository.instance.load(force: true),
          ]);
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: Column(
            children: [
              SizedBox(height: 10.sp),
              const BannerSlider(),

              _isLoading
                  ? const SizedBox()
                  : !_hasPermission
                  ? _buildPermissionCard(lang)
                  : FadeTransition(
                    opacity: _fadeAnimation,
                    // Removed a nested SingleChildScrollView — this Column is
                    // already inside a scroll view.
                    child: Column(
                        children: [

                          HomeStatusRow(key: _statusRowKey),

                          // Monthly Recap, days 1–7 of the month.
                          const RecapHomeCard(),

                          // Native ad, styled as one more card in the feed.
                          HybridAdSlot(
                            controller: _homeAds,
                            slotKey: 'top',
                            templateType: TemplateType.small,
                            sequence: const [AdKind.native],
                            padding: const EdgeInsets.fromLTRB(14, 16, 14, 0),
                          ),

                          const ContinueWatchingSection(),

                          HomeMediaGrid(allVideos: _allVideosAlbum),

                          const HomePremiumCard(),

                          HomeFolderChips(
                            albums: _visibleAlbums,
                            onSeeAll: () async {
                              await Navigator.push(
                                context,
                                MaterialPageRoute(
                                  settings: const RouteSettings(
                                      name: 'AllFoldersScreen'),
                                  builder: (_) => const AllFoldersScreen(),
                                ),
                              );
                              // A folder may have been deleted there.
                              if (mounted) _requestPermissionAndLoadAlbums();
                            },
                          ),

                          // Second native ad, between Folders and Smart tools.
                          HybridAdSlot(
                            controller: _homeAds,
                            slotKey: 'tools',
                            templateType: TemplateType.small,
                            sequence: const [AdKind.native],
                            padding: const EdgeInsets.fromLTRB(14, 16, 14, 0),
                          ),

                          // Smart Cleanup's card is gone from here: it is now the
                          // "Clean Up" square in the Media line. Smart tools
                          // appear once, with all six tools.
                          const HomeToolsGrid(),

                          const SizedBox(height: 16),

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
