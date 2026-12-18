import 'package:flutter_test/flutter_test.dart';
import 'package:videoplayer/NotifyListeners/LanguageProvider/feature_strings.dart';
import 'package:videoplayer/features/audio_lang/audio_language.dart';
import 'package:videoplayer/features/learning/subtitle_parser.dart';
import 'package:videoplayer/features/series/episode_parser.dart';

void main() {
  group('EpisodeParser', () {
    void expectEp(String name, String series, int s, int e, {String? folder}) {
      final info = EpisodeParser.parse(name, folder: folder);
      expect(info, isNotNull, reason: name);
      expect(info!.series, series, reason: name);
      expect(info.season, s, reason: name);
      expect(info.episode, e, reason: name);
    }

    test('common release names', () {
      expectEp('Mirzapur.S02E04.1080p.WEB-DL.mkv', 'Mirzapur', 2, 4);
      expectEp('Panchayat S1 E3 Hindi 720p.mp4', 'Panchayat', 1, 3);
      expectEp('kota_factory_s01e05.mp4', 'kota factory', 1, 5);
      expectEp('The Office 3x07.avi', 'The Office', 3, 7);
      expectEp('Farzi Season 1 Episode 8.mp4', 'Farzi', 1, 8);
      expectEp('Aspirants Episode 2.mp4', 'Aspirants', 1, 2);
      expectEp('Scam 1992 Ep 07.mkv', 'Scam 1992', 1, 7);
      expectEp('Ramayan भाग 12.mp4', 'Ramayan', 1, 12);
      expectEp('[Group] Naruto - E101 [720p].mkv', 'Naruto', 1, 101);
    });

    test('name from folder when the file has only a number', () {
      expectEp('Episode 5.mp4', 'Gullak', 1, 5, folder: 'Gullak');
    });

    test('non-episodes are ignored', () {
      expect(EpisodeParser.parse('VID_20240512_103045.mp4'), isNull);
      expect(EpisodeParser.parse('Kesariya 1920x1080.mp4'), isNull);
      expect(EpisodeParser.parse('Birthday party.mp4'), isNull);
      expect(EpisodeParser.parse('Screen recording 2024.mp4'), isNull);
    });

    test('code and grouping key', () {
      final a = EpisodeParser.parse('Mirzapur.S02E04.mkv')!;
      final b = EpisodeParser.parse('mirzapur s2e5 720p.mp4')!;
      expect(a.code, 'S02E04');
      expect(a.key, b.key);
    });
  });

  group('SubtitleParser', () {
    test('srt', () {
      const srt = '1\n00:00:01,000 --> 00:00:02,500\n<i>Hello</i> there\n\n'
          '2\n00:00:03,000 --> 00:00:04,000\nSecond\nline\n';
      final lines = SubtitleParser.parseSrtOrVtt(srt);
      expect(lines.length, 2);
      expect(lines[0].text, 'Hello there');
      expect(lines[0].start, const Duration(seconds: 1));
      expect(lines[0].end, const Duration(milliseconds: 2500));
      expect(lines[1].text, 'Second line');
    });

    test('vtt without hours', () {
      const vtt = 'WEBVTT\n\n00:05.000 --> 00:06.200\nShort\n';
      final lines = SubtitleParser.parseSrtOrVtt(vtt);
      expect(lines.single.start, const Duration(seconds: 5));
      expect(lines.single.text, 'Short');
    });
  });

  group('Audio languages', () {
    test('tags and badges', () {
      expect(audioLanguageFor('tam')!.label, 'தமிழ் (Tamil)');
      expect(audioLanguageFor('ta')!.badge, 'TAM');
      expect(audioLanguageFor('hin')!.english, 'Hindi');
      expect(audioLanguageFor('en-US')!.code, 'en');
      expect(audioLanguageFor('und'), isNull);
    });
  });

  test('every feature string has a Hindi translation', () {
    final missing = FeatureStrings.keys
        .where((k) => FeatureStrings.t('hi', k) == FeatureStrings.t('en', k) &&
            !const {
              'pp_restore', 'pp_privacy', 'pp_terms', 'audio_dual', 'rt_preset_ringtone',
              'rt_preset_notification', 'rt_preset_alarm', 'rt_fade_in', 'rt_fade_out', 'rt_volume',
              'rt_share', 'air_title', 'air_gs_wave', 'air_gs_doubleWave', 'air_gs_hold',
              'air_a_playPause', 'air_a_pause', 'learn_title', 'learn_menu', 'learn_pick_sub',
              'learn_copy', 'learn_translate', 'learn_autopause_on', 'learn_autopause_off',
              'learn_lines', 'learn_lines_n', 'cleanup_title', 'cleanup_videos_n', 'cleanup_groups_n',
              'cleanup_g_whatsapp', 'cleanup_m_whatsapp', 'series_title', 'series_tile',
              'series_seasons_n', 'series_season_one', 'series_ep_short', 'series_episodes_n',
              'series_season_n', 'series_episode_n', 'rt_tools_cutter', 'rt_from_video', 'cleanup_groups_one',
            }.contains(k))
        .toList();
    expect(missing, isEmpty);
  });
}
