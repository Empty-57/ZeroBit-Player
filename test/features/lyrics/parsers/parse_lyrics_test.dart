import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zerobit_player/features/lyrics/models/lyric_model.dart';
import 'package:zerobit_player/features/lyrics/parsers/krc_decryptor.dart';
import 'package:zerobit_player/features/lyrics/parsers/krc_extract_decode.dart';
import 'package:zerobit_player/features/lyrics/parsers/parse_lyrics.dart';

String _encodeMockKrc(String plainText) {
  const key = <int>[
    64,
    71,
    97,
    119,
    94,
    50,
    116,
    71,
    81,
    54,
    49,
    45,
    206,
    210,
    110,
    105,
  ];
  final compressed = zlib.encode(utf8.encode(plainText));
  final payload = <int>[
    0x6b,
    0x72,
    0x63,
    0x31,
    for (int i = 0; i < compressed.length; i++) compressed[i] ^ key[i % 16],
  ];
  return base64Encode(payload);
}

void main() {
  group('detectLrcType', () {
    test('正确识别逐行、逐字、增强与未知类型', () {
      expect(detectLrcType('[00:01.00]你好\n[00:02.00]世界'), LrcType.lineByLine);
      expect(
        detectLrcType('[00:01.00]你[00:01.50]好[00:02.00]呀'),
        LrcType.wordByWord,
      );
      expect(
        detectLrcType('[00:01.00]<00:01.00>你<00:01.50>好<00:02.00>呀'),
        LrcType.enhanced,
      );
      expect(detectLrcType('无时间戳文本'), LrcType.unknown);
    });
  });

  group('JapaneseDetector', () {
    test('识别假名、汉字及 15% 日文歌阈值', () {
      expect(JapaneseDetector.hasKana('あい'), isTrue);
      expect(JapaneseDetector.hasKana('你好'), isFalse);
      expect(JapaneseDetector.hasKanji('東京'), isTrue);
      expect(JapaneseDetector.hasKanji('hello'), isFalse);

      final jpSong = [
        LyricEntry<String>(start: 0, lyricText: '君の名は'),
        LyricEntry<String>(start: 1, lyricText: 'Hello'),
        LyricEntry<String>(start: 2, lyricText: 'World'),
        LyricEntry<String>(start: 3, lyricText: 'Test'),
      ];
      expect(JapaneseDetector.isJapaneseSong(jpSong), isTrue);
      expect(
        JapaneseDetector.shouldAnnotateLine(
          entry: LyricEntry<String>(start: 0, lyricText: '日本語'),
          isSongJapanese: true,
        ),
        isTrue,
      );
      expect(
        JapaneseDetector.shouldAnnotateLine(
          entry: LyricEntry<String>(start: 0, lyricText: 'english'),
          isSongJapanese: true,
        ),
        isFalse,
      );
    });
  });

  group('parseLrc', () {
    test('空输入返回 null', () async {
      expect(await parseLrc(lyricData: null), isNull);
      expect(await parseLrc(lyricData: ''), isNull);
    });

    test('解析逐行 LRC、nextTime 与单行 " / " 翻译拆分', () async {
      const lrc = '[00:01.00]第一句 / First\n[00:05.50]第二句\n';
      final result = await parseLrc(lyricData: lrc);

      expect(result, isNotNull);
      expect(result, hasLength(2));
      expect(result![0].start, 1.0);
      expect(result[0].nextTime, 5.5);
      expect(result[0].lyricText, '第一句');
      expect(result[0].translate, 'First');
      expect(result[1].nextTime, double.infinity);
    });

    test('解析两行同时间戳 [原文 + 翻译]', () async {
      const lrc = '[00:02.00]原文\n[00:02.00]翻译\n';
      final result = await parseLrc(lyricData: lrc);

      expect(result, hasLength(1));
      expect(result![0].lyricText, '原文');
      expect(result[0].translate, '翻译');
    });

    test('解析三行同时间戳 [注音 + 原文 + 翻译]', () async {
      const lrc = '[00:02.00]ni hao\n[00:02.00]你好\n[00:02.00]Hello\n';
      final result = await parseLrc(lyricData: lrc);

      expect(result, hasLength(1));
      expect(result![0].roma, 'ni hao');
      expect(result[0].lyricText, '你好');
      expect(result[0].translate, 'Hello');
    });

    test('提取逐行 LRC 中的行内假名标注', () async {
      const lrc = '[00:01.00]音(おと)を聴く\n';
      final result = await parseLrc(lyricData: lrc);

      expect(result, hasLength(1));
      expect(result![0].lyricText, '音を聴く');
      expect(result[0].furiganaWords, isNotNull);
      expect(result[0].furiganaWords!.first.furigana, 'おと');
    });

    test('解析增强型 LRC 为逐字 WordEntry 列表', () async {
      const lrc =
          '[00:01.00]<00:01.00>你<00:01.50>好<00:02.00>呀\n[00:04.00]<00:04.00>再<00:04.50>见<00:05.00>啦';
      final result = await parseLrc(lyricData: lrc);

      expect(result, hasLength(2));
      final words = result![0].lyricText as List<WordEntry>;
      expect(words.map((w) => w.lyricWord).toList(), ['你', '好', '呀']);
      expect(words[0].start, 1.0);
      expect(words[0].duration, closeTo(0.5, 1e-6));
      expect(words[0].nextTime, 1.5);
    });
  });

  group('parseKaraOkLyric', () {
    test('解析 QRC 并按时间匹配外部翻译', () async {
      const qrc = '[1000,2000]你(1000,500)好(1500,500)\n';
      const ts = '[00:01.00]Hello\n';
      final result = await parseKaraOkLyric(
        lyricData: qrc,
        lyricDataTs: ts,
        type: LyricFormat.qrc,
      );

      expect(result, hasLength(1));
      final words = result![0].lyricText as List<WordEntry>;
      expect(words.map((w) => w.lyricWord).toList(), ['你', '好']);
      expect(words[0].start, 1.0);
      expect(words[0].duration, 0.5);
      expect(result[0].translate, 'Hello');
    });

    test('解析 KRC 并合并 JSON 格式翻译与注音', () async {
      const krc = '[1000,2000]<0,500,0>你<500,500,0>好\n';
      final langJson = jsonEncode({
        'content': [
          {
            'type': 1,
            'lyricContent': [
              ['Hello'],
            ],
          },
          {
            'type': 0,
            'lyricContent': [
              ['ni ', 'hao'],
            ],
          },
        ],
      });

      final result = await parseKaraOkLyric(
        lyricData: krc,
        lyricDataTs: langJson,
        type: LyricFormat.krc,
      );

      expect(result, hasLength(1));
      final words = result![0].lyricText as List<WordEntry>;
      expect(words[0].start, 1.0);
      expect(words[1].start, 1.5);
      expect(result[0].translate, 'Hello');
      expect(result[0].roma, 'ni hao');
    });

    test('解析 YRC 逐字时间戳', () async {
      const yrc = '[1000,2000](1000,400,0)你(1400,600,0)好\n';
      final result = await parseKaraOkLyric(
        lyricData: yrc,
        type: LyricFormat.yrc,
      );

      expect(result, hasLength(1));
      final words = result![0].lyricText as List<WordEntry>;
      expect(words.map((w) => w.lyricWord).toList(), ['你', '好']);
      expect(words[0].duration, 0.4);
      expect(words[1].duration, 0.6);
    });
  });

  group('KRC 解密与 language 提取', () {
    test('krcDecrypt 正确解密带 4 字节头的压缩异或数据', () {
      const expected = '[1000,500]<0,500,0>你好';
      final encoded = _encodeMockKrc(expected);
      expect(krcDecrypt(encoded), expected);
    });

    test('krcExtractAndDecodeLanguage 正确提取 Base64 内容', () {
      const raw = '{"content":[]}';
      final b64 = base64Encode(utf8.encode(raw));
      expect(krcExtractAndDecodeLanguage('[language:$b64]'), raw);
      expect(krcExtractAndDecodeLanguage('[00:01.00]无语言标签'), isNull);
      expect(krcExtractAndDecodeLanguage(null), isNull);
    });
  });
}
