import 'translations/vi.dart';
import 'translations/tr.dart';
import 'translations/ru.dart';
import 'translations/bn.dart';
import 'translations/ar.dart';
import 'translations/id.dart';
import 'translations/pt.dart';
import 'translations/es.dart';
/// Tiny in-code translation table for the offline-music surfaces (tabs,
/// album/artist/genre pages, mini player, full-screen player). Mirrors the
/// pattern used by `AppStrings` but kept as a separate namespace so it can be
/// edited independently. Only `en` and `hi` are actually translated; any
/// other locale code falls back to English until real translations are
/// added for it.
class MusicStrings {
  static const Map<String, Map<String, String>> _values = {
    'en': {
      // Offline music tabs
      'music_tab_songs': 'Songs',
      'music_tab_artists': 'Artists',
      'music_tab_albums': 'Albums',
      'music_tab_genres': 'Genres',

      // Permission card
      'music_permission_required_title': 'Music Permission Required',
      'music_permission_required_desc':
          'Allow access to music and audio so your offline songs can be shown.',
      'music_open_settings': 'Open Settings',
      'music_allow_permission': 'Allow Permission',
      'music_file_unplayable': "This file can't be played",

      // Shared / common
      'music_unknown': 'Unknown',
      'music_unknown_artist': 'Unknown Artist',
      'music_songs_count_suffix': 'songs',
      'music_album_tag': 'Album',
      'music_nothing_found': 'Nothing found!',

      // Album page
      'music_play_all': 'Play All',
      'music_shuffle': 'Shuffle',
      'music_tracks_title': 'Tracks',
      'music_tap_to_play': 'Tap to play',
      'music_album_empty': 'No songs found in this album.',

      // Artist page
      'music_sort_az': 'A - Z',
      'music_sort_za': 'Z - A',
      'music_sort_duration_high': 'Long → Short',
      'music_sort_duration_low': 'Short → Long',
      'music_sort_newest': 'Newest',
      'music_sort_oldest': 'Oldest',
      'music_search_song_album_hint': 'Search song / album...',
      'music_loading': 'Loading...',
      'music_songs_suffix_cap': 'Songs',
      'music_no_songs_found': 'No songs found',

      // Albums view
      'music_search_albums_artist_hint': 'Search albums / artist...',
      'music_error_prefix': 'Error: ',
      'music_no_match_found': 'No match found!',
      'music_sort_label': 'Sort',
      'music_sort_album_az': 'Album A → Z',
      'music_sort_album_za': 'Album Z → A',
      'music_sort_artist_az': 'Artist A → Z',
      'music_sort_artist_za': 'Artist Z → A',

      // Artists view
      'music_search_artists_hint': 'Search artists...',
      'music_sort_az_short': 'A-Z',
      'music_sort_za_short': 'Z-A',
      'music_sort_most': 'Most',
      'music_sort_least': 'Least',
      'music_sort_most_songs': 'Most Songs',
      'music_sort_least_songs': 'Least Songs',

      // Genres view
      'music_song_singular': 'song',
      'music_song_plural': 'songs',

      // Songs view — bottom sheet options
      'music_play': 'Play',
      'music_play_next': 'Play Next',
      'music_share': 'Share',
      'music_add_to_queue': 'Add to Queue',
      'music_delete': 'Delete',
      'music_no_artist': 'No Artist',

      // Full player screen
      'music_adjust_volume': 'Adjust volume',
      'music_sleep_timer': 'Sleep Timer',
      'music_turn_off': 'Turn Off',
      'music_minutes_suffix': 'minutes',
      'music_close': 'Close',
      'music_now_playing_queue': 'Now Playing Queue',
      'music_playing_badge': 'PLAYING',
      'music_pause': 'Pause',
      'music_pause_current_song': 'Pause current song',
      'music_play_this_song_now': 'Play this song now',
      'music_share_subtitle': 'Share audio file or song details',
      'music_song_info': 'Song Info',
      'music_view_details': 'View details',
      'music_remove_from_device': 'Remove from device',
      'music_delete_song_confirm_title': 'Delete song?',
      'music_delete_song_confirm_content':
          'This will remove the audio file from your device.',
      'music_cancel': 'Cancel',
      'music_deleted_prefix': 'Deleted: ',
      'music_delete_failed': 'Delete failed',
      'music_song_information': 'Song Information',
      'music_duration_label': 'Duration',
      'music_id_label': 'ID',

      // Library / player redesign
      'music_tab_folders': 'Folders',
      'music_continue_listening': 'CONTINUE LISTENING',
      'music_start_listening': 'START LISTENING',
      'music_shuffle_all': 'Shuffle all songs',
      'music_favourites': 'Favourites',
      'music_most_played': 'Most played',
      'music_recently_added': 'Recently added',
      'music_whatsapp_audio': 'Chat audio',
      'music_playing_from': 'PLAYING FROM',
      'music_all_songs': 'All songs',
      'music_library': 'Library',
      'music_timer': 'Timer',
      'music_speed': 'Speed',
      'music_eq': 'EQ',
      'music_lyrics': 'Lyrics',
      'music_volume': 'Volume',
      'music_up_next': 'Up next',
      'music_up_next_caps': 'UP NEXT',
      'music_now_playing_caps': 'NOW PLAYING',
      'music_autoplay': 'Autoplay',
      'music_clear': 'Clear',
      'music_about_min': 'about {n} min',
      'music_queue_empty': 'Nothing queued after this song',
      'music_fav_empty': 'Tap the heart on the player to add favourites',
      'music_most_played_empty': 'Songs you play will show up here',
      'music_whatsapp_empty': 'No chat audio found',
      'music_more_options': 'More options',
      'music_player_themes': 'Player themes',
      'music_timer_sub_idle': 'Pause the music after…',
      'music_timer_sub_active': 'Music pauses in {t}',
      'music_end_of_song': 'End of this song',
      'music_min_short': 'min',
      'music_playback_speed': 'Playback speed',
      'music_normal': 'Normal',
      'music_speed_sub': 'Pitch stays the same',
      'music_volume_sub': 'Volume of this player',
      'music_mute': 'Mute',
      'music_unmute': 'Unmute',
      'music_theme_free': 'FREE',
      'music_theme_candy': 'Candy',
      'music_theme_ocean': 'Ocean',
      'music_theme_midnight': 'Midnight',
      'music_theme_sunset': 'Sunset',
      'music_theme_forest': 'Forest',
      'music_theme_gold': 'Gold',
    },
    'es': esMusic,
    'pt': ptMusic,
    'id': idMusic,
    'ar': arMusic,
    'bn': bnMusic,
    'ru': ruMusic,
    'tr': trMusic,
    'vi': viMusic,
    'hi': {
      'music_file_unplayable': 'यह फ़ाइल चलाई नहीं जा सकती',
      // Offline music tabs
      'music_tab_songs': 'गाने',
      'music_tab_artists': 'कलाकार',
      'music_tab_albums': 'एल्बम',
      'music_tab_genres': 'शैलियां',

      // Permission card
      'music_permission_required_title': 'संगीत अनुमति आवश्यक है',
      'music_permission_required_desc':
          'ऑफ़लाइन गाने दिखाने के लिए ऑडियो/स्टोरेज अनुमति आवश्यक है।',
      'music_open_settings': 'सेटिंग्स खोलें',
      'music_allow_permission': 'अनुमति दें',

      // Shared / common
      'music_unknown': 'अज्ञात',
      'music_unknown_artist': 'अज्ञात कलाकार',
      'music_songs_count_suffix': 'गाने',
      'music_album_tag': 'एल्बम',
      'music_nothing_found': 'कुछ नहीं मिला!',

      // Album page
      'music_play_all': 'सभी चलाएं',
      'music_shuffle': 'शफ़ल',
      'music_tracks_title': 'ट्रैक',
      'music_tap_to_play': 'चलाने के लिए टैप करें',
      'music_album_empty': 'इस एल्बम में कोई गाना नहीं मिला।',

      // Artist page
      'music_sort_az': 'A - Z',
      'music_sort_za': 'Z - A',
      'music_sort_duration_high': 'लंबा → छोटा',
      'music_sort_duration_low': 'छोटा → लंबा',
      'music_sort_newest': 'नवीनतम',
      'music_sort_oldest': 'सबसे पुराना',
      'music_search_song_album_hint': 'गाना / एल्बम खोजें...',
      'music_loading': 'लोड हो रहा है...',
      'music_songs_suffix_cap': 'गाने',
      'music_no_songs_found': 'कोई गाना नहीं मिला',

      // Albums view
      'music_search_albums_artist_hint': 'एल्बम / कलाकार खोजें...',
      'music_error_prefix': 'त्रुटि: ',
      'music_no_match_found': 'कोई मिलान नहीं मिला!',
      'music_sort_label': 'क्रमबद्ध करें',
      'music_sort_album_az': 'एल्बम A → Z',
      'music_sort_album_za': 'एल्बम Z → A',
      'music_sort_artist_az': 'कलाकार A → Z',
      'music_sort_artist_za': 'कलाकार Z → A',

      // Artists view
      'music_search_artists_hint': 'कलाकार खोजें...',
      'music_sort_az_short': 'A-Z',
      'music_sort_za_short': 'Z-A',
      'music_sort_most': 'सबसे ज़्यादा',
      'music_sort_least': 'सबसे कम',
      'music_sort_most_songs': 'सबसे ज़्यादा गाने',
      'music_sort_least_songs': 'सबसे कम गाने',

      // Genres view
      'music_song_singular': 'गाना',
      'music_song_plural': 'गाने',

      // Songs view — bottom sheet options
      'music_play': 'चलाएं',
      'music_play_next': 'अगला चलाएं',
      'music_share': 'शेयर करें',
      'music_add_to_queue': 'कतार में जोड़ें',
      'music_delete': 'हटाएं',
      'music_no_artist': 'कोई कलाकार नहीं',

      // Full player screen
      'music_adjust_volume': 'आवाज़ समायोजित करें',
      'music_sleep_timer': 'स्लीप टाइमर',
      'music_turn_off': 'बंद करें',
      'music_minutes_suffix': 'मिनट',
      'music_close': 'बंद करें',
      'music_now_playing_queue': 'चल रही कतार',
      'music_playing_badge': 'चल रहा है',
      'music_pause': 'रोकें',
      'music_pause_current_song': 'मौजूदा गाना रोकें',
      'music_play_this_song_now': 'यह गाना अभी चलाएं',
      'music_share_subtitle': 'ऑडियो फ़ाइल या गाने का विवरण शेयर करें',
      'music_song_info': 'गाने की जानकारी',
      'music_view_details': 'विवरण देखें',
      'music_remove_from_device': 'डिवाइस से हटाएं',
      'music_delete_song_confirm_title': 'गाना हटाएं?',
      'music_delete_song_confirm_content':
          'इससे ऑडियो फ़ाइल आपके डिवाइस से हट जाएगी।',
      'music_cancel': 'रद्द करें',
      'music_deleted_prefix': 'हटाया गया: ',
      'music_delete_failed': 'हटाने में विफल',
      'music_song_information': 'गाने की जानकारी',
      'music_duration_label': 'अवधि',
      'music_id_label': 'आईडी',

      // Library / player redesign
      'music_tab_folders': 'फ़ोल्डर',
      'music_continue_listening': 'सुनना जारी रखें',
      'music_start_listening': 'सुनना शुरू करें',
      'music_shuffle_all': 'सभी गाने शफ़ल करें',
      'music_favourites': 'पसंदीदा',
      'music_most_played': 'सबसे ज़्यादा सुने',
      'music_recently_added': 'हाल ही में जोड़े',
      'music_whatsapp_audio': 'चैट ऑडियो',
      'music_playing_from': 'यहाँ से चल रहा है',
      'music_all_songs': 'सभी गाने',
      'music_library': 'लाइब्रेरी',
      'music_timer': 'टाइमर',
      'music_speed': 'स्पीड',
      'music_eq': 'EQ',
      'music_lyrics': 'लिरिक्स',
      'music_volume': 'आवाज़',
      'music_up_next': 'आगे आने वाले',
      'music_up_next_caps': 'आगे',
      'music_now_playing_caps': 'अभी चल रहा है',
      'music_autoplay': 'ऑटोप्ले',
      'music_clear': 'साफ़ करें',
      'music_about_min': 'लगभग {n} मिनट',
      'music_queue_empty': 'इस गाने के बाद कतार में कुछ नहीं है',
      'music_fav_empty': 'पसंदीदा में जोड़ने के लिए प्लेयर पर दिल दबाएं',
      'music_most_played_empty': 'आप जो गाने सुनेंगे वे यहाँ दिखेंगे',
      'music_whatsapp_empty': 'कोई चैट ऑडियो नहीं मिला',
      'music_more_options': 'और विकल्प',
      'music_player_themes': 'प्लेयर थीम',
      'music_timer_sub_idle': 'इतनी देर बाद संगीत रोकें…',
      'music_timer_sub_active': '{t} में संगीत रुक जाएगा',
      'music_end_of_song': 'इस गाने के खत्म होने पर',
      'music_min_short': 'मिनट',
      'music_playback_speed': 'प्लेबैक स्पीड',
      'music_normal': 'सामान्य',
      'music_speed_sub': 'आवाज़ की पिच वही रहती है',
      'music_volume_sub': 'इस प्लेयर की आवाज़',
      'music_mute': 'म्यूट',
      'music_unmute': 'अनम्यूट',
      'music_theme_free': 'फ़्री',
      'music_theme_candy': 'कैंडी',
      'music_theme_ocean': 'ओशन',
      'music_theme_midnight': 'मिडनाइट',
      'music_theme_sunset': 'सनसेट',
      'music_theme_forest': 'फ़ॉरेस्ट',
      'music_theme_gold': 'गोल्ड',
    },
  };

  static String t(String languageCode, String key) {
    return _values[languageCode]?[key] ?? _values['en']![key] ?? key;
  }
}
