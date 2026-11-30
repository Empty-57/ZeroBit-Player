import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:signals/signals_flutter.dart';
import 'package:zerobit_player/core/constants/app_routes.dart';
import 'package:zerobit_player/core/constants/operate_area.dart';
import 'package:zerobit_player/core/theme/style_manager.dart';
import 'package:zerobit_player/core/widgets/app_card.dart';
import 'package:zerobit_player/core/widgets/app_empty_state.dart';
import 'package:zerobit_player/core/widgets/covers.dart';
import 'package:zerobit_player/features/player/controller/audio_ctrl.dart';
import 'package:zerobit_player/features/statistics/controller/statistics_ctrl.dart';
import 'package:zerobit_player/features/statistics/widgets/stat_surface.dart';
import 'package:zerobit_player/features/statistics/widgets/statistics_constant.dart';

import '../../../core/utils/format_time.dart';
import '../models/statistics_models.dart';
import 'listening_heatmap.dart';

/// 收听习惯页
class const ListeningHabitsView({super.key}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final controller = StatisticsController.instance;

    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: StatisticsLayout.listBottomInset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.xl,
        children: [
          SignalBuilder(
            builder: (_) => _MonthlyHighlightRow(
              highlight: controller.monthlyHighlight.value,
            ),
          ),
          SignalBuilder(
            builder: (_) => _HeatmapCard(data: controller.heatmap.value),
          ),
          SignalBuilder(
            builder: (_) => _HabitMetricsRow(habits: controller.habits.value),
          ),
        ],
      ),
    );
  }
}

/// 本月最常听的歌与艺术家
class const _MonthlyHighlightRow({required final MonthlyHighlight highlight})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final song = highlight.topSong;
    final artist = highlight.topArtist;

    if (song == null && artist == null) {
      return const AppCard(
        child: AppEmptyState(
          text: '本月还没有收听记录',
          icon: PhosphorIconsLight.calendarBlank,
          dense: true,
        ),
      );
    }

    return Row(
      crossAxisAlignment: .center,
      spacing: AppSpacing.lg,
      children: [
        if (song != null) Expanded(child: _TopSongCard(song: song)),
        if (artist != null) Expanded(child: _TopArtistCard(artist: artist)),
      ],
    );
  }
}

class const _TopSongCard({required final MonthlyTopSong song})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final metadata = song.metadata;

    return _HighlightShell(
      badge: '本月最常听',
      badgeIcon: PhosphorIconsFill.musicNotes,
      onTap: metadata == null
          ? null
          : () => AudioController.instance.audioPlay(metadata: metadata),
      leading: metadata == null
          ? const _FallbackSquare(icon: PhosphorIconsLight.musicNote)
          : LoadLocalOrNetCover(
              music: metadata,
              size: AppSize.coverMd,
              borderRadius: AppRadius.smAll,
            ),
      title: song.title,
      subtitle: song.artist,
      trailing: _CountBadge(
        count: song.playedCount,
        detail: formatTimeDHMS(song.playedTime.toInt()),
      ),
    );
  }
}

class const _TopArtistCard({required final MonthlyTopArtist artist})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final name = artist.artist;
    final initial = name.isEmpty ? '?' : name.characters.first.toUpperCase();

    return _HighlightShell(
      badge: '最常听艺术家',
      badgeIcon: PhosphorIconsFill.userSound,
      onTap: artist.pathList.isEmpty
          ? null
          : () => context.push(
              AppRoutes.details,
              extra: {
                'pathList': artist.pathList,
                'title': name,
                'operateArea': OperateArea.artistDetails,
              },
            ),
      leading: Container(
        width: AppSize.coverMd,
        height: AppSize.coverMd,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: colorScheme.primaryContainer.withValues(
            alpha: AppAlpha.surfaceStrong,
          ),
          borderRadius: AppRadius.smAll,
        ),
        child: Text(
          initial,
          style: context.createTextStyle(
            size: AppFontSize.subtitle,
            weight: FontWeight.w700,
            color: colorScheme.onPrimaryContainer,
          ),
        ),
      ),
      title: name,
      subtitle: '听过 ${artist.songCount} 首',
      trailing: _CountBadge(
        count: artist.playedCount,
        detail: formatTimeDHMS(artist.playedTime.toInt()),
      ),
    );
  }
}

/// 两张强调卡共用的外壳
class const _HighlightShell({
  required final String badge,
  required final IconData badgeIcon,
  required final Widget leading,
  required final String title,
  required final String subtitle,
  required final Widget trailing,
  final VoidCallback? onTap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return AppCard(
      emphasized: true,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpacing.lg,
        children: [
          StatPill(text: badge, icon: badgeIcon),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            spacing: AppSpacing.lg,
            children: [
              leading,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: AppSpacing.xs,
                  children: [
                    Text(
                      title,
                      style: context.createTextStyle(
                        size: AppFontSize.lg,
                        weight: FontWeight.w700,
                      ),
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      subtitle,
                      style: context.createTextStyle(
                        size: AppFontSize.sm,
                        opacity: AppAlpha.textSecondary,
                      ),
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              trailing,
            ],
          ),
        ],
      ),
    );
  }
}

class const _CountBadge({
  required final int count,
  required final String detail,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      spacing: AppSpacing.xxs,
      children: [
        Text(
          '$count',
          style: context.createTextStyle(
            size: AppFontSize.xxl,
            weight: FontWeight.w700,
            color: colorScheme.primary,
          ),
        ),
        Text(
          '次 · $detail',
          style: context.createTextStyle(
            size: AppFontSize.xs,
            opacity: AppAlpha.textTertiary,
          ),
          maxLines: 1,
          softWrap: false,
        ),
      ],
    );
  }
}

class const _FallbackSquare({required final IconData icon})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      width: AppSize.coverMd,
      height: AppSize.coverMd,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(
          alpha: AppAlpha.surface,
        ),
        borderRadius: AppRadius.smAll,
      ),
      child: Icon(
        icon,
        size: AppIconSize.lg,
        color: colorScheme.onSurfaceVariant,
      ),
    );
  }
}

/// 热力图卡
class const _HeatmapCard({required final HeatmapData data})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpacing.lg,
        children: [
          StatSectionHeader(
            title: '近期活跃度',
            caption: '共 ${data.totalCount} 次',
            trailing: const HeatmapLegend(),
          ),
          if (data.totalCount == 0)
            const AppEmptyState(
              text: '最近还没有收听记录',
              icon: PhosphorIconsLight.calendarBlank,
              dense: true,
            )
          else
            ListeningHeatmap(data: data),
        ],
      ),
    );
  }
}

/// 习惯指标
class const _HabitMetricsRow({required final ListeningHabits habits})
    extends StatelessWidget {
  static String _formatHourRange(int hour) {
    if (hour < 0) return '—';
    final from = hour.toString().padLeft(2, '0');
    final to = ((hour + 1) % 24).toString().padLeft(2, '0');
    return '$from:00–$to:00';
  }

  @override
  Widget build(BuildContext context) {
    final busiest = habits.busiestDate;

    final metrics =
        <({String label, String value, String hint, IconData icon})>[
          (
            label: '常听时段',
            value: _formatHourRange(habits.peakHour),
            hint: habits.peakHourCount > 0
                ? '${habits.peakHourCount} 次'
                : '暂无数据',
            icon: PhosphorIconsLight.clockAfternoon,
          ),
          (
            label: '日均播放',
            value: habits.dailyAverage > 0
                ? habits.dailyAverage.toStringAsFixed(1)
                : '—',
            hint: '按 ${habits.activeDays} 个活跃日',
            icon: PhosphorIconsLight.chartLineUp,
          ),
          (
            label: '最长连续',
            value: habits.longestStreak > 0 ? '${habits.longestStreak} 天' : '—',
            hint: '连续收听天数',
            icon: PhosphorIconsLight.flame,
          ),
          (
            label: '最多播放',
            value: busiest == null ? '—' : '${busiest.month}/${busiest.day}',
            hint: habits.busiestDateCount > 0
                ? '${habits.busiestDateCount} 次'
                : '暂无数据',
            icon: PhosphorIconsLight.calendarStar,
          ),
        ];

    return SizedBox(
      height: StatisticsLayout.metricTileHeight,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.lg,
        children: [
          for (final m in metrics)
            Expanded(
              child: _MetricTile(
                label: m.label,
                value: m.value,
                hint: m.hint,
                icon: m.icon,
              ),
            ),
        ],
      ),
    );
  }
}

/// 指标卡
class const _MetricTile({
  required final String label,
  required final String value,
  required final String hint,
  required final IconData icon,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            spacing: AppSpacing.sm,
            children: [
              Icon(
                icon,
                size: AppIconSize.xs,
                color: colorScheme.onSurfaceVariant,
              ),
              Text(
                label,
                style: context.createTextStyle(
                  size: AppFontSize.sm,
                  opacity: AppAlpha.textSecondary,
                ),
              ),
            ],
          ),
          Text(
            value,
            style: context.createTextStyle(
              size: AppFontSize.xl,
              weight: FontWeight.w700,
              tabularFigures: true,
            ),
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
          ),
          Text(
            hint,
            style: context.createTextStyle(
              size: AppFontSize.xs,
              opacity: AppAlpha.textTertiary,
            ),
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}
