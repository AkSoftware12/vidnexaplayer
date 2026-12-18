import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:on_audio_query_forked/on_audio_query.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../../../../../../LocalMusic/AUDIOCONTROLLER/global_audio_controller.dart';
import '../../../../../../../LocalMusic/AudioServiceInit/audio_service_init.dart';
import '../../../../../../../LocalMusic/MusicLibrary/music_library_store.dart';
import '../../../../../../../LocalMusic/MusicUi/music_ui.dart';
import '../../../../../../../Utils/app_palette.dart';
import '../../../../../../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../../../../../../NotifyListeners/LanguageProvider/music_strings.dart';
import 'package:videoplayer/ads/ads_manager.dart';
import '../../../../../../../NotifyListeners/LanguageProvider/feature_strings.dart';
import '../../../../../../../features/ringtone/ringtone_cutter_page.dart';

/// The Library's "Songs" list: every song on the device, numbered.
class SongsView extends StatefulWidget {
  const SongsView({super.key});

  @override
  State<SongsView> createState() => _SongsViewState();
}

class _SongsViewState extends State<SongsView> {
  final audio = GlobalAudioController();
  final store = MusicLibraryStore.instance;

  @override
  void initState() {
    super.initState();
    store.ensureSongs();
  }

  @override
  Widget build(BuildContext context) {
    AppPalette.sync(context);
    final lang = context.watch<LocaleProvider>().locale.languageCode;

    return ValueListenableBuilder<List<SongModel>?>(
      valueListenable: store.songs,
      builder: (context, songs, _) {
        if (songs == null) {
          return const Center(
            child: CircularProgressIndicator(color: MusicColors.pink),
          );
        }
        if (songs.isEmpty) {
          return Center(
            child: Text(
              MusicStrings.t(lang, 'music_nothing_found'),
              style: TextStyle(fontFamily: 'Poppins', color: MusicColors.muted),
            ),
          );
        }

        return MusicSongList(
          songs: songs,
          source: MusicStrings.t(lang, 'music_all_songs'),
        );
      },
    );
  }
}

/// Numbered song list shared by the Songs tab and the quick-access
/// collections. Highlights the song that is playing, with native ads mixed
/// in at the app's usual feed positions.
class MusicSongList extends StatefulWidget {
  const MusicSongList({
    super.key,
    required this.songs,
    required this.source,
    this.padding = const EdgeInsets.fromLTRB(14, 4, 10, 24),
    this.shrinkWrap = false,
  });

  final List<SongModel> songs;

  /// "Playing from" label handed to the player.
  final String source;
  final EdgeInsets padding;
  final bool shrinkWrap;

  @override
  State<MusicSongList> createState() => _MusicSongListState();
}

class _MusicSongListState extends State<MusicSongList> {
  // Scrolling back to an ad shows the same ad instead of burning a new one.
  final FeedAdController _feedAds = FeedAdController();

  @override
  void dispose() {
    _feedAds.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    final audio = GlobalAudioController();
    final unknown = MusicStrings.t(lang, 'music_unknown_artist');
    final songs = widget.songs;
    final source = widget.source;

    // Before the audio service is up there is nothing to highlight, and
    // touching `audio.handler` would throw.
    final Stream<MediaItem?> playing = AudioServiceInit.isReady
        ? audio.handler.mediaItem
        : const Stream<MediaItem?>.empty();

    return StreamBuilder<MediaItem?>(
      stream: playing,
      builder: (context, snap) {
        final playingId = snap.data?.id;
        return ListView.builder(
          padding: widget.padding,
          shrinkWrap: widget.shrinkWrap,
          physics: widget.shrinkWrap ? const NeverScrollableScrollPhysics() : null,
          itemCount: FeedAds.itemCount(songs.length),
          itemBuilder: (context, i) {
            if (FeedAds.isAd(i)) {
              // Vertical gap keeps the ad clear of the song rows' tap
              // targets (accidental-click policy).
              return HybridAdSlot(
                controller: _feedAds,
                slotKey: i,
                templateType: TemplateType.small,
                padding: const EdgeInsets.fromLTRB(0, 12, 4, 12),
              );
            }
            final index = FeedAds.contentIndex(i);
            final song = songs[index];
            return MusicSongTile(
              songId: song.id,
              number: index + 1,
              active: playingId == song.id.toString(),
              title: song.title,
              subtitle: MusicFormat.artist(song.artist, unknown),
              onTap: () => audio.playSongs(songs, index, source: source),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    MusicFormat.millis(song.duration),
                    style: TextStyle(
                      fontFamily: 'Poppins',
                      color: MusicColors.muted,
                      fontSize: 11,
                    ),
                  ),
                  IconButton(
                    tooltip: MusicStrings.t(lang, 'music_more_options'),
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.more_vert, size: 20, color: MusicColors.muted),
                    onPressed: () =>
                        showSongActionsSheet(context, songs, index, source: source),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

/// Only actions that work. The menu used to list eleven entries (lyrics,
/// ringtone maker, lock, …) that all just closed the sheet — dead UI that
/// Play's minimum-functionality review treats as broken.
void showSongActionsSheet(
  BuildContext context,
  List<SongModel> songs,
  int index, {
  String source = '',
}) {
  final lang = Provider.of<LocaleProvider>(context, listen: false).locale.languageCode;
  final audio = GlobalAudioController();
  final store = MusicLibraryStore.instance;
  final song = songs[index];

  showModalBottomSheet(
    context: context,
    backgroundColor: MusicColors.card,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetContext) {
      Widget tile(IconData icon, String key, VoidCallback onTap) => ListTile(
            leading: Icon(icon, color: MusicColors.ink),
            title: Text(
              MusicStrings.t(lang, key),
              style: TextStyle(fontFamily: 'Poppins', color: MusicColors.ink),
            ),
            onTap: () {
              Navigator.pop(sheetContext);
              onTap();
            },
          );

      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: MusicSongTile(
                songId: song.id,
                title: song.title,
                subtitle: MusicFormat.artist(
                    song.artist, MusicStrings.t(lang, 'music_unknown_artist')),
              ),
            ),
            Divider(color: MusicColors.border, height: 1),
            tile(Icons.play_arrow_rounded, 'music_play',
                () => audio.playSongs(songs, index, source: source)),
            tile(Icons.playlist_play_rounded, 'music_play_next',
                () => audio.enqueue(song, next: true)),
            tile(Icons.queue_music_rounded, 'music_add_to_queue',
                () => audio.enqueue(song, next: false)),
            ValueListenableBuilder<Set<int>>(
              valueListenable: store.favourites,
              builder: (_, fav, __) => tile(
                fav.contains(song.id)
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                'music_favourites',
                () => store.toggleFavourite(song.id),
              ),
            ),
            tile(Icons.share_rounded, 'music_share', () => _share(song)),
            if (song.data.isNotEmpty)
              ListTile(
                leading: Icon(Icons.content_cut_rounded, color: MusicColors.ink),
                title: Text(
                  FeatureStrings.t(lang, 'rt_menu'),
                  style: TextStyle(fontFamily: 'Poppins', color: MusicColors.ink),
                ),
                onTap: () {
                  Navigator.pop(sheetContext);
                  openRingtoneCutter(
                    context,
                    path: song.data,
                    title: song.title,
                    subtitle: song.artist,
                  );
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      );
    },
  );
}

/// Shares the audio file itself, falling back to the title if the file
/// can't be attached — same behaviour as the full player's Share.
Future<void> _share(SongModel song) async {
  final text = '${song.title}\n${song.artist ?? ""}';
  try {
    if (song.data.isNotEmpty) {
      AdsManager.skipNextAppOpen();
      await SharePlus.instance.share(
        ShareParams(files: [XFile(song.data)], text: text, subject: song.title),
      );
      return;
    }
  } catch (_) {}
  AdsManager.skipNextAppOpen();
  await SharePlus.instance.share(ShareParams(text: text, subject: song.title));
}
