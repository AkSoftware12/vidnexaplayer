import 'package:flutter_test/flutter_test.dart';
import 'package:videoplayer/DirectoryFolder/media_store/duplicate_scan.dart';
import 'package:videoplayer/DirectoryFolder/media_store/media_store.dart';

MediaFile _f(int id, String name, int size, String path, {int day = 1}) => MediaFile(
      id: id,
      name: name,
      size: size,
      modified: DateTime(2026, 1, day),
      mime: 'video/mp4',
      path: path,
      uri: 'content://media/external/file/$id',
    );

void main() {
  group('dupCandidateBuckets', () {
    test('needs the same size, then the same duration when every one is known', () {
      final files = [
        _f(1, 'a.mp4', 100, 'DCIM/Camera/'),
        _f(2, 'a.mp4', 100, 'Download/'),
        _f(3, 'b.mp4', 100, 'Movies/'),
        _f(4, 'c.mp4', 200, 'Movies/'),
      ];
      final buckets = dupCandidateBuckets(
        DupCandidatesInput(files, const {1: 5000, 2: 5000, 3: 7000}),
      );
      // id 4 has a unique size; id 3 has a different duration.
      expect(buckets.values.single.map((f) => f.id), [1, 2]);
    });

    test('keeps a size bucket whole when a duration is unknown', () {
      final files = [
        _f(1, 'a.jpg', 100, 'DCIM/'),
        _f(2, 'a.jpg', 100, 'Pictures/'),
      ];
      final buckets = dupCandidateBuckets(DupCandidatesInput(files, const {}));
      expect(buckets.values.single.length, 2);
    });
  });

  test('dupGroups groups by bucket and sampled hash, biggest waste first', () {
    final small = [_f(1, 'a', 10, 'A/'), _f(2, 'a', 10, 'B/')];
    final big = [_f(3, 'b', 50, 'A/'), _f(4, 'b', 50, 'B/'), _f(5, 'b', 50, 'C/')];
    final groups = dupGroups(DupGroupInput(
      {'10': small, '50': big},
      {
        for (final f in [...small, ...big]) f.uri: f.id == 5 ? 'other' : 'same',
      },
    ));
    expect(groups.map((g) => g.map((f) => f.id).toList()), [
      [3, 4],
      [1, 2],
    ]);
  });

  group('pickOriginal', () {
    final group = [
      _f(1, 'v.mp4', 10, 'WhatsApp/Media/WhatsApp Video/', day: 1),
      _f(2, 'v.mp4', 10, 'DCIM/Camera/', day: 3),
      _f(3, 'v.mp4', 10, 'Movies/Edits/copy/', day: 2),
    ];

    test('oldest', () {
      expect(pickOriginal(group, DupKeepRule.oldest), 0);
    });

    test('best quality keeps the camera copy over forwarded ones', () {
      expect(pickOriginal(group, DupKeepRule.bestQuality), 1);
    });

    test('folder keeps the copy there, else the oldest', () {
      expect(pickOriginal(group, DupKeepRule.folder, folder: 'Movies/Edits/copy/'), 2);
      expect(pickOriginal(group, DupKeepRule.folder, folder: 'Nowhere/'), 0);
    });
  });
}
