import 'package:flutter_test/flutter_test.dart';
import 'package:zerobit_player/core/storage/models/music_cache_model.dart';
import 'package:zerobit_player/core/utils/fuzzy_search.dart';

MusicCache _song({
  required String title,
  required String artist,
  required String album,
  required String path,
}) {
  return MusicCache(
    title: title,
    artist: artist,
    album: album,
    trackNumber: 0,
    genre: '',
    duration: 180.0,
    bitrate: null,
    sampleRate: null,
    bitDepth: 16,
    channels: 2,
    trackGain: 0.0,
    trackPeak: 1.0,
    path: path,
  );
}

void main() {
  group('fuzzySearch', () {
    test('按标题前缀 > 包含/艺术家或专辑前缀 > 跨字段包含 > 子序列排序', () {
      final items = [
        _song(title: 'unrelated', artist: 'x', album: 'y', path: 'none'),
        _song(title: 'a b c', artist: 'd', album: 'e', path: 'subseq'),
        _song(title: 'xx', artist: 'z abc', album: 'y', path: 'cross'),
        _song(title: 'my album', artist: 'abc band', album: 'z', path: 'artistPrefix'),
        _song(title: 'abc song', artist: 'other', album: 'z', path: 'titlePrefix'),
      ];

      final result = fuzzySearch(items, 'abc');
      expect(
        result.map((e) => e.path).toList(),
        ['titlePrefix', 'artistPrefix', 'cross', 'subseq'],
      );
    });

    test('跨字段子序列忽略大小写', () {
      final items = [
        _song(title: 'Hello', artist: 'World', album: 'Test', path: 'hw'),
      ];

      expect(fuzzySearch(items, 'hw').map((e) => e.path).toList(), ['hw']);
      expect(fuzzySearch(items, 'xyz'), isEmpty);
    });
  });
}
