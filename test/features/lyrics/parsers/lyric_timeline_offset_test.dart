import 'package:flutter_test/flutter_test.dart';
import 'package:zerobit_player/features/lyrics/parsers/lyric_timeline_offset.dart';

void main() {
  group('parseLyricOffsetMs', () {
    test('解析正负偏移、大小写与空格，缺失返回 0', () {
      expect(parseLyricOffsetMs('[offset:500]\n[00:01.00]歌词'), 500);
      expect(parseLyricOffsetMs('[OFFSET: -1250 ]\n[00:01.00]歌词'), -1250);
      expect(parseLyricOffsetMs('[00:01.00]歌词'), 0);
      expect(parseLyricOffsetMs(''), 0);
    });
  });

  group('applyLyricOffsetTag', () {
    test('已有 offset 标签时仅替换第一处', () {
      const src = '[offset:100]\n[00:01.00]歌词\n[offset:200]';
      expect(
        applyLyricOffsetTag(src, '[offset:-500]'),
        '[offset:-500]\n[00:01.00]歌词\n[offset:200]',
      );
    });

    test('无 offset 标签时保留原换行符并插入开头', () {
      expect(
        applyLyricOffsetTag('[00:01.00]歌词\n[00:02.00]下一句', '[offset:300]'),
        '[offset:300]\n[00:01.00]歌词\n[00:02.00]下一句',
      );
      expect(
        applyLyricOffsetTag('[00:01.00]歌词\r\n[00:02.00]下一句', '[offset:300]'),
        '[offset:300]\r\n[00:01.00]歌词\r\n[00:02.00]下一句',
      );
    });
  });
}
