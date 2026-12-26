import 'dart:async';
import 'dart:collection';

import 'package:signals/signals_flutter.dart';
import 'package:zerobit_player/core/constants/app_routes.dart';
import 'package:zerobit_player/core/constants/operate_area.dart';
import 'package:zerobit_player/core/storage/hive_box.dart';
import 'package:zerobit_player/core/storage/models/music_cache_model.dart';
import 'package:zerobit_player/core/utils/details_ctrl_mixin.dart';
import 'package:zerobit_player/core/utils/func_extension.dart';
import 'package:zerobit_player/core/utils/fuzzy_search.dart';
import 'package:zerobit_player/core/utils/get_sort_type.dart';
import 'package:zerobit_player/src/rust/api/music_tag_tool.dart';

typedef MusicGrouped = ({String name, List<String> paths});
typedef MusicLetterSection = ({String letter, List<MusicGrouped> items});

class MusicCacheController._() with DetailsPageControllerBase {
  static final MusicCacheController instance = MusicCacheController._();

  final Map<String, List<String>> _artistSongs = {};
  final Map<String, List<String>> _albumSongs = {};

  int get artistCount => _artistSongs.length;
  int get albumCount => _albumSongs.length;

  List<MusicLetterSection> artistSections = const [];
  List<MusicLetterSection> albumSections = const [];

  double _artistViewScrollOffset = 0.0;
  double _albumViewScrollOffset = 0.0;
  double _homeViewScrollOffset = 0.0;

  final _musicCacheBox = HiveBox.musicCacheBox;

  final currentScanAudio = signal('');
  final _searchText = signal('');

  late final searchResult = computed<List<MusicCache>>(() {
    final query = _searchText.value.trim().toLowerCase();
    if (query.isEmpty) return const [];
    return fuzzySearch(items, query);
  });

  late final searchArtists = computed(
    () => searchResult.value.expand(_artistNames).toSet().toList(),
  );
  late final searchAlbums = computed(
    () => searchResult.value
        .map((song) => _groupName(song.album))
        .toSet()
        .toList(),
  );

  // 用于通知  DetailsPageBaseController 进行数据更改
  final songUpdatedSignal = signal<MusicCache?>(null);

  late final void Function(String) onInputChangedDebounce = ((String text) {
    _searchText.value = text;
  }).debounceArgs();

  void resetSearch() {
    _searchText.value = '';
  }

  void dispose() {
    currentScanAudio.dispose();
    _searchText.dispose();
    searchArtists.dispose();
    searchAlbums.dispose();
    searchResult.dispose();
    songUpdatedSignal.dispose();
    items.dispose();
  }

  void loadData() {
    items.value = _musicCacheBox.getAll();
    itemsMap.value = {for (final v in items.value) v.path: v};
    itemReSort(operateArea: OperateArea.allMusic);
    _groupItems();
  }

  List<String> getArtistSongs(String artist) =>
      _artistSongs[_groupName(artist)] ?? const [];

  List<String> getAlbumSongs(String album) =>
      _albumSongs[_groupName(album)] ?? const [];

  static String _sectionLetterFromPinyinKey(String pinyinKey) {
    if (pinyinKey.isEmpty) return '#';
    final code = pinyinKey.codeUnitAt(0);
    // toPinyinSortKey 已统一转为小写，这里直接映射 'a'..'z' 到 'A'..'Z'。
    if (code >= 0x61 && code <= 0x7A) {
      return String.fromCharCode(code - 0x20);
    }
    return '#';
  }

  static String _groupName(String raw) {
    final name = raw.trim();
    return name.isEmpty ? 'UNKNOWN' : name;
  }

  static Iterable<String> _artistNames(MusicCache song) =>
      song.artist.split('/').map(_groupName);

  void _groupItems() {
    _artistSongs.clear(); // 每次都清除旧数据
    _albumSongs.clear();

    for (final v in items) {
      // 处理艺术家
      for (final name in _artistNames(v)) {
        _artistSongs.putIfAbsent(name, () => []).add(v.path);
      }

      // 处理专辑
      final album = _groupName(v.album);
      _albumSongs.putIfAbsent(album, () => []).add(v.path);
    }

    artistSections = _buildSections(_artistSongs);
    albumSections = _buildSections(_albumSongs);
  }

  List<MusicLetterSection> _buildSections(Map<String, List<String>> source) {
    final grouped =
        SplayTreeMap<
          String,
          List<({MusicGrouped group, String pinyinKey, String raw})>
        >((a, b) => a.compareTo(b));

    for (final entry in source.entries) {
      final raw = entry.key.trim();
      final pinyinKey = toPinyinSortKey(raw);
      final letter = _sectionLetterFromPinyinKey(pinyinKey);
      grouped.putIfAbsent(letter, () => []).add((
        group: (name: entry.key, paths: List.unmodifiable(entry.value)),
        pinyinKey: pinyinKey,
        raw: raw,
      ));
    }

    final sections = <MusicLetterSection>[];
    for (final entry in grouped.entries) {
      final bucket = entry.value;
      bucket.sort((a, b) {
        final cmp = a.pinyinKey.compareTo(b.pinyinKey);
        return cmp != 0 ? cmp : a.raw.compareTo(b.raw);
      });
      sections.add((
        letter: entry.key,
        items: List<MusicGrouped>.unmodifiable([
          for (final e in bucket) e.group,
        ]),
      ));
    }
    return List.unmodifiable(sections);
  }

  Future<void> remove({required MusicCache metadata}) async {
    items.removeWhere((v) => v.path == metadata.path);
    await _musicCacheBox.del(key: metadata.path.hashHex);
    itemsMap.remove(metadata.path);
    _groupItems(); // 数据删除后重新分组
  }

  double? rwScrollOffset({
    required String route,
    bool rw = true,
    double? offset,
  }) {
    // true: read, false: write
    assert(
      (rw && offset == null) || (!rw && offset != null),
      'rw=true -> offset=null  rw=false -> offset!=null',
    );
    if (rw) {
      switch (route) {
        case AppRoutes.albumDetails:
          return _albumViewScrollOffset;
        case AppRoutes.artistDetails:
          return _artistViewScrollOffset;
        case AppRoutes.home:
          return _homeViewScrollOffset;
        default:
          return null;
      }
    } else {
      switch (route) {
        case AppRoutes.albumDetails:
          _albumViewScrollOffset = offset!;
        case AppRoutes.artistDetails:
          _artistViewScrollOffset = offset!;
        case AppRoutes.home:
          _homeViewScrollOffset = offset!;
      }

      return null;
    }
  }

  Future<MusicCache> putMetadata({
    required String path,
    required EditableMetadata data,
  }) async {
    await editTags(path: path, data: data);
    final saved = await getMetadata(path: path);
    final newCache = MusicCache(
      title: saved.title,
      artist: saved.artist,
      album: saved.album,
      trackNumber: saved.trackNumber,
      genre: saved.genre,
      duration: saved.duration,
      bitrate: saved.bitrate,
      sampleRate: saved.sampleRate,
      bitDepth: saved.bitDepth,
      channels: saved.channels,
      trackGain: saved.trackGain,
      trackPeak: saved.trackPeak,
      path: path,
    );

    await _musicCacheBox.put(data: newCache, key: path.hashHex);
    final index = items.indexWhere((item) => item.path == path);
    if (index < 0) {
      items.add(newCache);
    } else {
      items[index] = newCache;
    }
    itemsMap[path] = newCache;

    _groupItems(); // 数据修改后重新分组

    songUpdatedSignal.value = newCache;
    return newCache;
  }
}
