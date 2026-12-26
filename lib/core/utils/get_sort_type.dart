import 'package:pinyin/pinyin.dart';
import 'package:zerobit_player/core/constants/set_constants.dart';
import 'package:zerobit_player/core/storage/models/music_cache_model.dart';

/// 单次排序过程内的全拼缓存，避免相同艺术家、专辑或标题重复转换。
final class _PinyinKeyCache() {
  final Map<String, String> _cache = {};

  String keyOf(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    return _cache.putIfAbsent(trimmed, () => toPinyinSortKey(trimmed));
  }
}

bool _isAscii(String str) {
  for (int i = 0; i < str.length; i++) {
    if (str.codeUnitAt(i) > 0x7F) return false;
  }
  return true;
}

/// 将字符串转换为用于排序的归一化全拼键（去声调、小写、保留非汉字字符）。
String toPinyinSortKey(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';

  // 纯 ASCII 字符串直接转小写，避免触发拼音词典初始化与逐字查表开销。
  if (_isAscii(trimmed)) {
    return trimmed.toLowerCase();
  }

  try {
    return PinyinHelper.getPinyin(
      trimmed,
      separator: '',
      format: PinyinFormat.WITHOUT_TONE,
    ).toLowerCase();
  } on PinyinException {
    // 个别生僻字可能不在词典中，降级为逐字查表，避免整个排序失败。
    return _toPinyinFallback(trimmed);
  }
}

String _toPinyinFallback(String str) {
  final buffer = StringBuffer();
  for (final rune in str.runes) {
    final char = String.fromCharCode(rune);
    if (ChineseHelper.isChineseCode(rune)) {
      final pinyinList = PinyinHelper.convertToPinyinArray(
        char,
        PinyinFormat.WITHOUT_TONE,
      );
      buffer.write(pinyinList.isNotEmpty ? pinyinList.first : char);
    } else {
      buffer.write(char);
    }
  }
  return buffer.toString().toLowerCase();
}

int _compareText(String a, String b, _PinyinKeyCache cache) {
  final keyCmp = cache.keyOf(a).compareTo(cache.keyOf(b));
  if (keyCmp != 0) return keyCmp;
  // 全拼相同时（如“周杰”与“周洁”或同音中英文），再按去首尾空格的原文比较，避免相同条目被混排。
  return a.trim().compareTo(b.trim());
}

/// 按主排序类型比较二级及兜底字段，保证排序结果稳定且具有严格全序。
int _compareSecondary(
  MusicCache a,
  MusicCache b,
  int type,
  _PinyinKeyCache cache,
) {
  int cmp;
  switch (type) {
    case SortType.artist:
      // 艺术家相同时：专辑 -> 音轨号 -> 标题 -> 路径
      cmp = _compareText(a.album, b.album, cache);
      if (cmp != 0) return cmp;
      cmp = a.trackNumber.compareTo(b.trackNumber);
      if (cmp != 0) return cmp;
      cmp = _compareText(a.title, b.title, cache);
      if (cmp != 0) return cmp;
    case SortType.album:
      // 专辑相同时：音轨号 -> 标题 -> 艺术家 -> 路径
      cmp = a.trackNumber.compareTo(b.trackNumber);
      if (cmp != 0) return cmp;
      cmp = _compareText(a.title, b.title, cache);
      if (cmp != 0) return cmp;
      cmp = _compareText(a.artist, b.artist, cache);
      if (cmp != 0) return cmp;
    case SortType.title:
    default:
      // 标题相同时：艺术家 -> 专辑 -> 音轨号 -> 路径
      cmp = _compareText(a.artist, b.artist, cache);
      if (cmp != 0) return cmp;
      cmp = _compareText(a.album, b.album, cache);
      if (cmp != 0) return cmp;
      cmp = a.trackNumber.compareTo(b.trackNumber);
      if (cmp != 0) return cmp;
  }
  return a.path.compareTo(b.path);
}

/// 数值与时间排序的统一兜底比较：标题 -> 艺术家 -> 专辑 -> 音轨号 -> 路径。
int _compareFallback(MusicCache a, MusicCache b, _PinyinKeyCache cache) {
  int cmp = _compareText(a.title, b.title, cache);
  if (cmp != 0) return cmp;
  cmp = _compareText(a.artist, b.artist, cache);
  if (cmp != 0) return cmp;
  cmp = _compareText(a.album, b.album, cache);
  if (cmp != 0) return cmp;
  cmp = a.trackNumber.compareTo(b.trackNumber);
  if (cmp != 0) return cmp;
  return a.path.compareTo(b.path);
}

/// 按指定排序类型与方向对音乐列表排序（支持全拼主排序与二级排序）。
List<MusicCache> sortMusicCaches({
  required List<MusicCache> list,
  required int type,
  required bool descending,
}) {
  if (list.length <= 1) return [...list];

  final cache = _PinyinKeyCache();

  if (type == SortType.duration || type == SortType.trackNumber) {
    final sorted = [...list];
    sorted.sort((a, b) {
      int cmp = type == SortType.duration
          ? a.duration.compareTo(b.duration)
          : a.trackNumber.compareTo(b.trackNumber);
      if (cmp == 0) {
        cmp = _compareFallback(a, b, cache);
      }
      return descending ? -cmp : cmp;
    });
    return sorted;
  }

  final String Function(MusicCache) primaryField = switch (type) {
    SortType.artist => (MusicCache m) => m.artist,
    SortType.album => (MusicCache m) => m.album,
    _ => (MusicCache m) => m.title,
  };

  // 预计算主排序键（Decorate-Sort-Undecorate），避免比较过程中重复查表。
  final decorated =
      <({MusicCache data, String primaryKey, String primaryRaw})>[];
  for (final item in list) {
    final raw = primaryField(item).trim();
    decorated.add((data: item, primaryKey: cache.keyOf(raw), primaryRaw: raw));
  }

  decorated.sort((a, b) {
    int cmp = a.primaryKey.compareTo(b.primaryKey);
    if (cmp == 0) {
      cmp = a.primaryRaw.compareTo(b.primaryRaw);
    }
    if (cmp == 0) {
      cmp = _compareSecondary(a.data, b.data, type, cache);
    }
    return descending ? -cmp : cmp;
  });

  return [for (final item in decorated) item.data];
}

/// 按时间戳排序，并在时间相同时按统一兜底规则继续比较。
List<MusicCache> sortMusicPairsByTime({
  required List<(MusicCache, DateTime)> pairs,
  required bool descending,
}) {
  if (pairs.length <= 1) return [for (final p in pairs) p.$1];

  final cache = _PinyinKeyCache();
  final sorted = [...pairs];
  sorted.sort((a, b) {
    int cmp = a.$2.compareTo(b.$2);
    if (cmp == 0) {
      cmp = _compareFallback(a.$1, b.$1, cache);
    }
    return descending ? -cmp : cmp;
  });
  return [for (final p in sorted) p.$1];
}
