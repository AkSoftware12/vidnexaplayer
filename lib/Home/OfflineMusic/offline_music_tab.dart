import 'dart:io';
import 'package:audio_service/audio_service.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:on_audio_query_forked/on_audio_query.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:videoplayer/Analytics/screen_analytics.dart';

import 'package:videoplayer/Utils/app_palette.dart';
import '../../DirectoryFolder/file_browser/audio_folders_view.dart';
import '../../LocalMusic/AUDIOCONTROLLER/global_audio_controller.dart';
import '../../LocalMusic/AudioServiceInit/audio_service_init.dart';
import '../../LocalMusic/FullScreenPlayer/full_player_screen.dart';
import '../../LocalMusic/MusicLibrary/music_library_store.dart';
import '../../LocalMusic/MusicUi/music_ui.dart';
import '../../LocalMusic/MusicUi/song_collection_page.dart';
import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../NotifyListeners/LanguageProvider/music_strings.dart';

import 'OfflineSongs/presentation/pages/home/views/albums_view.dart';
import 'OfflineSongs/presentation/pages/home/views/artists_view.dart';
import 'OfflineSongs/presentation/pages/home/views/genres_view.dart';
import 'OfflineSongs/presentation/pages/home/views/songs_view.dart';
import 'package:videoplayer/ads/ads_manager.dart';
import '../../NotifyListeners/LanguageProvider/feature_strings.dart';
import '../../features/ringtone/ringtone_cutter_page.dart';
import '../../features/ringtone/ringtone_saved_page.dart';

class OfflineMusicTabScreen extends StatefulWidget {
  const OfflineMusicTabScreen({super.key});

  @override
  State<OfflineMusicTabScreen> createState() => _OfflineMusicTabScreenState();
}

class _OfflineMusicTabScreenState extends State<OfflineMusicTabScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late PageController _pageController;
  int _selectedIndex = 0;

  /// Saare tab ek hi route par hain — Firebase ko naam yahan se jaata hai,
  /// warna Songs/Artists/Albums/Folders/Genres ek hi screen me chhup jaate.
  static const List<String> _tabScreenNames = <String>[
    'OfflineMusicScreen_Songs',
    'OfflineMusicScreen_Artists',
    'OfflineMusicScreen_Albums',
    'OfflineMusicScreen_Folders',
    'OfflineMusicScreen_Genres',
  ];

  static const List<String> _tabTitleKeys = <String>[
    'music_tab_songs',
    'music_tab_artists',
    'music_tab_albums',
    'music_tab_folders',
    'music_tab_genres',
  ];

  void _reportTab(int index) {
    if (index < 0 || index >= _tabScreenNames.length) return;
    ScreenAnalytics.instance.setScreen(_tabScreenNames[index]);
  }

  /// ✅ cache to prevent flicker when coming back to this screen
  static bool? _lastKnownGranted;

  /// ✅ when false => permission status is still being checked (NO card)
  bool _permissionChecked = false;

  bool _hasPermissions = false;
  bool _isPermanentlyDenied = false;

  final _store = MusicLibraryStore.instance;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: 0);
    WidgetsBinding.instance.addObserver(this);

    // Landing tab bhi report ho, sirf badle hue tab nahi.
    _reportTab(_selectedIndex);

    // ✅ instant UI based on last known status (prevents flash)
    if (_lastKnownGranted != null) {
      _hasPermissions = _lastKnownGranted!;
    }
    if (_hasPermissions) _store.ensureSongs();
    _store.ensurePrefs();

    // ✅ silent re-check in background
    _checkPermissionStatusOnly();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed) {
      _checkPermissionStatusOnly();
    }
  }

  Future<int> _getAndroidSdkInt() async {
    final info = DeviceInfoPlugin();
    final android = await info.androidInfo;
    return android.version.sdkInt;
  }

  Future<PermissionStatus> _currentPermissionStatus() async {
    if (Platform.isAndroid) {
      final sdkInt = await _getAndroidSdkInt();
      if (sdkInt >= 33) {
        return Permission.audio.status; // READ_MEDIA_AUDIO
      } else {
        return Permission.storage.status; // READ_EXTERNAL_STORAGE
      }
    } else if (Platform.isIOS) {
      return Permission.mediaLibrary.status;
    }
    return PermissionStatus.granted;
  }

  Future<PermissionStatus> _requestPermission() async {
    if (Platform.isAndroid) {
      final sdkInt = await _getAndroidSdkInt();
      if (sdkInt >= 33) {
        return Permission.audio.request();
      } else {
        return Permission.storage.request();
      }
    } else if (Platform.isIOS) {
      return Permission.mediaLibrary.request();
    }
    return PermissionStatus.granted;
  }

  /// A grant that arrives while this screen is open (dialog, or the user
  /// coming back from Settings) rescans: a scan made without the permission
  /// came back empty and would otherwise stay cached.
  void _applyGrant(bool granted) {
    final wasGranted = _hasPermissions;
    if (granted) _store.ensureSongs(force: !wasGranted);
  }

  /// ✅ no dialog, only check status (silent)
  Future<void> _checkPermissionStatusOnly() async {
    bool granted = false;
    bool permanentDenied = false;

    try {
      final status = await _currentPermissionStatus();
      granted = status.isGranted;
      permanentDenied = status.isPermanentlyDenied;
    } catch (_) {
      // keep existing state if something fails
      granted = _hasPermissions;
      permanentDenied = false;
    }

    if (!mounted) return;

    _applyGrant(granted);
    setState(() {
      _hasPermissions = granted;
      _isPermanentlyDenied = permanentDenied;
      _permissionChecked = true;
    });

    _lastKnownGranted = granted;
  }

  Future<void> _handlePermissionButton() async {
    final status = await _requestPermission();
    if (!mounted) return;

    _applyGrant(status.isGranted);
    setState(() {
      _hasPermissions = status.isGranted;
      _isPermanentlyDenied = status.isPermanentlyDenied;
      _permissionChecked = true;
    });

    _lastKnownGranted = status.isGranted;
  }

  void _onItemTapped(int index) {
    setState(() => _selectedIndex = index);
    _pageController.jumpToPage(index);
  }

  @override
  Widget build(BuildContext context) {
    AppPalette.sync(context);
    final lang = context.watch<LocaleProvider>().locale.languageCode;

    return Scaffold(
      backgroundColor: MusicColors.background,
      body: Stack(
        children: [
          const Positioned.fill(child: MusicBackdrop()),
          ScrollConfiguration(
            behavior: const ConstantScrollBehavior(),
            child: _hasPermissions
                ? _buildLibrary(lang)
                : (!_permissionChecked)
                    ? const SizedBox() // ✅ NO permission card flash
                    : _buildPermissionDeniedCard(lang),
          ),
        ],
      ),
    );
  }

  Widget _buildLibrary(String lang) {
    return NestedScrollView(
      headerSliverBuilder: (context, _) => [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
            child: Column(
              children: [
                const _ListeningHero(),
                const SizedBox(height: 14),
                _buildQuickTiles(lang),
              ],
            ),
          ),
        ),
        SliverPersistentHeader(
          pinned: true,
          delegate: _PinnedHeader(
            height: 56,
            child: _buildChips(lang),
          ),
        ),
      ],
      body: _buildTabsPageView(),
    );
  }

  Widget _buildQuickTiles(String lang) {
    Widget tile(SongCollection c) => Expanded(
          child: _QuickTile(
            collection: c,
            label: MusicStrings.t(lang, c.titleKey),
          ),
        );

    return Column(
      children: [
        Row(children: [
          tile(SongCollection.favourites),
          const SizedBox(width: 10),
          tile(SongCollection.mostPlayed),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          tile(SongCollection.recentlyAdded),
          const SizedBox(width: 10),
          tile(SongCollection.whatsapp),
        ]),
        const SizedBox(height: 10),
        // Tools: the ringtone cutter and the ringtones made with it.
        Row(children: [
          Expanded(
            child: _ToolButton(
              icon: Icons.content_cut_rounded,
              label: FeatureStrings.t(lang, 'rt_tools_cutter'),
              onTap: () => pickAndOpenRingtoneCutter(context),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _ToolButton(
              icon: Icons.library_music_outlined,
              label: FeatureStrings.t(lang, 'rt_tools_mine'),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  settings: const RouteSettings(name: 'MyRingtonesScreen'),
                  builder: (_) => const MyRingtonesPage(),
                ),
              ),
            ),
          ),
        ]),
      ],
    );
  }

  Widget _buildChips(String lang) {
    return ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      itemCount: _tabTitleKeys.length,
      separatorBuilder: (_, __) => const SizedBox(width: 8),
      itemBuilder: (context, index) {
        final selected = index == _selectedIndex;
        return Material(
          color: selected ? MusicColors.ink : MusicColors.card,
          shape: StadiumBorder(
            side: selected ? BorderSide.none : BorderSide(color: MusicColors.border),
          ),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: () => _onItemTapped(index),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Center(
                child: Text(
                  MusicStrings.t(lang, _tabTitleKeys[index]),
                  style: TextStyle(
                    fontFamily: 'Poppins',
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: selected ? MusicColors.background : MusicColors.ink,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTabsPageView() {
    final lang = context.read<LocaleProvider>().locale.languageCode;
    return PageView(
      controller: _pageController,
      // Tap bhi yahi se guzarta hai (_onItemTapped jumpToPage karta hai),
      // isliye swipe aur tap dono ek hi jagah se report hote hain.
      onPageChanged: (index) {
        setState(() => _selectedIndex = index);
        _reportTab(index);
      },
      children: [
        const SongsView(),
        ArtistsView(
          color: Colors.transparent,
          colortext: MusicColors.ink,
        ),
        AlbumsView(
          color: Colors.transparent,
          colortext: MusicColors.ink,
        ),
        AudioFoldersView(
          accent: MusicColors.pink,
          emptyLabel: MusicStrings.t(lang, 'music_nothing_found'),
          permissionLabel: MusicStrings.t(lang, 'music_permission_required_desc'),
          grantLabel: MusicStrings.t(lang, 'music_open_settings'),
          itemsSuffix: MusicStrings.t(lang, 'music_songs_count_suffix'),
        ),
        GenresView(
          color: Colors.transparent,
          colortext: MusicColors.ink,
        ),
      ],
    );
  }

  Widget _buildPermissionDeniedCard(String lang) {
    final permanent = _isPermanentlyDenied;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: MusicColors.card,
            borderRadius: BorderRadius.circular(24),
            boxShadow: MusicColors.cardShadow,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const VinylDisc(size: 96, playing: false, showLabelText: false),
              const SizedBox(height: 18),
              Text(
                MusicStrings.t(lang, 'music_permission_required_title'),
                style: TextStyle(
                  fontFamily: 'Poppins',
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: MusicColors.ink,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                MusicStrings.t(lang, 'music_permission_required_desc'),
                style: TextStyle(fontFamily: 'Poppins', fontSize: 12.5, color: MusicColors.muted),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 18),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: MusicGradients.play,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: TextButton(
                  onPressed: permanent
                      ? () {
                          AdsManager.skipNextAppOpen();
                          openAppSettings();
                        }
                      : _handlePermissionButton,
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                  ),
                  child: Text(
                    MusicStrings.t(
                        lang, permanent ? 'music_open_settings' : 'music_allow_permission'),
                    style: const TextStyle(
                      fontFamily: 'Poppins',
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pageController.dispose();
    super.dispose();
  }
}

/// Keeps the Songs / Artists / … chips on screen while the lists scroll.
/// A compact tool row button in the Music tab (Ringtone cutter, My ringtones).
class _ToolButton extends StatelessWidget {
  const _ToolButton({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: MusicColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: MusicColors.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(
            children: [
              Icon(icon, color: MusicColors.ink, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Poppins',
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: MusicColors.ink,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PinnedHeader extends SliverPersistentHeaderDelegate {
  _PinnedHeader({required this.height, required this.child});

  final double height;
  final Widget child;

  @override
  double get minExtent => height;
  @override
  double get maxExtent => height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    // Opaque once content scrolls under it; see-through to the glows before.
    return ColoredBox(
      color: shrinkOffset > 0 || overlapsContent
          ? MusicColors.background
          : Colors.transparent,
      child: child,
    );
  }

  @override
  bool shouldRebuild(covariant _PinnedHeader old) => true;
}

class _QuickTile extends StatelessWidget {
  const _QuickTile({required this.collection, required this.label});

  final SongCollection collection;
  final String label;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: MusicColors.cardShadow,
      ),
      child: Material(
        color: MusicColors.card,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              settings: RouteSettings(name: 'MusicCollection_${collection.name}'),
              builder: (_) => SongCollectionPage(collection: collection),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    gradient: collection.gradient,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(collection.icon, color: Colors.white, size: 18),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Poppins',
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: MusicColors.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Continue listening" card for the song in the player, or a "Shuffle all"
/// card when nothing has been played yet.
class _ListeningHero extends StatelessWidget {
  const _ListeningHero();

  @override
  Widget build(BuildContext context) {
    final audio = GlobalAudioController();
    if (!AudioServiceInit.isReady) return const _ShuffleAllHero();

    return ValueListenableBuilder<bool>(
      valueListenable: audio.hasPlayedOnce,
      builder: (context, played, _) {
        if (!played) return const _ShuffleAllHero();
        return StreamBuilder<MediaItem?>(
          stream: audio.handler.mediaItem,
          builder: (context, snap) {
            final item = snap.data;
            if (item == null) return const _ShuffleAllHero();
            return _ContinueHero(item: item);
          },
        );
      },
    );
  }
}

class _HeroShell extends StatelessWidget {
  const _HeroShell({
    required this.caption,
    required this.title,
    required this.subtitle,
    required this.playing,
    required this.onButton,
    required this.onTap,
    this.songId,
    this.progress,
  });

  final String caption;
  final String title;
  final Widget subtitle;
  final bool playing;
  final VoidCallback onButton;
  final VoidCallback onTap;
  final int? songId;
  final Widget? progress;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 156,
      decoration: BoxDecoration(
        gradient: MusicGradients.hero,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: MusicColors.pink.withValues(alpha: 0.28),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            child: Stack(
              children: [
                Positioned(
                  right: -44,
                  top: 6,
                  child: VinylDisc(
                    size: 150,
                    playing: playing,
                    songId: songId,
                    showLabelText: false,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 16, 118, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const MusicBarsMark(color: Colors.white),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              caption,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: 'Poppins',
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.8,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Poppins',
                          color: Colors.white,
                          fontSize: 17,
                          height: 1.2,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      subtitle,
                      const Spacer(),
                      Row(
                        children: [
                          Material(
                            color: Colors.white,
                            shape: const CircleBorder(),
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: onButton,
                              child: SizedBox(
                                width: 40,
                                height: 40,
                                child: Icon(
                                  playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                  color: const Color(0xFF14142B),
                                  size: 22,
                                ),
                              ),
                            ),
                          ),
                          if (progress != null) ...[
                            const SizedBox(width: 12),
                            Expanded(child: progress!),
                          ],
                        ],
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
  }
}

class _ContinueHero extends StatelessWidget {
  const _ContinueHero({required this.item});

  final MediaItem item;

  void _openPlayer(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(
        settings: const RouteSettings(name: 'MusicFullPlayerScreen'),
        builder: (_) => const FullPlayerScreen(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    final audio = GlobalAudioController();
    final artist =
        MusicFormat.artist(item.artist, MusicStrings.t(lang, 'music_unknown_artist'));

    return StreamBuilder<PlayerState>(
      stream: audio.player.playerStateStream,
      builder: (context, stateSnap) {
        final playing = stateSnap.data?.playing ?? audio.player.playing;
        return StreamBuilder<Duration>(
          stream: audio.player.positionStream,
          builder: (context, posSnap) {
            final pos = posSnap.data ?? Duration.zero;
            final dur = audio.player.duration ?? item.duration ?? Duration.zero;
            final frac = dur.inMilliseconds <= 0
                ? 0.0
                : (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0);

            return _HeroShell(
              caption: MusicStrings.t(lang, 'music_continue_listening'),
              title: item.title,
              songId: int.tryParse(item.id),
              playing: playing,
              onTap: () => _openPlayer(context),
              onButton: () => playing ? audio.pause() : audio.play(),
              subtitle: Text(
                '$artist · ${MusicFormat.duration(pos)} / ${MusicFormat.duration(dur)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Poppins',
                  color: Colors.white.withValues(alpha: 0.85),
                  fontSize: 11,
                ),
              ),
              progress: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: frac,
                  minHeight: 4,
                  color: Colors.white,
                  backgroundColor: Colors.white.withValues(alpha: 0.3),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _ShuffleAllHero extends StatelessWidget {
  const _ShuffleAllHero();

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    final store = MusicLibraryStore.instance;

    return ValueListenableBuilder<List<SongModel>?>(
      valueListenable: store.songs,
      builder: (context, songs, _) {
        final count = songs?.length ?? 0;
        void shuffle() {
          if (songs == null || songs.isEmpty || !AudioServiceInit.isReady) return;
          GlobalAudioController().playSongs(
            List<SongModel>.from(songs)..shuffle(),
            0,
            source: MusicStrings.t(lang, 'music_all_songs'),
          );
        }

        return _HeroShell(
          caption: MusicStrings.t(lang, 'music_start_listening'),
          title: MusicStrings.t(lang, 'music_shuffle_all'),
          playing: false,
          onTap: shuffle,
          onButton: shuffle,
          subtitle: Text(
            '$count ${MusicStrings.t(lang, 'music_songs_count_suffix')}',
            style: TextStyle(
              fontFamily: 'Poppins',
              color: Colors.white.withValues(alpha: 0.85),
              fontSize: 11,
            ),
          ),
        );
      },
    );
  }
}

class ConstantScrollBehavior extends ScrollBehavior {
  const ConstantScrollBehavior();

  @override
  Widget buildScrollbar(BuildContext context, Widget child, ScrollableDetails details) => child;

  @override
  Widget buildOverscrollIndicator(BuildContext context, Widget child, ScrollableDetails details) => child;

  @override
  TargetPlatform getPlatform(BuildContext context) => TargetPlatform.android;

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
}
