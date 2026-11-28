import 'dart:async';
import 'dart:collection';

import 'package:pinyin/pinyin.dart';
import 'package:signals/signals_flutter.dart';
import 'package:zerobit_player/core/constants/app_routes.dart';
import 'package:zerobit_player/core/constants/operate_area.dart';
import 'package:zerobit_player/src/rust/api/music_tag_tool.dart';

import '../../../core/storage/hive_box.dart';
import '../../../core/storage/models/music_cache_model.dart';
import '../../../core/utils/details_ctrl_mixin.dart';
import '../../../core/utils/func_extension.dart';
import '../../../core/utils/fuzzy_search.dart';

class MusicCacheController with DetailsPageControllerBase {
  MusicCacheController._();

  static final MusicCacheController instance = MusicCacheController._();

  SplayTreeMap<String, List<String>> artistItemsDict =
      SplayTreeMap<String, List<String>>((a, b) => a.compareTo(b));
  final artistHasLetter = <String>[];
  double _artistViewScrollOffset = 0.0;

  SplayTreeMap<String, List<String>> albumItemsDict =
      SplayTreeMap<String, List<String>>((a, b) => a.compareTo(b));
  final albumHasLetter = <String>[];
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

  static final _alphaRegex = RegExp(r'[A-Z]');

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

  String getLetter({required String str}) {
    final trimmedStr = str.trim();
    if (trimmedStr.isEmpty) return '#';

    final firstChar = trimmedStr[0];
    final pinyin = PinyinHelper.getFirstWordPinyin(firstChar);

    if (pinyin.isEmpty) {
      final upperChar = firstChar.toUpperCase();
      return _alphaRegex.hasMatch(upperChar) ? upperChar : '#';
    }
    return pinyin[0].toUpperCase();
  }

  static String _groupName(String raw) {
    final name = raw.trim();
    return name.isEmpty ? 'UNKNOWN' : name;
  }

  static Iterable<String> _artistNames(MusicCache song) =>
      song.artist.split('/').map(_groupName);

  void _groupItems() {
    artistItemsDict.clear(); // 每次都清除旧数据
    albumItemsDict.clear();
    artistHasLetter.clear();
    albumHasLetter.clear();
    for (final v in items) {
      // 处理艺术家
      for (final name in _artistNames(v)) {
        final letter = getLetter(str: name);
        final key = letter + name;

        artistItemsDict.putIfAbsent(key, () => []).add(v.path);
        if (!artistHasLetter.contains(letter)) {
          artistHasLetter.add(letter);
        }
      }

      // 处理专辑
      final album = _groupName(v.album);
      final albumLetter = getLetter(str: album);
      final albumKey = albumLetter + album;

      albumItemsDict.putIfAbsent(albumKey, () => []).add(v.path);
      if (!albumHasLetter.contains(albumLetter)) {
        albumHasLetter.add(albumLetter);
      }
    }
    artistHasLetter.sort();
    albumHasLetter.sort();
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
