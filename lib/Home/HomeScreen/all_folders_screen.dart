import 'package:videoplayer/Utils/pm_filter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:provider/provider.dart';

import '../../DirectoryFolder/media_store/media_store.dart';
import '../../NotifyListeners/LanguageProvider/home_strings.dart';
import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../Utils/app_palette.dart';
import '../../VideoPLayer/VideoList/video_list.dart';
import '../../ads/ads_manager.dart';
import 'BottomsheetHomeScreen/bottomsheet_menu_button.dart';
import 'folder_style.dart';
import 'folder_colors.dart';
import 'hidden_folders.dart';

/// Every video folder on its own screen — where Home's Folders "See all"
/// goes. Each folder shows its real video count, size and last change, in a
/// list or a grid, with the folder menu and feed ads.
///
/// Loads the folders itself, so a delete from the folder menu can refresh
/// the list, and lists hidden folders in their own section at the end.
class AllFoldersScreen extends StatefulWidget {
  const AllFoldersScreen({super.key});

  @override
  State<AllFoldersScreen> createState() => _AllFoldersScreenState();
}

/// What the list shows about one folder, once it has been worked out.
class _FolderInfo {
  const _FolderInfo({
    required this.count,
    required this.bytes,
    required this.path,
    required this.modified,
  });

  final int count;
  final int bytes;

  /// Relative path such as `DCIM/Camera/`, or empty when unknown.
  final String path;
  final DateTime? modified;
}

class _AllFoldersScreenState extends State<AllFoldersScreen> {
  final FeedAdController _feedAds = FeedAdController();
  final Map<String, _FolderInfo> _info = {};
  List<AssetPathEntity> _albums = const [];
  bool _loaded = false;
  bool _grid = false;

  List<AssetPathEntity> get _visible =>
      _albums.where((a) => !HiddenFolders.isHidden(a.id)).toList();
  List<AssetPathEntity> get _hidden =>
      _albums.where((a) => HiddenFolders.isHidden(a.id)).toList();

  @override
  void initState() {
    super.initState();
    HiddenFolders.ids.addListener(_onHiddenChanged);
    FolderColors.colors.addListener(_onHiddenChanged);
    HomeFolderView.colorful.addListener(_onHiddenChanged);
    HomeFolderView.load();
    FolderColors.load();
    _reload();
  }

  @override
  void dispose() {
    HiddenFolders.ids.removeListener(_onHiddenChanged);
    FolderColors.colors.removeListener(_onHiddenChanged);
    HomeFolderView.colorful.removeListener(_onHiddenChanged);
    _feedAds.dispose();
    super.dispose();
  }

  void _onHiddenChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _reload() async {
    await HiddenFolders.load();
    final List<AssetPathEntity> albums;
    try {
      albums = await PhotoManager.getAssetPathList(type: RequestType.video, filterOption: await PmFilter.option());
    } catch (_) {
      if (mounted) setState(() => _loaded = true);
      return;
    }
    if (!mounted) return;
    setState(() {
      _albums = albums;
      _loaded = true;
      _info.clear();
    });
    await _loadInfo(refresh: true);
  }

  /// Size and date per folder, from the video index MediaStore already
  /// keeps: one query for every video, summed by folder path. Each album's
  /// path comes from its first video.
  Future<void> _loadInfo({bool refresh = false}) async {
    final List<MediaFile> videos;
    try {
      videos = await MediaStoreRepo.instance
          .files(MediaKind.video, refresh: refresh);
    } catch (_) {
      return;
    }
    final bytesByPath = <String, int>{};
    final newestByPath = <String, DateTime>{};
    for (final v in videos) {
      bytesByPath[v.path] = (bytesByPath[v.path] ?? 0) + v.size;
      final seen = newestByPath[v.path];
      if (seen == null || v.modified.isAfter(seen)) {
        newestByPath[v.path] = v.modified;
      }
    }
    final totalBytes = bytesByPath.values.fold<int>(0, (a, b) => a + b);

    for (final album in _albums) {
      final count = await album.assetCountAsync;
      if (album.isAll) {
        _info[album.id] = _FolderInfo(
          count: count,
          bytes: totalBytes,
          path: '',
          modified: album.lastModified,
        );
      } else {
        final first = await album.getAssetListRange(start: 0, end: 1);
        final path = first.isEmpty ? '' : (first.first.relativePath ?? '');
        _info[album.id] = _FolderInfo(
          count: count,
          bytes: bytesByPath[path] ?? 0,
          path: path,
          modified: newestByPath[path] ?? album.lastModified,
        );
      }
      if (mounted) setState(() {});
    }
  }

  void _open(AssetPathEntity album) {
    InterstitialManager.instance.showIfEligible(
      onDone: () => Navigator.push(
        context,
        MaterialPageRoute(
          settings: const RouteSettings(name: 'VideoFolderScreen'),
          builder: (_) =>
              VideoFolderScreen(folderName: album.name, videos: album),
        ),
      ),
    );
  }

  void _menu(AssetPathEntity album, String name) {
    final info = _info[album.id];
    FolderBottomSheet.show(
      context,
      folderName: name,
      videos: album,
      formattedSize: info == null ? '—' : _bytes(info.bytes),
      location: info == null || info.path.isEmpty
          ? '—'
          : '/storage/emulated/0/${info.path}',
      date: info?.modified == null ? '—' : _date(info!.modified!),
      onChanged: _reload,
    );
  }

  @override
  Widget build(BuildContext context) {
    AppPalette.sync(context);
    final lang = context.watch<LocaleProvider>().locale.languageCode;

    return Scaffold(
      backgroundColor: AppPalette.surface,
      appBar: AppBar(
        backgroundColor: AppPalette.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        iconTheme: IconThemeData(color: AppPalette.textH),
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              HomeStrings.t(lang, 'home_all_folders'),
              style: TextStyle(
                fontFamily: 'Poppins',
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppPalette.textH,
              ),
            ),
            Text(
              '${_visible.length} ${HomeStrings.t(lang, 'home_folders').toLowerCase()}',
              style: TextStyle(
                fontFamily: 'Poppins',
                fontSize: 12,
                color: AppPalette.textS,
              ),
            ),
          ],
        ),
        actions: [
          Container(
            margin: const EdgeInsets.only(right: 12),
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: AppPalette.card,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppPalette.border),
            ),
            child: Row(
              children: [
                _ViewToggle(
                  icon: Icons.view_list_rounded,
                  active: !_grid,
                  onTap: () => setState(() => _grid = false),
                ),
                _ViewToggle(
                  icon: Icons.grid_view_rounded,
                  active: _grid,
                  onTap: () => setState(() => _grid = true),
                ),
              ],
            ),
          ),
        ],
      ),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : _albums.isEmpty
              ? Center(
                  child: Text(
                    HomeStrings.t(lang, 'home_no_albums_found'),
                    style: TextStyle(
                      fontFamily: 'Poppins',
                      fontSize: 13,
                      color: AppPalette.textS,
                    ),
                  ),
                )
              : CustomScrollView(
                  slivers: [
                    _grid ? _gridSliver(_visible, lang) : _listSliver(lang),
                    if (_hidden.isNotEmpty) ...[
                      SliverToBoxAdapter(child: _hiddenHeader(lang)),
                      _grid
                          ? _gridSliver(_hidden, lang)
                          : _plainListSliver(_hidden, lang),
                    ],
                    const SliverToBoxAdapter(child: SizedBox(height: 16)),
                  ],
                ),
      bottomNavigationBar: const SafeArea(child: BottomBannerBar()),
    );
  }

  Widget _card(AssetPathEntity album, String lang) => _FolderCard(
        album: album,
        info: _info[album.id],
        lang: lang,
        onTap: () => _open(album),
        onMenu: (name) => _menu(album, name),
      );

  /// Visible folders, with feed ads between them.
  Widget _listSliver(String lang) {
    final albums = _visible;
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 0),
      sliver: SliverList.builder(
        itemCount: FeedAds.itemCount(albums.length),
        itemBuilder: (_, i) {
          if (FeedAds.isAd(i)) {
            return HybridAdSlot(
              controller: _feedAds,
              slotKey: i,
              templateType: TemplateType.small,
              padding: const EdgeInsets.symmetric(vertical: 6),
            );
          }
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: _card(albums[FeedAds.contentIndex(i)], lang),
          );
        },
      ),
    );
  }

  Widget _plainListSliver(List<AssetPathEntity> albums, String lang) {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      sliver: SliverList.builder(
        itemCount: albums.length,
        itemBuilder: (_, i) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Opacity(opacity: 0.7, child: _card(albums[i], lang)),
        ),
      ),
    );
  }

  Widget _gridSliver(List<AssetPathEntity> albums, String lang) {
    final hidden = albums.isNotEmpty && HiddenFolders.isHidden(albums.first.id);
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 0),
      sliver: SliverGrid.builder(
        itemCount: albums.length,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 14,
          crossAxisSpacing: 12,
          mainAxisExtent: 150,
        ),
        itemBuilder: (_, i) {
          final album = albums[i];
          final card = _FolderGridCard(
            album: album,
            info: _info[album.id],
            lang: lang,
            onTap: () => _open(album),
            onMenu: (name) => _menu(album, name),
          );
          return hidden ? Opacity(opacity: 0.7, child: card) : card;
        },
      ),
    );
  }

  Widget _hiddenHeader(String lang) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 6),
      child: Row(
        children: [
          Icon(Icons.visibility_off_rounded, size: 18, color: AppPalette.textS),
          const SizedBox(width: 8),
          Text(
            '${HomeStrings.t(lang, 'home_hidden_folders')} (${_hidden.length})',
            style: TextStyle(
              fontFamily: 'Poppins',
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AppPalette.textS,
            ),
          ),
        ],
      ),
    );
  }
}

String _displayName(AssetPathEntity album, String lang) =>
    album.name.trim().isEmpty
    ? HomeStrings.t(lang, 'home_sd_card')
    : album.name;

FolderStyle _styleOf(AssetPathEntity album) => FolderColors.styleOf(album);

/// "57 videos · 1.2 GB" — the size once it is known.
String _summary(_FolderInfo? info, String lang) {
  if (info == null) return '';
  final count = HomeStrings.t(
    lang,
    info.count == 1 ? 'home_videos_count_one' : 'home_videos_count',
  ).replaceAll('{n}', '${info.count}');
  return info.bytes > 0 ? '$count · ${_bytes(info.bytes)}' : count;
}

String _bytes(int b) {
  if (b <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var size = b.toDouble();
  var unit = 0;
  while (size >= 1024 && unit < units.length - 1) {
    size /= 1024;
    unit++;
  }
  return '${size.toStringAsFixed(size >= 100 || unit == 0 ? 0 : 1)} ${units[unit]}';
}

String _date(DateTime d) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${months[d.month - 1]} ${d.day}, ${d.year}';
}

BoxDecoration _card() => BoxDecoration(
  color: AppPalette.card,
  borderRadius: BorderRadius.circular(16),
  border: Border.all(color: AppPalette.border),
);

class _ViewToggle extends StatelessWidget {
  const _ViewToggle({
    required this.icon,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF2563EB) : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Icon(
          icon,
          size: 20,
          color: active ? Colors.white : AppPalette.textS,
        ),
      ),
    );
  }
}

class _FolderCard extends StatelessWidget {
  const _FolderCard({
    required this.album,
    required this.info,
    required this.lang,
    required this.onTap,
    required this.onMenu,
  });

  final AssetPathEntity album;
  final _FolderInfo? info;
  final String lang;
  final VoidCallback onTap;
  final void Function(String name) onMenu;

  @override
  Widget build(BuildContext context) {
    final style = _styleOf(album);
    final name = _displayName(album, lang);
    return FolderShadow(
      color: style.color,
      enabled: HomeFolderView.colorful.value,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Ink(
            padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
            decoration: HomeFolderView.colorful.value
                ? FolderStyle.card(style.color, AppPalette.card)
                : _card(),
            child: Row(
              children: [
                FolderIconTile(
                  style: style,
                  size: 48,
                  radius: 14,
                  filled: HomeFolderView.colorful.value,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Poppins',
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: AppPalette.textH,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _summary(info, lang),
                        maxLines: 1,
                        style: TextStyle(
                          fontFamily: 'Poppins',
                          fontSize: 12.5,
                          color: AppPalette.textS,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => onMenu(name),
                  icon: Icon(Icons.more_vert_rounded, color: AppPalette.textS),
                ),
              ],
            ),
          ),
      ),
      ),
    );
  }
}

class _FolderGridCard extends StatelessWidget {
  const _FolderGridCard({
    required this.album,
    required this.info,
    required this.lang,
    required this.onTap,
    required this.onMenu,
  });

  final AssetPathEntity album;
  final _FolderInfo? info;
  final String lang;
  final VoidCallback onTap;
  final void Function(String name) onMenu;

  @override
  Widget build(BuildContext context) {
    final style = _styleOf(album);
    final name = _displayName(album, lang);
    return FolderShadow(
      color: style.color,
      enabled: HomeFolderView.colorful.value,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Ink(
            padding: const EdgeInsets.fromLTRB(14, 14, 4, 14),
            decoration: HomeFolderView.colorful.value
                ? FolderStyle.card(style.color, AppPalette.card)
                : _card(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FolderIconTile(
                      style: style,
                      size: 50,
                      radius: 14,
                      filled: HomeFolderView.colorful.value,
                    ),
                    const Spacer(),
                    SizedBox(
                      width: 36,
                      height: 36,
                      child: IconButton(
                        padding: EdgeInsets.zero,
                        onPressed: () => onMenu(name),
                        icon: Icon(
                          Icons.more_vert_rounded,
                          size: 20,
                          color: AppPalette.textS,
                        ),
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Poppins',
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: AppPalette.textH,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _summary(info, lang),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Poppins',
                    fontSize: 12,
                    color: AppPalette.textS,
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
