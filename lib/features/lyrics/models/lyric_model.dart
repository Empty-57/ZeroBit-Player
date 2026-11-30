abstract class TimedEntry() {
  double get start;

  double get nextTime;
}

/// 行时间轴
class LyricEntry<T>({
    @override
  required final double start,
    @override
  var double nextTime = double.infinity,
    required var T lyricText,
    var String translate = '',
    var String roma = '',
    /// 逐行歌词的文件内假名标注，不改变原有逐行时间轴。
  var List<WordEntry>? furiganaWords,
  }) implements TimedEntry {
  @override
  String toString() {
    final display = lyricText is String
        ? lyricText
        : (lyricText as List<WordEntry>)
              .map(
                (w) =>
                    "word:${w.lyricWord}${w.furigana.isEmpty ? '' : '(${w.furigana})'} start:${w.start} duration:${w.duration} \n",
              )
              .join();
    return '[segmentStart: $start,\n lyricText: "$display",\n nextTime: $nextTime,\n translate: "$translate"\n]';
  }
}

/// 字时间轴
class WordEntry({
    @override
  required final double start,
    required var double duration,
    required var String lyricWord,
    required var String furigana,
    var int furiganaGroupLength = 1,
    @override
  var double nextTime = double.infinity,
  }) implements TimedEntry {
  static Map<String, dynamic> toJson(WordEntry value) => {
    'start': value.start,
    'duration': value.duration,
    'lyricWord': value.lyricWord,
    'furigana': value.furigana,
    'furiganaGroupLength': value.furiganaGroupLength,
  };
}

class const ParsedLyricModel({required final List<LyricEntry<dynamic>>? parsedLrc, required final String type});

class const Get4NetLrcModel({
    required final String? lrc,
    required final String? verbatimLrc,
    required final String? translate,
    required final String type,
  });

class const SearchLrcModel({
    required final String title,
    required final String artist,
    required final dynamic id,
    required final Get4NetLrcModel? lyric,
  });

abstract class LyricFormat() {
  static const qrc = '.qrc';
  static const yrc = '.yrc';
  static const krc = '.krc';
  static const lrc = '.lrc';
  static const byWordLrc = '.byWordLrc';
}
