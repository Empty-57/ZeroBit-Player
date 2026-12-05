import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:signals/signals_flutter.dart';
import 'package:zerobit_player/core/constants/app_routes.dart';
import 'package:zerobit_player/core/constants/operate_area.dart';
import 'package:zerobit_player/core/theme/style_manager.dart';
import 'package:zerobit_player/core/widgets/app_dialog.dart';
import 'package:zerobit_player/core/widgets/app_empty_state.dart';
import 'package:zerobit_player/core/widgets/covers.dart';
import 'package:zerobit_player/core/widgets/get_snack_bar.dart';
import 'package:zerobit_player/features/library/controller/music_cache_ctrl.dart';
import 'package:zerobit_player/features/library/widgets/audio_list_view/audio_list_view_constant.dart';
import 'package:zerobit_player/features/player/controller/audio_ctrl.dart';
import 'package:zerobit_player/features/playlist/controller/user_playlist_ctrl.dart';

import '../../../core/storage/models/music_cache_model.dart';
import '../../../core/widgets/app_button/app_button.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/app_text_segmented.dart';

enum _SearchCategory() {
  songs,
  artists,
  albums,
}

/// 打开曲库搜索对话框
Future<void> showLibrarySearchDialog(BuildContext context) async {
  final details = await showDialog<Map<String, Object>>(
    barrierDismissible: true,
    context: context,
    builder: (_) => const _LibrarySearchDialog(),
  );
  if (details != null && context.mounted) {
    unawaited(context.push<void>(AppRoutes.details, extra: details));
  }
}

class const _LibrarySearchDialog() extends StatefulWidget {
  @override
  State<_LibrarySearchDialog> createState() => _LibrarySearchDialogState();
}

class _LibrarySearchDialogState() extends State<_LibrarySearchDialog> {
  final _cacheController = MusicCacheController.instance;
  late final TextEditingController _searchController;
  _SearchCategory _category = _SearchCategory.songs;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
    _cacheController.resetSearch();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Widget _buildGroupResults() {
    final isArtist = _category == _SearchCategory.artists;
    final names = isArtist
        ? _cacheController.searchArtists.value
        : _cacheController.searchAlbums.value;
    final getSongs = isArtist
        ? _cacheController.getArtistSongs
        : _cacheController.getAlbumSongs;

    return ListView.builder(
      key: ValueKey(_category),
      itemCount: names.length,
      scrollCacheExtent: const ScrollCacheExtent.pixels(
        AudioListViewSpec.itemHeight * 4,
      ),
      itemExtent: AudioListViewSpec.itemHeight,
      itemBuilder: (context, index) {
        final name = names[index];
        final paths = getSongs(name);

        Widget? coverWidget;
        if (paths.firstOrNull case final firstPath?) {
          if (_cacheController.itemsMap[firstPath] case final coverMusic?) {
            coverWidget = LoadLocalOrNetCover(
              music: coverMusic,
              size: AppSize.coverSm,
              borderRadius: AppRadius.smAll,
            );
          }
        }

        if (paths.isEmpty) return const SizedBox.shrink();

        return AppButton.ghost(
          icon: isArtist
              ? PhosphorIconsLight.userFocus
              : PhosphorIconsLight.vinylRecord,
          label: name,
          tooltip: name,
          width: double.infinity,
          alignment: MainAxisAlignment.start,
          leading: coverWidget,
          spacing: AppSpacing.md,
          onPressed: () {
            Navigator.pop(context, <String, Object>{
              'title': name,
              'pathList': paths,
              'operateArea': isArtist
                  ? OperateArea.artistDetails
                  : OperateArea.albumDetails,
            });
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      widthFactor: 0.7,
      heightFactor: 0.7,
      title: '搜索',
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.lg,
        children: [
          AppTextField(
            autofocus: true,
            controller: _searchController,
            hintText: '搜索曲名、艺术家或专辑',
            onChanged: _cacheController.onInputChangedDebounce,
            icon: PhosphorIconsLight.magnifyingGlass,
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: AppTextSegmented<_SearchCategory>(
              options: const {
                _SearchCategory.songs: '歌曲',
                _SearchCategory.artists: '艺术家',
                _SearchCategory.albums: '专辑',
              },
              value: _category,
              onChanged: (category) => setState(() => _category = category),
            ),
          ),
          Expanded(
            child: SignalBuilder(
              builder: (_) {
                final results = _cacheController.searchResult.value;
                if (results.isEmpty) {
                  return AppEmptyState(
                    text: _searchController.text.trim().isEmpty
                        ? '输入关键词开始搜索'
                        : '未找到匹配结果',
                    icon: PhosphorIconsLight.magnifyingGlass,
                  );
                }

                if (_category != _SearchCategory.songs) {
                  return _buildGroupResults();
                }
                return ListView.builder(
                  key: ValueKey(_category),
                  scrollCacheExtent: const ScrollCacheExtent.pixels(
                    AudioListViewSpec.itemHeight * 4,
                  ),
                  itemCount: results.length,
                  itemExtent: AudioListViewSpec.itemHeight,
                  addAutomaticKeepAlives: false,
                  addSemanticIndexes: false,
                  itemBuilder: (context, index) =>
                      _SearchResultRow(metadata: results[index]),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class const _SearchResultRow({required final MusicCache metadata})
    extends StatefulWidget {
  @override
  State<_SearchResultRow> createState() => _SearchResultRowState();
}

class _SearchResultRowState() extends State<_SearchResultRow> {
  final _menuController = MenuController();
  final _playListController = UserPlayListController.instance;

  void _openPlaylistMenu() {
    if (_playListController.allUserKey.isEmpty) {
      showSnackBar(type: .warning, msg: '还未创建任何歌单');
      return;
    }
    if (_menuController.isOpen) {
      _menuController.close();
    } else {
      _menuController.open();
    }
  }

  @override
  Widget build(BuildContext context) {
    final metadata = widget.metadata;
    return AppButton.ghost(
      onPressed: () =>
          AudioController.instance.searchInsert(metadata: metadata),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        spacing: AppSpacing.md,
        children: [
          LoadLocalOrNetCover(
            music: metadata,
            size: AppSize.coverSm,
            borderRadius: AppRadius.smAll,
          ),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpacing.xxs,
              children: [
                Text(
                  metadata.title,
                  style: context.createTextStyle(size: AppFontSize.md),
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  '${metadata.artist} · ${metadata.album}',
                  style: context.createTextStyle(
                    size: AppFontSize.sm,
                    opacity: AppAlpha.textTertiary,
                  ),
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          AppButton.icon(
            icon: PhosphorIconsLight.arrowBendDownRight,
            tooltip: '添加到下一首',
            onPressed: () =>
                AudioController.instance.insertNext(metadata: metadata),
          ),
          MenuAnchor(
            controller: _menuController,
            consumeOutsideTap: true,
            style: MenuStyle(
              maximumSize: WidgetStatePropertyAll(
                Size.fromHeight(
                  MediaQuery.sizeOf(context).height *
                      AppDialogSpec.heightFactor,
                ),
              ),
            ),
            menuChildren: [
              for (final key in _playListController.allUserKey)
                MenuItemButton(
                  onPressed: () => _playListController.addToAudioList(
                    metadata: metadata,
                    userKey: key,
                  ),
                  style: const ButtonStyle(
                    splashFactory: NoSplash.splashFactory,
                    alignment: Alignment.centerLeft,
                  ),
                  child: Text(
                    UserPlayListController.displayNameOf(key),
                    style: context.createTextStyle(size: AppFontSize.md),
                  ),
                ),
            ],
            child: AppButton.icon(
              icon: PhosphorIconsLight.plus,
              tooltip: '添加到歌单',
              onPressed: _openPlaylistMenu,
            ),
          ),
        ],
      ),
    );
  }
}
