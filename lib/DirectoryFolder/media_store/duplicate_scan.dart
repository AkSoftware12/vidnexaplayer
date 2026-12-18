import '../file_browser/file_kind.dart';
import 'media_store.dart';

// The duplicate finder's pure steps. Top-level functions over plain data, so
// they run in a background isolate through `compute` and are unit-tested
// without a device.

/// How the copy to keep in each set is chosen.
enum DupKeepRule { oldest, bestQuality, folder }

/// Input of [dupCandidateBuckets].
class DupCandidatesInput {
  const DupCandidatesInput(this.files, this.durations);

  final List<MediaFile> files;

  /// MediaStore id -> duration in ms, for the videos and songs that have one.
  final Map<int, int> durations;
}

/// Files that could have a copy, bucketed: same size first, then — when
/// MediaStore knows the duration of every file in a size bucket — the same
/// duration. Only buckets with two or more files are returned; nothing else
/// ever needs to be read from disk.
///
/// A size bucket where one file has no known duration is kept whole rather
/// than split, so a copy MediaStore has not finished scanning is not missed.
Map<String, List<MediaFile>> dupCandidateBuckets(DupCandidatesInput input) {
  final bySize = <int, List<MediaFile>>{};
  for (final f in input.files) {
    if (f.size <= 0 || f.uri.isEmpty) continue;
    bySize.putIfAbsent(f.size, () => <MediaFile>[]).add(f);
  }

  final out = <String, List<MediaFile>>{};
  for (final entry in bySize.entries) {
    final bucket = entry.value;
    if (bucket.length < 2) continue;

    final timed = bucket.every((f) => input.durations.containsKey(f.id));
    if (!timed) {
      out['${entry.key}'] = bucket;
      continue;
    }

    final byDuration = <int, List<MediaFile>>{};
    for (final f in bucket) {
      byDuration.putIfAbsent(input.durations[f.id]!, () => <MediaFile>[]).add(f);
    }
    for (final d in byDuration.entries) {
      if (d.value.length > 1) out['${entry.key}:${d.key}'] = d.value;
    }
  }
  return out;
}

/// Input of [dupGroups].
class DupGroupInput {
  const DupGroupInput(this.buckets, this.hashes);

  final Map<String, List<MediaFile>> buckets;

  /// uri -> sampled hash. Files missing here could not be read and are left
  /// out rather than guessed.
  final Map<String, String> hashes;
}

/// Sets of copies: same bucket and same sampled hash. Biggest waste first.
List<List<MediaFile>> dupGroups(DupGroupInput input) {
  final byKey = <String, List<MediaFile>>{};
  input.buckets.forEach((key, files) {
    for (final f in files) {
      final hash = input.hashes[f.uri];
      if (hash == null) continue;
      byKey.putIfAbsent('$key|$hash', () => <MediaFile>[]).add(f);
    }
  });

  return byKey.values.where((g) => g.length > 1).toList()
    ..sort((a, b) => (b.first.size * (b.length - 1))
        .compareTo(a.first.size * (a.length - 1)));
}

/// Whether the app can move [f] to the Trash / delete it: MediaStore media
/// only. Other files are shown but always stay.
bool dupRemovable(MediaFile f) {
  final kind = f.kind;
  return kind == FileKind.video || kind == FileKind.image || kind == FileKind.audio;
}

/// Older first; then the shorter path, then the lower id, so the choice is
/// stable when the dates are equal.
int _byAge(MediaFile a, MediaFile b) {
  final c = a.modified.compareTo(b.modified);
  if (c != 0) return c;
  final p = a.path.length.compareTo(b.path.length);
  if (p != 0) return p;
  return a.id.compareTo(b.id);
}

int _oldestOf(List<MediaFile> group, Iterable<int> indexes) {
  var best = -1;
  for (final i in indexes) {
    if (best < 0 || _byAge(group[i], group[best]) < 0) best = i;
  }
  return best < 0 ? 0 : best;
}

/// How "original" a copy's location looks. Copies in a set are identical
/// byte for byte, so their quality is equal; "best quality" therefore keeps
/// the copy from where originals live (camera, Movies, Pictures, Music)
/// over forwarded, downloaded or "copy" ones.
int dupSourceScore(MediaFile f) {
  final p = '${f.path}${f.name}'.toLowerCase();
  var score = 0;
  const originals = ['dcim/', 'camera/', 'movies/', 'pictures/', 'music/', 'recordings/'];
  const derived = [
    'whatsapp', 'telegram', 'sent/', 'download', 'copy', 'cache',
    'backup', 'temp', 'share', 'forward',
  ];
  if (originals.any((o) => p.startsWith(o) || p.contains('/$o'))) score += 2;
  if (derived.any((d) => p.contains(d))) score -= 2;
  if (RegExp(r'\(\d+\)\.[a-z0-9]+$').hasMatch(p)) score -= 1;
  return score;
}

/// Index in [group] of the copy to keep.
///
/// [DupKeepRule.folder] keeps the copy in [folder] (the oldest, if several);
/// a set with no copy there falls back to the oldest.
int pickOriginal(List<MediaFile> group, DupKeepRule rule, {String? folder}) {
  final all = List<int>.generate(group.length, (i) => i);
  switch (rule) {
    case DupKeepRule.oldest:
      return _oldestOf(group, all);
    case DupKeepRule.bestQuality:
      var top = -1 << 30;
      for (final f in group) {
        final s = dupSourceScore(f);
        if (s > top) top = s;
      }
      return _oldestOf(group, all.where((i) => dupSourceScore(group[i]) == top));
    case DupKeepRule.folder:
      final inFolder = folder == null
          ? const <int>[]
          : all.where((i) => group[i].path == folder).toList();
      return _oldestOf(group, inFolder.isEmpty ? all : inFolder);
  }
}
