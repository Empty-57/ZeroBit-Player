import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:zerobit_player/core/constants/app_routes.dart';
import 'package:zerobit_player/core/constants/operate_area.dart';
import 'package:zerobit_player/core/constants/set_constants.dart';
import 'package:zerobit_player/core/storage/models/music_cache_model.dart';
import 'package:zerobit_player/core/theme/style_manager.dart';
import 'package:zerobit_player/core/utils/format_time.dart';
import 'package:zerobit_player/core/widgets/app_button/app_button.dart';
import 'package:zerobit_player/core/widgets/app_empty_state.dart';
import 'package:zerobit_player/core/widgets/app_interaction_widget.dart';
import 'package:zerobit_player/core/widgets/covers.dart';
import 'package:zerobit_player/features/library/controller/music_cache_ctrl.dart';
import 'package:zerobit_player/features/setting/controller/setting_ctrl.dart';

const double _albumTileWidth = 180.0;
const double _albumTileHeight = 230.0;

const double _artistTileWidth = 240.0;
const double _artistTileHeight = 72.0;

const double _tileSpacing = AppSpacing.lg;

/// 首字母分组标题占的高度。[_recalculateOffsets] 依赖它推算跳转位置
const double _sectionHeaderHeight = 54.0;

/// 列表底部留白
const double _bottomInset = 128.0;

/// 右侧首字母索引条
const double _indexerWidth = 24.0;
const double _indexerItemHeight = 22.0;
const double _indexerBottomInset = 64.0;

const Duration _scrollToLetterDuration = Duration(milliseconds: 250);

/// 右上角排序操作栏尺寸（与歌曲列表操作栏视觉对齐）
const double _actionHeight = 42.0;
const double _actionGroupPadding = AppSpacing.xxs;
const double _groupedActionHeight =
    _actionHeight - _actionGroupPadding * 2 + AppSize.hairline * 2;
const double _sortButtonWidth = 128.0;
const double _sortMenuWidth = 124.0;
const double _headerRightGap = AppSpacing.xl - AppSpacing.xs;

/// 视图类型：专辑 or 艺术家
enum _ViewType() {
  album,
  artist,
}

/// 列表行用到的文本样式
typedef _TileStyles = ({TextStyle title, TextStyle sub});

/// 支持排序、升/降序与可选首字母分组的专辑/艺术家网格列表
class const SortedListView({
  super.key,
  required final String title,
  required final String subTitle,
  required final List<MusicLetterSection> sections,
  required final String toRoute,
  required final Map<String, MusicCache> itemsMap,
  required final double? Function({
    required String route,
    bool rw,
    double? offset,
  })
  rwScrollOffset,
  required final int sortType,
  required final bool isReverse,
  required final bool groupByLetter,
  required final ValueChanged<int> onSortTypeChanged,
  required final ValueChanged<bool> onReverseChanged,
  required final ValueChanged<bool> onGroupByLetterChanged,
}) extends StatefulWidget {
  @override
  State<SortedListView> createState() => _SortedListViewState();
}

class _SortedListViewState() extends State<SortedListView> {
  late final ScrollController _scrollController;

  /// 每个首字母在滚动视图中的绝对像素位置
  final Map<String, double> _letterOffsets = {};

  late _TileStyles _tileStyles;
  late TextStyle _letterTitleStyle;

  double _lastAvailableWidth = 0;

  _ViewType get _viewType => widget.toRoute == AppRoutes.albumDetails
      ? _ViewType.album
      : _ViewType.artist;

  bool get _isGrouped =>
      widget.groupByLetter && widget.sortType == GroupSortType.name;

  @override
  void initState() {
    super.initState();
    final initialOffset =
        widget.rwScrollOffset(route: widget.toRoute, rw: true) ?? 0.0;
    _scrollController = ScrollController(initialScrollOffset: initialOffset);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _letterTitleStyle = context.createTextStyle(
      size: AppFontSize.xl,
      weight: FontWeight.w600,
    );
    _tileStyles = (
      title: context.createTextStyle(size: AppFontSize.md),
      sub: context.createTextStyle(
        size: AppFontSize.sm,
        opacity: AppAlpha.textTertiary,
      ),
    );
  }

  @override
  void didUpdateWidget(covariant SortedListView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final sortChanged =
        oldWidget.sortType != widget.sortType ||
        oldWidget.isReverse != widget.isReverse ||
        oldWidget.groupByLetter != widget.groupByLetter;

    if (sortChanged) {
      // 切换排序或分组模式时回到顶部，避免停留在旧布局的空白位置
      widget.rwScrollOffset(route: widget.toRoute, rw: false, offset: 0.0);
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(0.0);
      }
    }

    final oldIsGrouped =
        oldWidget.groupByLetter && oldWidget.sortType == GroupSortType.name;
    if ((oldWidget.sections != widget.sections || oldIsGrouped != _isGrouped) &&
        _lastAvailableWidth > 0) {
      _syncOffsets(availableWidth: _lastAvailableWidth);
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _letterOffsets.clear();
    super.dispose();
  }

  void _syncOffsets({required double availableWidth}) {
    if (!_isGrouped) {
      _letterOffsets.clear();
      return;
    }
    _recalculateOffsets(
      availableWidth: availableWidth,
      isAlbum: _viewType == _ViewType.album,
    );
  }

  /// 纯数学推算每个首字母在滚动视图里的像素位置。
  void _recalculateOffsets({
    required double availableWidth,
    required bool isAlbum,
  }) {
    _letterOffsets.clear();

    final tileWidth = isAlbum ? _albumTileWidth : _artistTileWidth;
    final tileHeight = isAlbum ? _albumTileHeight : _artistTileHeight;

    final crossAxisCount = (availableWidth / (tileWidth + _tileSpacing))
        .ceil()
        .clamp(1, 1 << 20);

    double offset = 0.0;
    for (final section in widget.sections) {
      _letterOffsets[section.letter] = offset;

      final rows = (section.items.length / crossAxisCount).ceil();
      final gridHeight = rows > 0
          ? rows * tileHeight + (rows - 1) * _tileSpacing
          : 0.0;

      offset += _sectionHeaderHeight + gridHeight;
    }
  }

  void _scrollToLetter(String letter) {
    final targetOffset = _letterOffsets[letter];
    if (targetOffset == null || !_scrollController.hasClients) return;

    _scrollController.animateTo(
      targetOffset.clamp(0.0, _scrollController.position.maxScrollExtent),
      duration: _scrollToLetterDuration,
      curve: AppCurve.standard,
    );
  }

  bool _onScrollEnd(ScrollEndNotification notification) {
    widget.rwScrollOffset(
      route: widget.toRoute,
      rw: false,
      offset: notification.metrics.pixels,
    );
    // false = 继续冒泡
    return false;
  }

  void _navigateTo(MusicGrouped item) {
    context.push(
      AppRoutes.details,
      extra: {
        'pathList': item.paths,
        'title': item.name,
        'operateArea': _viewType == _ViewType.album
            ? OperateArea.albumDetails
            : OperateArea.artistDetails,
      },
    );
  }

  String _subtitleOf(MusicGrouped item) {
    return widget.sortType == GroupSortType.duration
        ? formatTimeDHMS(item.totalDuration.round())
        : '共 ${item.paths.length} 首';
  }

  @override
  Widget build(BuildContext context) {
    final isAlbum = _viewType == _ViewType.album;
    final showIndexer = _isGrouped && widget.sections.isNotEmpty;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        AppSpacing.huge,
        AppSpacing.xs,
        AppSpacing.xl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpacing.xl,
        children: [
          _buildHeader(),
          Expanded(
            child: Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(
                      right: showIndexer ? 0.0 : _headerRightGap,
                    ),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final maxWidth = constraints.maxWidth;
                        if (_lastAvailableWidth != maxWidth) {
                          _lastAvailableWidth = maxWidth;
                          _syncOffsets(availableWidth: maxWidth);
                        }
                        return _buildGrid(isAlbum);
                      },
                    ),
                  ),
                ),
                if (showIndexer) ...[
                  const SizedBox(width: AppSpacing.xs),
                  _LetterIndexer(
                    letters: [for (final s in widget.sections) s.letter],
                    onTap: _scrollToLetter,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.only(right: _headerRightGap),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.end,
        spacing: AppSpacing.lg,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpacing.md,
              children: [
                Text(
                  widget.title,
                  style: context.createTextStyle(
                    size: AppFontSize.title,
                    weight: FontWeight.w600,
                  ),
                ),
                Text(
                  widget.subTitle,
                  style: context.createTextStyle(
                    size: AppFontSize.md,
                    opacity: AppAlpha.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          _GroupSortActionBar(
            sortType: widget.sortType,
            isReverse: widget.isReverse,
            groupByLetter: widget.groupByLetter,
            onSortTypeChanged: widget.onSortTypeChanged,
            onReverseChanged: widget.onReverseChanged,
            onGroupByLetterChanged: widget.onGroupByLetterChanged,
          ),
        ],
      ),
    );
  }

  Widget _buildGrid(bool isAlbum) {
    if (widget.sections.isEmpty) {
      return AppEmptyState(
        text: isAlbum ? '还没有专辑' : '还没有艺术家',
        icon: isAlbum
            ? PhosphorIconsLight.vinylRecord
            : PhosphorIconsLight.userFocus,
      );
    }

    final tileHeight = isAlbum ? _albumTileHeight : _artistTileHeight;
    final gridDelegate = SliverGridDelegateWithMaxCrossAxisExtent(
      maxCrossAxisExtent: isAlbum ? _albumTileWidth : _artistTileWidth,
      mainAxisExtent: tileHeight,
      crossAxisSpacing: _tileSpacing,
      mainAxisSpacing: _tileSpacing,
    );

    Widget buildSectionGrid(List<MusicGrouped> items) {
      return SliverGrid(
        gridDelegate: gridDelegate,
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            final item = items[index];
            final coverMusic = item.paths.isNotEmpty
                ? widget.itemsMap[item.paths.first]
                : null;
            final subtitle = _subtitleOf(item);
            return isAlbum
                ? _AlbumTile(
                    item: item,
                    subtitle: subtitle,
                    coverMusic: coverMusic,
                    styles: _tileStyles,
                    onTap: () => _navigateTo(item),
                  )
                : _ArtistTile(
                    item: item,
                    subtitle: subtitle,
                    coverMusic: coverMusic,
                    styles: _tileStyles,
                    onTap: () => _navigateTo(item),
                  );
          },
          childCount: items.length,
          addAutomaticKeepAlives: false,
        ),
      );
    }

    return NotificationListener<ScrollEndNotification>(
      onNotification: _onScrollEnd,
      child: CustomScrollView(
        scrollCacheExtent: ScrollCacheExtent.pixels(tileHeight * 2),
        controller: _scrollController,
        slivers: [
          if (_isGrouped)
            for (final section in widget.sections) ...[
              SliverToBoxAdapter(
                child: SizedBox(
                  height: _sectionHeaderHeight,
                  child: Align(
                    alignment: Alignment.bottomLeft,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.md),
                      child: Text(section.letter, style: _letterTitleStyle),
                    ),
                  ),
                ),
              ),
              buildSectionGrid(section.items),
            ]
          else
            buildSectionGrid(widget.sections.first.items),
          const SliverToBoxAdapter(child: SizedBox(height: _bottomInset)),
        ],
      ),
    );
  }
}

/// 右上角排序、升降序与分组切换工具栏
class const _GroupSortActionBar({
  required final int sortType,
  required final bool isReverse,
  required final bool groupByLetter,
  required final ValueChanged<int> onSortTypeChanged,
  required final ValueChanged<bool> onReverseChanged,
  required final ValueChanged<bool> onGroupByLetterChanged,
}) extends StatefulWidget {
  @override
  State<_GroupSortActionBar> createState() => _GroupSortActionBarState();
}

class _GroupSortActionBarState() extends State<_GroupSortActionBar> {
  final _menuController = MenuController();

  List<({int type, String label, IconData icon})> get _options {
    const labels = SettingController.groupSortTypeMap;
    return [
      (
        type: GroupSortType.name,
        label: labels[GroupSortType.name] ?? '',
        icon: PhosphorIconsRegular.textT,
      ),
      (
        type: GroupSortType.songCount,
        label: labels[GroupSortType.songCount] ?? '',
        icon: PhosphorIconsRegular.listNumbers,
      ),
      (
        type: GroupSortType.duration,
        label: labels[GroupSortType.duration] ?? '',
        icon: PhosphorIconsRegular.clockCountdown,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final canGroup = widget.sortType == GroupSortType.name;
    final isGrouped = canGroup && widget.groupByLetter;
    final currentLabel =
        SettingController.groupSortTypeMap[widget.sortType] ?? '名称';

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(
          alpha: AppAlpha.surfaceSubtle,
        ),
        borderRadius: AppRadius.xsAll,
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: AppAlpha.border),
          width: AppSize.hairline,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(_actionGroupPadding),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: _actionGroupPadding,
          children: [
            MenuAnchor(
              controller: _menuController,
              consumeOutsideTap: true,
              menuChildren: [
                for (final option in _options)
                  AppButton.ghost(
                    onPressed: () {
                      widget.onSortTypeChanged(option.type);
                      _menuController.close();
                    },
                    selected: widget.sortType == option.type,
                    icon: option.icon,
                    label: option.label,
                    size: .large,
                    width: _sortMenuWidth,
                    alignment: MainAxisAlignment.start,
                  ),
              ],
              child: AppButton.ghost(
                onPressed: () => _menuController.isOpen
                    ? _menuController.close()
                    : _menuController.open(),
                size: .medium,
                width: _sortButtonWidth,
                height: _groupedActionHeight,
                alignment: MainAxisAlignment.start,
                child: Row(
                  spacing: AppSpacing.xs,
                  children: [
                    const Icon(PhosphorIconsLight.funnelSimple),
                    Expanded(
                      child: Text(
                        currentLabel,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.fade,
                      ),
                    ),
                    const Icon(PhosphorIconsFill.caretDown),
                  ],
                ),
              ),
            ),
            AppButton.ghost(
              onPressed: () => widget.onReverseChanged(!widget.isReverse),
              icon: widget.isReverse
                  ? PhosphorIconsLight.arrowDown
                  : PhosphorIconsLight.arrowUp,
              tooltip: widget.isReverse ? '降序' : '升序',
              width: _groupedActionHeight,
              height: _groupedActionHeight,
              size: .large,
            ),
            AppButton.ghost(
              onPressed: canGroup
                  ? () => widget.onGroupByLetterChanged(!widget.groupByLetter)
                  : null,
              selected: isGrouped,
              icon: isGrouped
                  ? PhosphorIconsLight.textAa
                  : PhosphorIconsLight.gridFour,
              tooltip: !canGroup
                  ? '仅按名称排序时支持首字母分组'
                  : (isGrouped ? '按首字母分组' : '平铺显示'),
              width: _groupedActionHeight,
              height: _groupedActionHeight,
              size: .large,
            ),
          ],
        ),
      ),
    );
  }
}

/// 卡片外观
class const _TileShell({
  required final Widget child,
  required final String tooltip,
  required final VoidCallback onTap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return AppButton.secondary(
      onPressed: onTap,
      tooltip: tooltip,
      borderRadius: AppRadius.smAll,
      padding: const EdgeInsets.all(0),
      child: child,
    );
  }
}

class const _AlbumTile({
  required final MusicGrouped item,
  required final String subtitle,
  required final MusicCache? coverMusic,
  required final _TileStyles styles,
  required final VoidCallback onTap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return _TileShell(
      tooltip: item.name,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Hero(
            tag: item.name + OperateArea.albumDetails,
            createRectTween: (begin, end) =>
                MaterialRectArcTween(begin: begin, end: end),
            child: AspectRatio(
              aspectRatio: 1,
              child: coverMusic == null
                  ? const SizedBox.shrink()
                  : LoadLocalOrNetCover(
                      music: coverMusic!,
                      coverResolutionFlag: CoverResolutionFlag.middle,
                      size: _albumTileWidth,
                      evictOnDispose: false,
                      borderRadius: AppRadius.smAll,
                    ),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.xs,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: AppSpacing.xxs,
                children: [
                  Text(
                    item.name,
                    style: styles.title,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.fade,
                  ),
                  Text(
                    subtitle,
                    style: styles.sub,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.fade,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class const _ArtistTile({
  required final MusicGrouped item,
  required final String subtitle,
  required final MusicCache? coverMusic,
  required final _TileStyles styles,
  required final VoidCallback onTap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return _TileShell(
      tooltip: item.name,
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        spacing: AppSpacing.md,
        children: [
          Hero(
            tag: item.name + OperateArea.artistDetails,
            createRectTween: (begin, end) =>
                MaterialRectArcTween(begin: begin, end: end),
            child: SizedBox.square(
              dimension: _artistTileHeight,
              child: coverMusic == null
                  ? const SizedBox.shrink()
                  : LoadLocalOrNetCover(
                      music: coverMusic!,
                      size: _artistTileHeight,
                      evictOnDispose: false,
                      borderRadius: AppRadius.smAll,
                    ),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(right: AppSpacing.md),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: AppSpacing.xxs,
                children: [
                  Text(
                    item.name,
                    style: styles.title,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.fade,
                  ),
                  Text(
                    subtitle,
                    style: styles.sub,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.fade,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 右侧首字母索引条
class const _LetterIndexer({
  required final List<String> letters,
  required final ValueChanged<String> onTap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: _indexerWidth,
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: ListView.builder(
          padding: const EdgeInsets.only(bottom: _indexerBottomInset),
          itemCount: letters.length,
          itemExtent: _indexerItemHeight,
          itemBuilder: (context, index) => _LetterButton(
            letter: letters[index],
            onTap: () => onTap(letters[index]),
          ),
        ),
      ),
    );
  }
}

class const _LetterButton({
  required final String letter,
  required final VoidCallback onTap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return HoverBuilder(
      onPressed: onTap,
      builder: (context, hovered) => DecoratedBox(
        decoration: BoxDecoration(
          color: hovered
              ? colorScheme.primary.withValues(alpha: AppAlpha.fill)
              : null,
          borderRadius: AppRadius.xsAll,
        ),
        child: Center(
          child: Text(
            letter,
            style: context.createTextStyle(
              size: AppFontSize.xs,
              color: hovered ? colorScheme.primary : null,
              opacity: hovered ? 1.0 : AppAlpha.textSecondary,
              weight: hovered ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
      ),
    );
  }
}
