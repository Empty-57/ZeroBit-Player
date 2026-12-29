import 'package:flutter_test/flutter_test.dart';
import 'package:zerobit_player/core/constants/set_constants.dart';
import 'package:zerobit_player/core/storage/models/music_cache_model.dart';
import 'package:zerobit_player/core/utils/get_sort_type.dart';

MusicCache _song({
  required String title,
  required String artist,
  required String album,
  int trackNumber = 0,
  double duration = 180.0,
  required String path,
}) {
  return MusicCache(
    title: title,
    artist: artist,
    album: album,
    trackNumber: trackNumber,
    genre: '',
    duration: duration,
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
  group('toPinyinSortKey', () {
    test('处理空值、首尾空白与纯 ASCII 大小写', () {
      expect(toPinyinSortKey(''), '');
      expect(toPinyinSortKey('   '), '');
      expect(toPinyinSortKey('  Jay Chou  '), 'jay chou');
      expect(toPinyinSortKey('ABC'), 'abc');
    });

    test('支持中文全拼、繁体字与多音字', () {
      expect(toPinyinSortKey('周杰伦'), 'zhoujielun');
      expect(toPinyinSortKey('周杰倫'), 'zhoujielun');
      expect(toPinyinSortKey('張學友'), 'zhangxueyou');
      expect(toPinyinSortKey('重庆'), 'chongqing');
      expect(toPinyinSortKey('音樂'), 'yinyue');
      expect(toPinyinSortKey('快乐'), 'kuaile');
    });

    test('保留非汉字字符并统一转小写', () {
      expect(toPinyinSortKey('周杰伦 / Jay Chou'), 'zhoujielun / jay chou');
      expect(toPinyinSortKey('あいみょん'), 'あいみょん');
    });
  });

  group('sortMusicCaches', () {
    final songs = [
      _song(
        title: '以父之名',
        artist: 'Jay Chou',
        album: '叶惠美',
        trackNumber: 1,
        duration: 342,
        path: 'p1',
      ),
      _song(
        title: '懦夫',
        artist: 'Jay Chou',
        album: '叶惠美',
        trackNumber: 2,
        duration: 216,
        path: 'p2',
      ),
      _song(
        title: '爱在西元前',
        artist: 'Jay Chou',
        album: '范特西',
        trackNumber: 1,
        duration: 234,
        path: 'p3',
      ),
      _song(
        title: '就是我',
        artist: 'JJ Lin',
        album: '乐行者',
        trackNumber: 1,
        duration: 194,
        path: 'p4',
      ),
      _song(
        title: '双截棍',
        artist: '周杰伦',
        album: '范特西',
        trackNumber: 1,
        duration: 201,
        path: 'p5',
      ),
      _song(
        title: '爱在西元前',
        artist: '周杰伦',
        album: '范特西',
        trackNumber: 2,
        duration: 234,
        path: 'p6',
      ),
      _song(
        title: '歌A',
        artist: '周杰',
        album: 'B专辑',
        trackNumber: 1,
        duration: 100,
        path: 'p7',
      ),
      _song(
        title: '歌B',
        artist: '周洁',
        album: 'A专辑',
        trackNumber: 1,
        duration: 100,
        path: 'p8',
      ),
      _song(
        title: '歌C',
        artist: 'jay chou',
        album: '范特西',
        trackNumber: 2,
        duration: 100,
        path: 'p9',
      ),
      _song(
        title: '空艺术家',
        artist: '   ',
        album: 'Z专辑',
        trackNumber: 1,
        duration: 10005.5,
        path: 'p10',
      ),
      _song(
        title: '重庆',
        artist: '陈奕迅',
        album: 'U87',
        trackNumber: 1,
        duration: 999.9,
        path: 'p11',
      ),
      _song(
        title: '音樂',
        artist: '張學友',
        album: '吻别',
        trackNumber: 1,
        duration: 250,
        path: 'p12',
      ),
    ];

    test('按艺术家全拼排序，同音按原文分组，并按专辑 -> 音轨号 -> 标题二级排序', () {
      final originalOrder = songs.map((e) => e.path).toList();
      final asc = sortMusicCaches(
        list: songs,
        type: SortType.artist,
        descending: false,
      );
      final desc = sortMusicCaches(
        list: songs,
        type: SortType.artist,
        descending: true,
      );

      expect(
        asc.map((e) => e.path).toList(),
        ['p10', 'p11', 'p3', 'p1', 'p2', 'p9', 'p4', 'p12', 'p7', 'p8', 'p5', 'p6'],
      );
      expect(desc.map((e) => e.path).toList(), asc.reversed.map((e) => e.path).toList());
      // 不应修改传入列表
      expect(songs.map((e) => e.path).toList(), originalOrder);
    });

    test('按标题排序时按艺术家 -> 专辑 -> 音轨号二级排序且完全可逆', () {
      final list = [
        _song(title: '晴天', artist: '周杰伦', album: '叶惠美', trackNumber: 3, path: 't1'),
        _song(title: '晴天', artist: '林俊杰', album: 'X', trackNumber: 1, path: 't2'),
        _song(title: '晴天', artist: '林俊杰', album: 'A', trackNumber: 2, path: 't3'),
        _song(title: '晴天', artist: '林俊杰', album: 'A', trackNumber: 1, path: 't4'),
        _song(title: '音樂', artist: 'A', album: 'A', path: 't5'),
        _song(title: '重庆', artist: 'A', album: 'A', path: 't6'),
        _song(title: '快乐', artist: 'A', album: 'A', path: 't7'),
      ];

      final asc = sortMusicCaches(list: list, type: SortType.title, descending: false);
      final desc = sortMusicCaches(list: list, type: SortType.title, descending: true);

      expect(asc.map((e) => e.path).toList(), ['t6', 't7', 't4', 't3', 't2', 't1', 't5']);
      expect(desc.map((e) => e.path).toList(), asc.reversed.map((e) => e.path).toList());
    });

    test('按专辑排序时同专辑按音轨号 -> 标题 -> 艺术家排序', () {
      final asc = sortMusicCaches(list: songs, type: SortType.album, descending: false);
      final desc = sortMusicCaches(list: songs, type: SortType.album, descending: true);

      expect(
        asc.where((e) => e.album == '范特西').map((e) => e.path).toList(),
        ['p3', 'p5', 'p6', 'p9'],
      );
      expect(desc.map((e) => e.path).toList(), asc.reversed.map((e) => e.path).toList());
    });

    test('按时长数值排序（含超过 10000 秒）与音轨号兜底排序', () {
      final byDuration = sortMusicCaches(
        list: songs,
        type: SortType.duration,
        descending: false,
      );
      final byDurationDesc = sortMusicCaches(
        list: songs,
        type: SortType.duration,
        descending: true,
      );
      expect(byDuration.last.path, 'p10');
      expect(
        byDuration.where((e) => e.duration == 100).map((e) => e.path).toList(),
        ['p7', 'p8', 'p9'],
      );
      expect(
        byDurationDesc.map((e) => e.path).toList(),
        byDuration.reversed.map((e) => e.path).toList(),
      );

      final byTrack = sortMusicCaches(
        list: songs,
        type: SortType.trackNumber,
        descending: false,
      );
      expect(
        byTrack.where((e) => e.trackNumber == 2).map((e) => e.path).toList(),
        ['p6', 'p9', 'p2'],
      );
    });

    test('空列表和单元素列表直接返回副本', () {
      expect(
        sortMusicCaches(list: const [], type: SortType.title, descending: false),
        isEmpty,
      );
      final single = [_song(title: 'A', artist: 'B', album: 'C', path: 'only')];
      final res = sortMusicCaches(list: single, type: SortType.title, descending: true);
      expect(res.map((e) => e.path).toList(), ['only']);
      expect(identical(res, single), isFalse);
    });
  });

  group('sortMusicPairsByTime', () {
    test('按时间戳排序并在相同时按统一兜底规则排序', () {
      final sameTime = DateTime(2026, 1, 1);
      final olderTime = DateTime(2025, 1, 1);
      final pairs = [
        (_song(title: '乙', artist: 'A', album: 'A', path: 'd1'), sameTime),
        (_song(title: '甲', artist: 'A', album: 'A', path: 'd2'), sameTime),
        (_song(title: '丙', artist: 'A', album: 'A', path: 'd3'), olderTime),
      ];

      expect(
        sortMusicPairsByTime(pairs: pairs, descending: false).map((e) => e.path).toList(),
        ['d3', 'd2', 'd1'],
      );
      expect(
        sortMusicPairsByTime(pairs: pairs, descending: true).map((e) => e.path).toList(),
        ['d1', 'd2', 'd3'],
      );
    });
  });
}
