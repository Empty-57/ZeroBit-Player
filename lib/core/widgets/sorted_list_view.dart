import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:zerobit_player/core/constants/app_routes.dart';
import 'package:zerobit_player/core/constants/operate_area.dart';
import 'package:zerobit_player/core/theme/style_manager.dart';
import 'package:zerobit_player/core/widgets/app_empty_state.dart';
import 'package:zerobit_player/core/widgets/app_interaction_widget.dart';
import 'package:zerobit_player/core/widgets/covers.dart';
import 'package:zerobit_player/features/library/controller/music_cache_ctrl.dart';

import '../storage/models/music_cache_model.dart';
import 'app_button/app_button.dart';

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

/// 视图类型：专辑 or 艺术家
enum _ViewType() {
  album,
  artist,
}

/// 列表行用到的文本样式
typedef _TileStyles = ({TextStyle title, TextStyle sub});

/// 按首字母分组、带右侧字母索引的网格列表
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
    if (oldWidget.sections != widget.sections && _lastAvailableWidth > 0) {
      _recalculateOffsets(
        availableWidth: _lastAvailableWidth,
        isAlbum: _viewType == _ViewType.album,
      );
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _letterOffsets.clear();
    super.dispose();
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

  @override
  Widget build(BuildContext context) {
    final isAlbum = _viewType == _ViewType.album;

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
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final maxWidth = constraints.maxWidth;
                      if (_lastAvailableWidth != maxWidth) {
                        _lastAvailableWidth = maxWidth;
                        _recalculateOffsets(
                          availableWidth: maxWidth,
                          isAlbum: isAlbum,
                        );
                      }
                      return _buildGrid(isAlbum);
                    },
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                _LetterIndexer(
                  letters: [for (final s in widget.sections) s.letter],
                  onTap: _scrollToLetter,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Column(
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

    return NotificationListener<ScrollEndNotification>(
      onNotification: _onScrollEnd,
      child: CustomScrollView(
        scrollCacheExtent: ScrollCacheExtent.pixels(tileHeight * 2),
        controller: _scrollController,
        slivers: [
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
            SliverGrid(
              gridDelegate: gridDelegate,
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final item = section.items[index];
                  final coverMusic = item.paths.isNotEmpty
                      ? widget.itemsMap[item.paths.first]
                      : null;
                  return isAlbum
                      ? _AlbumTile(
                          item: item,
                          coverMusic: coverMusic,
                          styles: _tileStyles,
                          onTap: () => _navigateTo(item),
                        )
                      : _ArtistTile(
                          item: item,
                          coverMusic: coverMusic,
                          styles: _tileStyles,
                          onTap: () => _navigateTo(item),
                        );
                },
                childCount: section.items.length,
                addAutomaticKeepAlives: false,
              ),
            ),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: _bottomInset)),
        ],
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
                  Text('共 ${item.paths.length} 首', style: styles.sub),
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
                  Text('共 ${item.paths.length} 首', style: styles.sub),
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
