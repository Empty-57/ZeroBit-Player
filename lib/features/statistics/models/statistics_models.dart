import '../../../core/storage/models/music_cache_model.dart';

/// 日期键工具。统一走本地时区，保证写入与聚合用的是同一套键。
abstract class StatKeys() {
  static String _two(int v) => v.toString().padLeft(2, '0');

  /// `yyyy-MM-dd`
  static String day(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';

  /// `yyyy-MM`
  static String month(DateTime d) => '${d.year}-${_two(d.month)}';

  /// 把日期归一到当天零点，便于做天数差与连续性判断
  static DateTime atMidnight(DateTime d) => DateTime(d.year, d.month, d.day);

  /// 本周周一零点；热力图与周视图共用同一个周起点
  static DateTime mondayOf(DateTime d) =>
      atMidnight(d).subtract(Duration(days: d.weekday - 1));
}

/// 热力图中的一格
class const HeatmapCell({
    required final DateTime date,
    required final int playedCount,
    required final double playedTime,
    /// 0 表示无记录，1~4 为由当期最大值分出的强度档
  required final int level,
    /// 是否是未来日期（本周尚未到来的格子，渲染为占位）
  required final bool isFuture,
  });

/// 最近 N 周的热力图数据，按周分列、周一起算
class const HeatmapData({
    /// 外层为周（最早的一周在前），内层固定 7 天（周一 → 周日）
  required final List<List<HeatmapCell>> weeks,
    required final int maxCount,
    required final int totalCount,
  }) {
  static const HeatmapData empty = HeatmapData(
    weeks: [],
    maxCount: 0,
    totalCount: 0,
  );
}

/// 收听习惯概览指标
class const ListeningHabits({
    /// 播放次数最多的小时（0~23），无数据时为 -1
  required final int peakHour,
    /// 峰值小时的播放次数
  required final int peakHourCount,
    /// 日均播放数，以「有记录的天数」为分母
  required final double dailyAverage,
    /// 最长连续听歌天数
  required final int longestStreak,
    /// 播放次数最多的日期，无数据时为 null
  required final DateTime? busiestDate,
    required final int busiestDateCount,
    /// 统计覆盖的有记录天数
  required final int activeDays,
  }) {
  static const ListeningHabits empty = ListeningHabits(
    peakHour: -1,
    peakHourCount: 0,
    dailyAverage: 0,
    longestStreak: 0,
    busiestDate: null,
    busiestDateCount: 0,
    activeDays: 0,
  );
}

/// 本月最常听的歌
class const MonthlyTopSong({
    required final String title,
    required final String artist,
    required final int playedCount,
    required final double playedTime,
    /// 曲库中对应的元数据，为 null 时说明文件已不在库里（仅用标题兜底显示）
  required final MusicCache? metadata,
  });

/// 本月最常听的艺术家
class const MonthlyTopArtist({
    required final String artist,
    required final int playedCount,
    required final double playedTime,
    /// 该艺术家本月听过的曲目数
  required final int songCount,
    /// 该艺术家在曲库中的全部曲目路径，用于跳转艺术家详情页
  required final List<String> pathList,
  });

/// 本月强调区数据
class const MonthlyHighlight({required final MonthlyTopSong? topSong, required final MonthlyTopArtist? topArtist}) {
  static const MonthlyHighlight empty = MonthlyHighlight(
    topSong: null,
    topArtist: null,
  );
}
