import 'package:flutter_test/flutter_test.dart';
import 'package:zerobit_player/features/lyrics/models/lyric_model.dart';
import 'package:zerobit_player/features/lyrics/parsers/furigana_alignment.dart';
import 'package:zerobit_player/features/lyrics/parsers/japanese_analyzer.dart';

WordEntry _word(String text, {double start = 0, double duration = 0.5}) {
  return WordEntry(
    start: start,
    duration: duration,
    lyricWord: text,
    furigana: '',
  );
}

void main() {
  group('toHalfWidth', () {
    test('转换全角英数符号与空格并保留普通字符', () {
      expect(toHalfWidth('ＡＢＣ　１２３！？'), 'ABC 123!?');
      expect(toHalfWidth('日本語テスト'), '日本語テスト');
    });
  });

  group('extractInlineFurigana', () {
    test('提取跨时间块的全角假名标注并延伸前词时长', () {
      final words = [
        _word('音', start: 1.0, duration: 0.4),
        _word('（お', start: 1.4, duration: 0.2),
        _word('と）', start: 1.6, duration: 0.2),
        _word('を', start: 1.8, duration: 0.3),
      ];

      final extracted = extractInlineFurigana(words);
      expect(extracted, isTrue);
      expect(words.map((w) => w.lyricWord).toList(), ['音', 'を']);
      expect(words[0].furigana, 'おと');
      expect(words[0].duration, closeTo(0.8, 1e-6));
      expect(words[0].nextTime, 1.8);
    });

    test('提取半角括号假名但保留非假名括号说明', () {
      final rubyWords = [_word('風(かぜ)')];
      expect(extractInlineFurigana(rubyWords), isTrue);
      expect(rubyWords.single.lyricWord, '風');
      expect(rubyWords.single.furigana, 'かぜ');

      final liveWords = [_word('声(live)')];
      expect(extractInlineFurigana(liveWords), isFalse);
      expect(liveWords.single.lyricWord, '声(live)');
    });
  });

  group('alignJapaneseFurigana', () {
    test('分离送假名、跳过分隔符并合并跨时间块复合词', () {
      final words = [
        _word('走'),
        _word('る'),
        _word(' '),
        _word('未'),
        _word('来'),
      ];
      const phonemes = [
        JapanesePhoneticModel(
          text: '走る',
          yomi: 'ハシル',
          isPhraseStart: true,
        ),
        JapanesePhoneticModel(
          text: '未来',
          yomi: 'ミライ',
          isPhraseStart: true,
        ),
      ];

      alignJapaneseFurigana(words, phonemes);
      expect(words[0].furigana, 'はし');
      expect(words[0].furiganaGroupLength, 1);
      expect(words[1].furigana, '');
      expect(words[3].furigana, 'みらい');
      expect(words[3].furiganaGroupLength, 2);
    });

    test('不覆盖已有的歌词文件人工注音', () {
      final words = [
        WordEntry(
          start: 0,
          duration: 0.5,
          lyricWord: '空',
          furigana: 'そら',
        ),
      ];
      const phonemes = [
        JapanesePhoneticModel(text: '空', yomi: 'から', isPhraseStart: true),
      ];

      alignJapaneseFurigana(words, phonemes);
      expect(words.single.furigana, 'そら');
    });
  });

  group('canRefinePhonemes & refinePhonemes', () {
    test('仅在单字读音拼接与整词一致时采纳细化结果', () {
      const whole = [
        JapanesePhoneticModel(
          text: '未来',
          yomi: 'みらい',
          isPhraseStart: true,
        ),
      ];
      const monoOk = [
        JapanesePhoneticModel(text: '未', yomi: 'み', isPhraseStart: true),
        JapanesePhoneticModel(text: '来', yomi: 'らい', isPhraseStart: false),
      ];
      const monoMismatch = [
        JapanesePhoneticModel(text: '未', yomi: 'み', isPhraseStart: true),
        JapanesePhoneticModel(text: '来', yomi: 'くる', isPhraseStart: false),
      ];

      expect(canRefinePhonemes(whole), isTrue);
      expect(refinePhonemes(whole, monoOk), hasLength(2));
      expect(refinePhonemes(whole, monoMismatch), equals(whole));
    });
  });
}
