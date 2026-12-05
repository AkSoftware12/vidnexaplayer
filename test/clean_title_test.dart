import 'package:flutter_test/flutter_test.dart';
import 'package:videoplayer/VideoPLayer/clean_title.dart';

void main() {
  void check(String raw, String expected) {
    test(raw, () => expect(cleanTitle(raw), expected));
  }

  group('movies with release tags', () {
    check('Aryabhatt_Ka_Zero_(2026)_720p_10bit_DS4K_JHS_WEBRip_x265.mkv',
        'Aryabhatt Ka Zero (2026)');
    check('Inception.2010.1080p.BluRay.x264-YIFY.mp4', 'Inception (2010)');
    check('The.Dark.Knight.2008.2160p.UHD.BluRay.x265.10bit.HDR.DTS-HD.MA.5.1-RARBG.mkv',
        'The Dark Knight (2008)');
    check('Pathaan (2023) Hindi 1080p HDRip x264 AAC 5.1 ESub.mkv', 'Pathaan (2023)');
    check('Jawan.2023.Hindi.720p.WEB-DL.DDP5.1.H.264-JHS.mkv', 'Jawan (2023)');
    check('Animal 2023 Dual Audio Hindi English 1080p WEBRip.mkv', 'Animal (2023)');
    check('Kalki 2898 AD (2024) Hindi 480p HDTV x264.mp4', 'Kalki 2898 AD (2024)');
    check('1917.2019.1080p.BluRay.x264.mkv', '1917 (2019)');
    check('2012.2009.720p.BRRip.XviD.AC3.avi', '2012 (2009)');
    check('Dune Part Two 2024 4K HDR10+ DV.mkv', 'Dune Part Two (2024)');
    check('Oppenheimer.2023.IMAX.2160p.HEVC.8bit.mkv', 'Oppenheimer (2023) IMAX');
    check('[YTS.MX] Interstellar (2014) [1080p] [BluRay].mp4', 'Interstellar (2014)');
    check('www.1TamilMV.com - Leo (2023) Tamil 720p HQ HDRip.mkv', 'Leo (2023)');
    check('Avatar.The.Way.of.Water.2022.1080p.AMZN.WEB-DL.mkv',
        'Avatar The Way of Water (2022)');
    check('Spider-Man.No.Way.Home.2021.720p.HDCAM.mkv', 'Spider-Man No Way Home (2021)');
    check('RRR (2022) (Hindi Dubbed) 720p.mkv', 'RRR (2022)');
    check('Stree 2 2024 1080p NF WEB-DL ESubs 2.5GB.mkv', 'Stree 2 (2024)');
    check('KGF Chapter 2 (2022) 1080p 10-bit HEVC MSubs.mkv', 'KGF Chapter 2 (2022)');
    check('Movie_Name_2019_Hindi_720p.mp4', 'Movie Name (2019)');
    check('Joker 2019 1920x1080 60fps.mp4', 'Joker (2019)');
  });

  group('series', () {
    check('Mirzapur.S02E04.1080p.AMZN.WEB-DL.DDP5.1.H.264-JHS.mkv', 'Mirzapur S02E04');
    check('Mirzapur_S02E04_720p_WEBRip_x265.mkv', 'Mirzapur S02E04');
    check('Panchayat s3e7 480p.mp4', 'Panchayat S03E07');
    check('Breaking.Bad.S05E14.Ozymandias.1080p.BluRay.x264.mkv',
        'Breaking Bad S05E14 Ozymandias');
    check('Friends 2x04 720p.mkv', 'Friends S02E04');
    check('The Office S01 E01 Pilot 720p HDTV.mkv', 'The Office S01E01 Pilot');
    check('[SubsPlease] Naruto S01E05 [1080p].mkv', 'Naruto S01E05');
    check('Scam.1992.S01E01.Hindi.720p.SonyLIV.WEB-DL.mkv', 'Scam (1992) S01E01');
  });

  group('Hindi / Devanagari names', () {
    check('आर्यभट्ट_का_शून्य_(2026)_720p_WEBRip.mkv', 'आर्यभट्ट का शून्य (2026)');
    check('मेरी शादी का वीडियो.mp4', 'मेरी शादी का वीडियो');
    check('दिल_वाले_दुल्हनिया_1995_हिंदी_480p.mp4', 'दिल वाले दुल्हनिया (1995)');
    check('पंचायत S02E01 1080p.mkv', 'पंचायत S02E01');
  });

  group('names that must stay the same', () {
    check('Family Trip Goa', 'Family Trip Goa');
    check('Mr. Bean Holiday.mp4', 'Mr. Bean Holiday');
    check('Birthday Party 2019.mp4', 'Birthday Party 2019');
    check('Learn English Grammar.mp4', 'Learn English Grammar');
    check('Hindi Medium.mkv', 'Hindi Medium');
    check('Part 2.5 Final.mp4', 'Part 2.5 Final');
    check('Spider-Man.mp4', 'Spider-Man');
    check('Romeo + Juliet.mp4', 'Romeo + Juliet');
    check('My Video', 'My Video');
  });

  group('separators only', () {
    check('VID_20240101_123456.mp4', 'VID 20240101 123456');
    check('my_holiday_video.mp4', 'my holiday video');
    check('Screen.Recording.Final.mp4', 'Screen Recording Final');
  });

  group('nothing left → raw name', () {
    check('1080p.mkv', '1080p.mkv');
    check('[YTS].mp4', '[YTS].mp4');
    check('x265_10bit_HEVC.mkv', 'x265_10bit_HEVC.mkv');
    check('   ', '   ');
  });
}
