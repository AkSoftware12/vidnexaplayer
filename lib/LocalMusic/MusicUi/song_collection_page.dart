import 'package:material_ui/material_ui.dart';
import 'package:on_audio_query_forked/on_audio_query.dart';
import 'package:provider/provider.dart';

import '../../Home/OfflineMusic/OfflineSongs/presentation/pages/home/views/songs_view.dart';
import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../NotifyListeners/LanguageProvider/music_strings.dart';
import '../../Utils/app_palette.dart';
import '../AUDIOCONTROLLER/global_audio_controller.dart';
import '../MusicLibrary/music_library_store.dart';
import 'music_ui.dart';

enum SongCollection { favourites, mostPlayed, recentlyAdded, whatsapp }

extension SongCollectionInfo on SongCollection {
  String get titleKey => switch (this) {
        SongCollection.favourites => 'music_favourites',
        SongCollection.mostPlayed => 'music_most_played',
        SongCollection.recentlyAdded => 'music_recently_added',
        SongCollection.whatsapp => 'music_whatsapp_audio',
      };

  String get emptyKey => switch (this) {
        SongCollection.favourites => 'music_fav_empty',
        SongCollection.mostPlayed => 'music_most_played_empty',
        SongCollection.recentlyAdded => 'music_no_songs_found',
        SongCollection.whatsapp => 'music_whatsapp_empty',
      };

  IconData get icon => switch (this) {
        SongCollection.favourites => Icons.favorite_rounded,
        SongCollection.mostPlayed => Icons.trending_up_rounded,
        SongCollection.recentlyAdded => Icons.schedule_rounded,
        SongCollection.whatsapp => Icons.mic_rounded,
      };

  LinearGradient get gradient => switch (this) {
        SongCollection.favourites => const LinearGradient(
            colors: [Color(0xFFFF4D8D), MusicColors.pink]),
        SongCollection.mostPlayed => const LinearGradient(
            colors: [Color(0xFF38BDF8), MusicColors.blue]),
        SongCollection.recentlyAdded => const LinearGradient(
            colors: [Color(0xFFA78BFA), MusicColors.violet]),
        SongCollection.whatsapp => const LinearGradient(
            colors: [Color(0xFF34D399), MusicColors.green]),
      };

  List<SongModel> pick(MusicLibraryStore store, List<SongModel> all) =>
      switch (this) {
        SongCollection.favourites => store.favouriteSongs(all),
        SongCollection.mostPlayed => store.mostPlayed(all),
        SongCollection.recentlyAdded => store.recentlyAdded(all),
        SongCollection.whatsapp => store.whatsappAudio(all),
      };
}

/// One of the Library's quick-access lists (Favourites, Most played, …).
class SongCollectionPage extends StatefulWidget {
  const SongCollectionPage({super.key, required this.collection});

  final SongCollection collection;

  @override
  State<SongCollectionPage> createState() => _SongCollectionPageState();
}

class _SongCollectionPageState extends State<SongCollectionPage> {
  final store = MusicLibraryStore.instance;

  @override
  void initState() {
    super.initState();
    store.ensureSongs();
    store.ensurePrefs();
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    final title = MusicStrings.t(lang, widget.collection.titleKey);

    return MusicSongsPage(
      title: title,
      icon: widget.collection.icon,
      gradient: widget.collection.gradient,
      // Rebuilds when the song list, favourites or play counts change.
      body: AnimatedBuilder(
        animation: Listenable.merge([store.songs, store.favourites, store.playCounts]),
        builder: (context, _) {
          final all = store.songs.value;
          if (all == null) {
            return const Center(
              child: CircularProgressIndicator(color: MusicColors.pink),
            );
          }
          return MusicSongsBody(
            songs: widget.collection.pick(store, all),
            source: title,
            emptyIcon: widget.collection.icon,
            emptyText: MusicStrings.t(lang, widget.collection.emptyKey),
          );
        },
      ),
    );
  }
}

/// Backdrop + back button + titled header around a music list.
class MusicSongsPage extends StatelessWidget {
  const MusicSongsPage({
    super.key,
    required this.title,
    required this.icon,
    required this.gradient,
    required this.body,
  });

  final String title;
  final IconData icon;
  final Gradient gradient;
  final Widget body;

  @override
  Widget build(BuildContext context) {
    AppPalette.sync(context);

    return Scaffold(
      backgroundColor: MusicColors.background,
      body: Stack(
        children: [
          const Positioned.fill(child: MusicBackdrop()),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                  child: Row(
                    children: [
                      MusicSquareButton(
                        icon: Icons.arrow_back_rounded,
                        onTap: () => Navigator.pop(context),
                      ),
                      const SizedBox(width: 14),
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          gradient: gradient,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(icon, color: Colors.white, size: 18),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Poppins',
                            color: MusicColors.ink,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(child: body),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Song count, Shuffle / Play all, and the numbered list (with feed ads) —
/// or an empty message.
class MusicSongsBody extends StatelessWidget {
  const MusicSongsBody({
    super.key,
    required this.songs,
    required this.source,
    required this.emptyIcon,
    required this.emptyText,
  });

  final List<SongModel> songs;

  /// "Playing from" label handed to the player.
  final String source;
  final IconData emptyIcon;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;

    if (songs.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(emptyIcon, size: 46, color: MusicColors.muted),
              const SizedBox(height: 12),
              Text(
                emptyText,
                textAlign: TextAlign.center,
                style: TextStyle(fontFamily: 'Poppins', color: MusicColors.muted),
              ),
            ],
          ),
        ),
      );
    }

    final audio = GlobalAudioController();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
          child: Row(
            children: [
              Text(
                '${songs.length} ${MusicStrings.t(lang, 'music_songs_count_suffix')}',
                style: TextStyle(
                  fontFamily: 'Poppins',
                  color: MusicColors.muted,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              _pill(
                icon: Icons.shuffle_rounded,
                label: MusicStrings.t(lang, 'music_shuffle'),
                onTap: () => audio.playSongs(
                    List<SongModel>.from(songs)..shuffle(), 0,
                    source: source),
              ),
              const SizedBox(width: 8),
              _pill(
                icon: Icons.play_arrow_rounded,
                label: MusicStrings.t(lang, 'music_play_all'),
                filled: true,
                onTap: () => audio.playSongs(songs, 0, source: source),
              ),
            ],
          ),
        ),
        Expanded(child: MusicSongList(songs: songs, source: source)),
      ],
    );
  }

  Widget _pill({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool filled = false,
  }) {
    return Material(
      color: filled ? MusicColors.ink : MusicColors.card,
      shape: StadiumBorder(
        side: filled ? BorderSide.none : BorderSide(color: MusicColors.border),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon,
                  size: 16,
                  color: filled ? MusicColors.background : MusicColors.ink),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'Poppins',
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: filled ? MusicColors.background : MusicColors.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
