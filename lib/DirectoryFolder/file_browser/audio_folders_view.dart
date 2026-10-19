import 'package:material_ui/material_ui.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:on_audio_query_forked/on_audio_query.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../LocalMusic/MusicUi/music_ui.dart';
import '../../LocalMusic/MusicUi/song_collection_page.dart';
import '../../Utils/app_palette.dart';
import 'package:videoplayer/ads/ads_manager.dart';

/// Music grouped by the folder each track actually sits in.
///
/// Same trade as [MediaAlbumsView]: `on_audio_query` reads MediaStore, so the
/// `READ_MEDIA_AUDIO` grant the app already asks for on the onboarding screen
/// is enough. Folder grouping is done here in Dart from `SongModel.data`,
/// which is the file's real path — so the user browses "Music", "Downloads",
/// "WhatsApp Audio" without the app needing All-files access to walk them.
///
/// Note this only ever *reads* the permission status. Requesting through
/// `on_audio_query` parks a result callback on the Activity that crashes the
/// app if it is recreated while the dialog is up — see
/// `AudioScannerDatasource.hasPermission`.
class AudioFoldersView extends StatefulWidget {
  const AudioFoldersView({
    super.key,
    required this.accent,
    required this.emptyLabel,
    required this.permissionLabel,
    required this.grantLabel,
    required this.itemsSuffix,
  });

  final Color accent;
  final String emptyLabel;
  final String permissionLabel;
  final String grantLabel;
  final String itemsSuffix;

  @override
  State<AudioFoldersView> createState() => _AudioFoldersViewState();
}

class _AudioFoldersViewState extends State<AudioFoldersView> {
  final OnAudioQuery _query = OnAudioQuery();
  final FeedAdController _feedAds = FeedAdController();

  @override
  void dispose() {
    _feedAds.dispose();
    super.dispose();
  }

  List<_AudioFolder> _folders = const [];
  bool _loading = true;
  bool _denied = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<bool> _hasPermission() async {
    try {
      if (await Permission.audio.isGranted) return true;
      if (await Permission.storage.isGranted) return true;
      return false;
    } catch (_) {
      return true;
    }
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);

    if (!await _hasPermission()) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _denied = true;
      });
      return;
    }

    try {
      final songs = await _query.querySongs(
        orderType: OrderType.ASC_OR_SMALLER,
        uriType: UriType.EXTERNAL,
        ignoreCase: true,
      );

      final grouped = <String, List<SongModel>>{};
      for (final song in songs) {
        final path = song.data;
        final cut = path.lastIndexOf('/');
        if (cut <= 0) continue;
        grouped.putIfAbsent(path.substring(0, cut), () => []).add(song);
      }

      final folders = grouped.entries
          .map((e) => _AudioFolder(path: e.key, songs: e.value))
          .toList()
        ..sort((a, b) => b.songs.length.compareTo(a.songs.length));

      if (!mounted) return;
      setState(() {
        _folders = folders;
        _loading = false;
        _denied = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _folders = const [];
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    AppPalette.sync(context);

    if (_loading) return const Center(child: CircularProgressIndicator());

    if (_denied) {
      return _centered(
        Icons.library_music_outlined,
        widget.permissionLabel,
        actionLabel: widget.grantLabel,
        onAction: () async {
          AdsManager.skipNextAppOpen();
          await openAppSettings();
          await _load();
        },
      );
    }

    if (_folders.isEmpty) {
      return _centered(Icons.music_off_outlined, widget.emptyLabel);
    }

    return RefreshIndicator(
      color: widget.accent,
      onRefresh: _load,
      child: ListView.builder(
        padding: EdgeInsets.fromLTRB(16.w, 6.h, 16.w, 24.h),
        itemCount: FeedAds.itemCount(_folders.length),
        itemBuilder: (context, i) {
          if (FeedAds.isAd(i)) {
            // Gap keeps the ad clear of the folder rows' tap targets.
            return HybridAdSlot(
              controller: _feedAds,
              slotKey: i,
              templateType: TemplateType.small,
              padding: EdgeInsets.symmetric(vertical: 8.h),
            );
          }
          final folder = _folders[FeedAds.contentIndex(i)];
          return Padding(
            padding: EdgeInsets.only(bottom: 8.h),
            child: DecoratedBox(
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
                      settings: const RouteSettings(name: 'AudioFolderScreen'),
                      builder: (_) => _AudioFolderPage(folder: folder),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Row(
                      children: [
                        Container(
                          height: 46,
                          width: 46,
                          decoration: BoxDecoration(
                            gradient: MusicGradients.tile(folder.path.hashCode),
                            borderRadius: BorderRadius.circular(13),
                          ),
                          child: const Icon(Icons.folder_rounded,
                              color: Colors.white, size: 22),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                folder.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'Poppins',
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: MusicColors.ink,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${folder.songs.length} ${widget.itemsSuffix}',
                                style: TextStyle(
                                  fontFamily: 'Poppins',
                                  fontSize: 11,
                                  color: MusicColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(Icons.chevron_right_rounded,
                            size: 20, color: MusicColors.muted),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _centered(
    IconData icon,
    String text, {
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 32.w),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              height: 72.sp,
              width: 72.sp,
              decoration: BoxDecoration(
                color: widget.accent.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 32.sp, color: widget.accent),
            ),
            SizedBox(height: 16.h),
            Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5.sp,
                height: 1.45,
                color: AppPalette.textS,
              ),
            ),
            if (actionLabel != null && onAction != null) ...[
              SizedBox(height: 18.h),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: widget.accent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14.r),
                  ),
                ),
                onPressed: onAction,
                child: Text(
                  actionLabel,
                  style: TextStyle(
                      fontSize: 13.sp, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _AudioFolder {
  _AudioFolder({required this.path, required this.songs});

  final String path;
  final List<SongModel> songs;

  String get name {
    final cut = path.lastIndexOf('/');
    final leaf = cut < 0 ? path : path.substring(cut + 1);
    return leaf.isEmpty ? path : leaf;
  }
}

/// Track list for one folder, in the music screens' style. Playing hands the
/// whole folder to [GlobalAudioController] as the queue, so next/previous
/// stay inside it.
class _AudioFolderPage extends StatelessWidget {
  const _AudioFolderPage({required this.folder});

  final _AudioFolder folder;

  @override
  Widget build(BuildContext context) {
    return MusicSongsPage(
      title: folder.name,
      icon: Icons.folder_rounded,
      gradient: MusicGradients.tile(folder.path.hashCode),
      body: MusicSongsBody(
        songs: folder.songs,
        source: folder.name,
        emptyIcon: Icons.folder_off_rounded,
        emptyText: '',
      ),
    );
  }
}
