import 'dart:io';

import 'package:zerobit_player/features/lyrics/controller/lyric_ctrl.dart';
import 'package:zerobit_player/features/lyrics/parsers/get_lyrics.dart';
import 'package:zerobit_player/src/rust/api/music_tag_tool.dart';

final _offsetReg = RegExp(r'\[offset:\s*(-?\d+)\s*\]', caseSensitive: false);

/// 从歌词文本中解析 `[offset:ms]` 标签，未找到或无效时返回 `0`。
int parseLyricOffsetMs(String lyrics) {
  final match = _offsetReg.firstMatch(lyrics)?.group(1);
  if (match == null) return 0;
  return int.tryParse(match) ?? 0;
}

/// 将 `[offset:ms]` 标签写入歌词文本；已存在则替换首处，否则按原换行符插到开头。
String applyLyricOffsetTag(String lyrics, String newTag) {
  if (_offsetReg.hasMatch(lyrics)) {
    return lyrics.replaceFirst(_offsetReg, newTag);
  }
  final lineBreak = lyrics.contains('\r\n') ? '\r\n' : '\n';
  return '$newTag$lineBreak$lyrics';
}

/// 从歌词文本解析 `[offset:ms]` 并同步到 [LyricController.instance.lyricOffset]（秒），返回毫秒值。
int syncLyricOffset(String lyrics) {
  final offsetMs = parseLyricOffsetMs(lyrics);
  LyricController.instance.lyricOffset.value = offsetMs / 1000.0;
  return offsetMs;
}

Future<void> setLyricOffset(double offset, String path) async {
  LyricController.instance.lyricOffset.value = offset;
  final intOffset = (offset * 1000).round();
  final newTag = '[offset:$intOffset]';

  await Future.wait([
    _updateLocalLyric(path, newTag),
    _updateEmbeddedLyric(path, newTag),
  ]);
}

Future<void> _updateLocalLyric(String path, String newTag) async {
  final paths = getLyricPaths(path);
  final List<String> mainPaths = paths['mainPaths'] ?? const [];

  String? lyricPath;
  for (final p in mainPaths) {
    if (await File(p).exists()) {
      lyricPath = p;
      break;
    }
  }
  if (lyricPath == null) return;

  final localLyrics = await safeReadLyricFile(lyricPath);
  if (localLyrics == null || localLyrics.isEmpty) return;

  final newLyrics = applyLyricOffsetTag(localLyrics, newTag);
  await File(lyricPath).writeAsString(newLyrics);
}

Future<void> _updateEmbeddedLyric(String path, String newTag) async {
  final embeddedLyrics = await getEmbeddedLyric(path: path);
  if (embeddedLyrics == null || embeddedLyrics.isEmpty) return;

  final newLyrics = applyLyricOffsetTag(embeddedLyrics, newTag);
  await editEmbeddedLyric(path: path, lyric: newLyrics);
}
