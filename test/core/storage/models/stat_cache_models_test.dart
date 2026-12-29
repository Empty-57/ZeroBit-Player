import 'package:flutter_test/flutter_test.dart';
import 'package:zerobit_player/core/storage/models/daily_stat_cache_model.dart';
import 'package:zerobit_player/core/storage/models/monthly_song_cache_model.dart';
import 'package:zerobit_player/core/utils/func_extension.dart';

void main() {
  group('DailyStatCache', () {
    test('empty 初始化 24 个小时槽且均为 0', () {
      final stat = DailyStatCache.empty('2026-12-26');
      expect(stat.dayKey, '2026-12-26');
      expect(stat.playedCount, 0);
      expect(stat.playedTime, 0.0);
      expect(stat.hourCounts, List<int>.filled(DailyStatCache.hourSlots, 0));
      expect(stat.hourTimes, List<double>.filled(DailyStatCache.hourSlots, 0.0));
    });

    test('accumulate 返回新实例并正确处理小时槽边界与计数开关', () {
      final initial = DailyStatCache.empty('2026-12-26');
      final afterFirst = initial.accumulate(
        hour: -1,
        deltaTime: 30.5,
        countPlay: true,
      );
      final afterSecond = afterFirst.accumulate(
        hour: 99,
        deltaTime: 12.0,
        countPlay: false,
      );

      // 原对象不应被原地修改
      expect(initial.playedCount, 0);
      expect(initial.hourCounts[0], 0);
      expect(initial.hourTimes[0], 0.0);

      expect(afterFirst.playedCount, 1);
      expect(afterFirst.playedTime, 30.5);
      expect(afterFirst.hourCounts[0], 1);
      expect(afterFirst.hourTimes[0], 30.5);

      expect(afterSecond.playedCount, 1);
      expect(afterSecond.playedTime, 42.5);
      expect(afterSecond.hourCounts[23], 0);
      expect(afterSecond.hourTimes[23], 12.0);
    });
  });

  group('MonthlySongCache', () {
    test('storageKey 与 buildKey 一致且 accumulate 不修改原对象', () {
      const path = r'D:\Music\song.flac';
      const item = MonthlySongCache(
        monthKey: '2026-12',
        path: path,
        title: '晴天',
        artist: '周杰伦',
        playedCount: 2,
        playedTime: 400.0,
      );

      expect(
        item.storageKey,
        MonthlySongCache.buildKey(monthKey: '2026-12', path: path),
      );
      expect(item.storageKey, '2026-12|${path.hashHex}');

      final updated = item.accumulate(deltaTime: 120.5, countPlay: true);
      expect(item.playedCount, 2);
      expect(item.playedTime, 400.0);
      expect(updated.playedCount, 3);
      expect(updated.playedTime, 520.5);
    });
  });
}
