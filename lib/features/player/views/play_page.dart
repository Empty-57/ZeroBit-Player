import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:signals/signals_flutter.dart';
import 'package:zerobit_player/core/constants/app_routes.dart';
import 'package:zerobit_player/core/constants/operate_area.dart';
import 'package:zerobit_player/core/constants/set_constants.dart';
import 'package:zerobit_player/core/platform/blur_background.dart';
import 'package:zerobit_player/core/platform/window_ctrl_bar.dart';
import 'package:zerobit_player/core/theme/style_manager.dart';
import 'package:zerobit_player/core/theme/theme_manager.dart';
import 'package:zerobit_player/core/utils/auto_hide_cursor.dart';
import 'package:zerobit_player/core/widgets/app_interaction_widget.dart';
import 'package:zerobit_player/core/widgets/audio_ctrl_btn.dart';
import 'package:zerobit_player/core/widgets/covers.dart';
import 'package:zerobit_player/core/widgets/scroll_text.dart';
import 'package:zerobit_player/features/library/controller/music_cache_ctrl.dart';
import 'package:zerobit_player/features/lyrics/controller/lyric_ctrl.dart';
import 'package:zerobit_player/features/lyrics/parsers/lyric_timeline_offset.dart';
import 'package:zerobit_player/features/lyrics/widgets/lyrics_render.dart';
import 'package:zerobit_player/features/player/controller/audio_ctrl.dart';
import 'package:zerobit_player/features/player/widgets/control_bar.dart';
import 'package:zerobit_player/features/player/widgets/play_page_constant.dart';
import 'package:zerobit_player/features/player/widgets/spectrogram_widget.dart';
import 'package:zerobit_player/features/playlist/controller/user_playlist_ctrl.dart';
import 'package:zerobit_player/features/setting/controller/setting_ctrl.dart';
import 'package:zerobit_player/src/rust/api/bass.dart';

import '../../../core/utils/func_extension.dart';
import '../../../core/utils/memory_manager.dart';
import '../../../core/utils/paint_cache.dart';
import '../../../core/widgets/app_button/app_button.dart';
import '../../../core/widgets/tilt3d.dart';
import '../widgets/metadata_detail_side.dart';

const LinearGradient _lyricsFadeGradient = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  colors: <Color>[
    Colors.transparent,
    Colors.black,
    Colors.black,
    Colors.transparent,
  ],
  stops: <double>[0.0, 0.2, 0.8, 1.0],
);

final GradientShaderCache _lyricsFadeShaderCache = GradientShaderCache(
  maxSize: 4,
);

class const _LyricsSide() extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return SignalBuilder(
      builder: (_) => Visibility(
        visible: MemoryManager.tickerEnable.value,
        child: RepaintBoundary(
          child: ShaderMask(
            shaderCallback: (rect) => _lyricsFadeShaderCache.shader(
              gradient: _lyricsFadeGradient,
              rect: rect,
            ),
            blendMode: BlendMode.dstIn,
            child: const LyricsRender(),
          ),
        ),
      ),
    );
  }
}

class const _ScrollTextWidget({
  required final String text,
  required final TextStyle style,
  required final StrutStyle strutStyle,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return ScrollText(
      text: text,
      style: style,
      velocity: 50.0,
      delayBefore: const Duration(milliseconds: 500),
      pauseBetween: const Duration(milliseconds: 1000),
      strutStyle: strutStyle,
    );
  }
}

class const _CoverSide({
  required final double coverSize,
  required final TextStyle titleStyle,
  required final TextStyle subTitleStyle,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final audioController = AudioController.instance;
    final titleStrut = StrutStyle(
      fontSize: titleStyle.fontSize,
      forceStrutHeight: true,
    );
    final subTitleStrut = StrutStyle(
      fontSize: subTitleStyle.fontSize,
      forceStrutHeight: true,
    );

    return SizedBox(
      width: coverSize,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SignalBuilder(
            builder: (_) {
              final useTilt = SettingController.instance.useTilt3DCover.value;
              final isPlaying = audioController.currentState.value == .playing;

              final innerContent = Hero(
                tag: 'playingCover',
                createRectTween: (begin, end) {
                  return MaterialRectArcTween(begin: begin, end: end);
                },
                child: ClipRRect(
                  borderRadius: PlayPageConstant.borderRadius,
                  child: AnimatedSwitcher(
                    duration: AppDuration.slow,
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, anim) => FadeTransition(
                      opacity: Tween(begin: 0.5, end: 1.0).animate(anim),
                      child: ScaleTransition(
                        scale: Tween(begin: 1.15, end: 1.0).animate(anim),
                        child: child,
                      ),
                    ),
                    child: LoadU8Cover(
                      key: ValueKey(audioController.coverRevision.value),
                      data: audioController.currentCover,
                      coverResolutionFlag: CoverResolutionFlag.big,
                      size: coverSize,
                      evictOnDispose: false,
                    ),
                  ),
                ),
              );

              Widget coverWidget;

              if (useTilt) {
                coverWidget = Tilt3D(
                  width: coverSize,
                  height: coverSize,
                  glareColor: titleStyle.color ?? Colors.white,
                  child: innerContent,
                );
              } else {
                coverWidget = DecoratedBox(
                  decoration: BoxDecoration(
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.2),
                        offset: const Offset(0, 2),
                        blurRadius: 8,
                      ),
                    ],
                  ),
                  child: innerContent,
                );
              }

              return RepaintBoundary(
                child: AnimatedScale(
                  duration: const Duration(milliseconds: 500),
                  filterQuality: .low,
                  curve: Curves.easeInOutBack,
                  scale: isPlaying ? 1.0 : 0.9,
                  child: coverWidget,
                ),
              );
            },
          ),
          Container(
            width: coverSize - 24,
            margin: const EdgeInsets.only(top: 24),
            child: HoverBuilder(
              builder: (_, hovered) {
                return SignalBuilder(
                  builder: (_) {
                    final meta = audioController.currentMetadata.value;
                    final title = meta.title;
                    final artistAndAlbum = "${meta.artist} - ${meta.album}";

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: .end,
                      spacing: 2,
                      children: [
                        hovered
                            ? _ScrollTextWidget(
                                text: title,
                                style: titleStyle,
                                strutStyle: titleStrut,
                              )
                            : Text(
                                title,
                                style: titleStyle,
                                softWrap: false,
                                strutStyle: titleStrut,
                                overflow: TextOverflow.fade,
                                maxLines: 1,
                              ),
                        hovered
                            ? _ScrollTextWidget(
                                text: artistAndAlbum,
                                style: subTitleStyle,
                                strutStyle: subTitleStrut,
                              )
                            : Text(
                                artistAndAlbum,
                                style: subTitleStyle,
                                softWrap: false,
                                strutStyle: subTitleStrut,
                                overflow: TextOverflow.fade,
                                maxLines: 1,
                              ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class const PlayPage({super.key}) extends StatefulWidget {
  @override
  State<PlayPage> createState() => _PlayPageState();
}

class _PlayPageState() extends State<PlayPage> {
  late final ScrollController _playQueueScrollController;
  late final MenuController _menuController;
  late final MenuController _playQueueMenuController;

  ThemeService get _themeService => ThemeService.instance;

  AudioController get _audioController => AudioController.instance;

  LyricController get _lyricController => LyricController.instance;

  SettingController get _settingController => SettingController.instance;

  MusicCacheController get _musicCacheController =>
      MusicCacheController.instance;

  UserPlayListController get _userPlayListController =>
      UserPlayListController.instance;

  // 0: 默认（封面+歌词）, 1: 仅封面, 2: 封面+详情, 3: 仅歌词
  final _coverViewMode = signal(0);
  final _isBarHover = signal(false);

  late final VoidCallback _fontSizeAddFn;
  late final VoidCallback _fontSizeDecFn;
  late final VoidCallback _fontWeightAddFn;
  late final VoidCallback _fontWeightDecFn;
  late final VoidCallback _offsetAddFn;
  late final VoidCallback _offsetDecFn;

  late Color _mixColor;
  late Color _mixSubColor;
  late Color _activeTrackCover;
  late Color _inactiveTrackCover;
  late TextStyle _timeCurrentStyle;
  late TextStyle _timeTotalStyle;
  late TextStyle _titleStyle;
  late TextStyle _subTitleStyle;
  late LinearGradient _spectrogramBarGradient;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final theme = Theme.of(context); // 建立对主题色的依赖

    // 获取暗色配色（优先使用当前上下文的主题方案）
    final darkColorScheme = theme.brightness == Brightness.dark
        ? theme.colorScheme
        : _themeService.darkTheme.colorScheme;
    final primaryColor = darkColorScheme.primary;

    _mixColor =
        Color.lerp(primaryColor, darkColorScheme.onSurface, 0.3) ??
        primaryColor;
    _mixSubColor =
        Color.lerp(
          primaryColor.withValues(alpha: 0.8),
          darkColorScheme.onSurface,
          0.3,
        ) ??
        primaryColor;

    _activeTrackCover = _mixColor;
    _inactiveTrackCover = _mixColor.withValues(alpha: 0.2);

    _timeCurrentStyle = context.createTextStyle(
      size: AppFontSize.xxl,
      color: _mixColor,
      weight: FontWeight.w300,
    );
    _timeTotalStyle = context.createTextStyle(
      size: AppFontSize.md,
      weight: FontWeight.w300,
      color: _mixSubColor,
    );
    _titleStyle = context.createTextStyle(
      size: AppFontSize.xxl,
      color: _mixColor,
      weight: FontWeight.w600,
    );
    _subTitleStyle = context.createTextStyle(
      size: AppFontSize.md,
      color: _mixSubColor,
      weight: FontWeight.w300,
    );

    _spectrogramBarGradient = LinearGradient(
      begin: Alignment.bottomCenter,
      end: Alignment.topCenter,
      colors: [
        _activeTrackCover.withValues(alpha: 0.0),
        _activeTrackCover.withValues(alpha: 0.2),
        _activeTrackCover.withValues(alpha: 0.5),
      ],
      stops: const [0.0, 0.45, 1.0],
    );
  }

  @override
  void initState() {
    super.initState();
    _playQueueScrollController = ScrollController();
    _menuController = MenuController();
    _playQueueMenuController = MenuController();

    _fontSizeAddFn = () {
      if (_settingController.lrcFontSize.value <
          SettingController.lrcFontSizeMax) {
        _settingController.lrcFontSize.value++;
        _lyricController.springController?.cachedScreenHeight = 0.0;
        _settingController.putCache(isSaveFolders: false);
      }
    }.throttle(ms: 300);

    _fontSizeDecFn = () {
      if (_settingController.lrcFontSize.value >
          SettingController.lrcFontSizeMin) {
        _settingController.lrcFontSize.value--;
        _lyricController.springController?.cachedScreenHeight = 0.0;
        _settingController.putCache(isSaveFolders: false);
      }
    }.throttle(ms: 300);

    _fontWeightAddFn = () {
      if (_settingController.lrcFontWeight.value <
          SettingController.lrcFontWeightMax) {
        _settingController.lrcFontWeight.value++;
        _settingController.putCache(isSaveFolders: false);
      }
    }.throttle(ms: 300);

    _fontWeightDecFn = () {
      if (_settingController.lrcFontWeight.value >
          SettingController.lrcFontWeightMin) {
        _settingController.lrcFontWeight.value--;
        _settingController.putCache(isSaveFolders: false);
      }
    }.throttle(ms: 300);

    _offsetAddFn = () {
      final offset = _lyricController.lyricOffset.value + 0.1;
      unawaited(setLyricOffset(offset, _audioController.currentPath.value));
    }.throttle(ms: 300);

    _offsetDecFn = () {
      final offset = _lyricController.lyricOffset.value - 0.1;
      unawaited(setLyricOffset(offset, _audioController.currentPath.value));
    }.throttle(ms: 300);
  }

  @override
  void dispose() {
    _menuController.close();
    _playQueueMenuController.close();
    _playQueueScrollController.dispose();
    _coverViewMode.dispose();
    _isBarHover.dispose();
    super.dispose();
  }

  Widget _createMenuIconBtn({
    String? toolTip,
    required IconData icon,
    required VoidCallback fn,
  }) {
    return AppButton.icon(
      onPressed: fn,
      tooltip: toolTip,
      icon: icon,
      size: .small,
      foregroundColor: _themeService.darkTheme.colorScheme.onSecondaryContainer,
    );
  }

  Widget _createMenuBtn({
    required String text,
    IconData? icon,
    required VoidCallback fn,
    String? toolTip,
  }) {
    return AppButton.ghost(
      onPressed: fn,
      height: PlayPageConstant.menuBtnHeight,
      width: PlayPageConstant.menuBtnWidth,
      borderRadius: AppRadius.zeroAll,
      size: .menuItem,
      icon: icon,
      label: text,
      tooltip: toolTip,
      spacing: AppSpacing.md,
      alignment: MainAxisAlignment.start,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
      foregroundColor: _themeService.darkTheme.colorScheme.onSecondaryContainer,
    );
  }

  Widget _createInfoBar({
    required String text,
    required ColorScheme darkColorScheme,
    required VoidCallback addFn,
    required VoidCallback decFn,
  }) {
    return Container(
      height: PlayPageConstant.menuBtnHeight,
      color: darkColorScheme.surfaceContainer.withValues(alpha: 0.3),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
      child: Row(
        spacing: AppSpacing.xs,
        mainAxisSize: .min,
        children: [
          Expanded(
            child: Text(
              text,
              style: context.createTextStyle(
                size: AppFontSize.md,
                color: _themeService.darkTheme.colorScheme.onSecondaryContainer,
                tabularFigures: true,
              ),
            ),
          ),
          _createMenuIconBtn(
            toolTip: '增大',
            icon: PhosphorIconsLight.plus,
            fn: addFn,
          ),
          _createMenuIconBtn(
            toolTip: '减小',
            icon: PhosphorIconsLight.minus,
            fn: decFn,
          ),
        ],
      ),
    );
  }

  SubmenuButton _createdSubmenuBtn({
    required String text,
    required ColorScheme darkColorScheme,
    required List<Widget> menuChildren,
    Widget? leadingIcon,
  }) {
    return SubmenuButton(
      animated: true,
      submenuIcon: const WidgetStatePropertyAll(SizedBox.shrink()),
      style: ButtonStyle(
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: AppSpacing.xl),
        ),
        overlayColor: WidgetStatePropertyAll(
          darkColorScheme.primary.withValues(alpha: AppAlpha.hover),
        ),
      ),
      leadingIcon: leadingIcon,
      menuStyle: MenuStyle(
        alignment: Alignment.topRight,
        backgroundColor: WidgetStatePropertyAll(
          darkColorScheme.surfaceContainer.withValues(alpha: 0.6),
        ),
      ),
      menuChildren: menuChildren,
      child: Text(
        text,
        style: context.createTextStyle(
          size: AppFontSize.md,
          color: _themeService.darkTheme.colorScheme.onSecondaryContainer,
        ),
      ),
    );
  }

  List<Widget> _buildMenuItems(ColorScheme darkColorScheme) {
    final divider = Divider(
      color: darkColorScheme.primary.withValues(alpha: 0.8),
      height: 0.5,
      thickness: 0.5,
    );
    final iconSize = context.getIconSize(AppIconSize.md);
    final iconColor = _themeService.darkTheme.colorScheme.onSecondaryContainer;

    final itemTextStyle = context.createTextStyle(
      size: AppFontSize.sm,
      color: _themeService.darkTheme.colorScheme.onSecondaryContainer,
    );

    return [
      SignalBuilder(
        builder: (_) => _createInfoBar(
          text: "字号 ${_settingController.lrcFontSize.value}",
          darkColorScheme: darkColorScheme,
          addFn: _fontSizeAddFn,
          decFn: _fontSizeDecFn,
        ),
      ),
      SignalBuilder(
        builder: (_) => _createInfoBar(
          text: "字重 ${_settingController.lrcFontWeight.value * 100 + 100}",
          darkColorScheme: darkColorScheme,
          addFn: _fontWeightAddFn,
          decFn: _fontWeightDecFn,
        ),
      ),
      SignalBuilder(
        builder: (_) => _createInfoBar(
          text: "偏移 ${_lyricController.lyricOffset.value.toStringAsFixed(1)}秒",
          darkColorScheme: darkColorScheme,
          addFn: _offsetAddFn,
          decFn: _offsetDecFn,
        ),
      ),
      divider,
      SignalBuilder(
        builder: (ctx) {
          final album = _audioController.currentMetadata.value.album;
          final albumWithLetter =
              _musicCacheController.getLetter(str: album) + album;
          final router = GoRouter.of(ctx);
          return _createMenuBtn(
            fn: () {
              final extra = {
                'pathList':
                    _musicCacheController.albumItemsDict[albumWithLetter],
                'title': album,
                'operateArea': OperateArea.albumDetails,
              };
              _menuController.close();
              SchedulerBinding.instance.addPostFrameCallback((_) {
                unawaited(
                  router.pushReplacement(AppRoutes.details, extra: extra),
                );
              });
            },
            text: album,
            icon: PhosphorIconsLight.vinylRecord,
            toolTip: '跳转到 "$album"',
          );
        },
      ),
      SignalBuilder(
        builder: (ctx) {
          final artistList = _audioController.currentMetadata.value.artist
              .split('/');
          final artistFirst = artistList.first;
          final artistFirstWithLetter =
              _musicCacheController.getLetter(str: artistFirst) + artistFirst;
          final router = GoRouter.of(ctx);

          if (artistList.length == 1) {
            return _createMenuBtn(
              fn: () {
                final extra = {
                  'pathList': _musicCacheController
                      .artistItemsDict[artistFirstWithLetter],
                  'title': artistFirst,
                  'operateArea': OperateArea.artistDetails,
                };
                _menuController.close();
                SchedulerBinding.instance.addPostFrameCallback((_) {
                  unawaited(
                    router.pushReplacement(AppRoutes.details, extra: extra),
                  );
                });
              },
              text: artistFirst,
              icon: PhosphorIconsLight.userFocus,
              toolTip: '跳转到 "$artistFirst"',
            );
          }
          return _createdSubmenuBtn(
            text: '查看艺术家',
            darkColorScheme: darkColorScheme,
            leadingIcon: Icon(
              PhosphorIconsLight.userFocus,
              size: iconSize,
              color: iconColor,
            ),
            menuChildren: artistList.map((v) {
              return MenuItemButton(
                onPressed: () {
                  final extra = {
                    'pathList':
                        _musicCacheController
                            .artistItemsDict[_musicCacheController.getLetter(
                              str: v,
                            ) +
                            v],
                    'title': v,
                    'operateArea': OperateArea.artistDetails,
                  };
                  _menuController.close();
                  SchedulerBinding.instance.addPostFrameCallback((_) {
                    unawaited(
                      router.pushReplacement(AppRoutes.details, extra: extra),
                    );
                  });
                },
                child: Center(child: Text(v, style: itemTextStyle)),
              );
            }).toList(),
          );
        },
      ),
      divider,
      SignalBuilder(
        builder: (_) => _createMenuBtn(
          fn: () {
            _menuController.close();
            _settingController.useBlur.value =
                !_settingController.useBlur.value;
            _settingController.putCache();
          },
          text: '歌词行模糊',
          icon: _settingController.useBlur.value
              ? PhosphorIconsFill.dotsNine
              : PhosphorIconsLight.dotsNine,
        ),
      ),
      SignalBuilder(
        builder: (_) => _createMenuBtn(
          fn: () {
            _menuController.close();
            _settingController.setSpringScroll();
            SchedulerBinding.instance.addPostFrameCallback((_) {
              _lyricController.scrollToCenter();
            });
          },
          text: '弹性滚动',
          icon: _settingController.useSpringScroll.value
              ? PhosphorIconsFill.waves
              : PhosphorIconsLight.waves,
        ),
      ),
      SignalBuilder(
        builder: (_) => _createdSubmenuBtn(
          text: '调整倍速',
          darkColorScheme: darkColorScheme,
          leadingIcon: Icon(
            PhosphorIconsLight.waveform,
            size: iconSize,
            color: iconColor,
          ),
          menuChildren: List.generate(16, (index) => index + 5).map((i) {
            final speed = i / 10;
            return MenuItemButton(
              closeOnActivate: false,
              leadingIcon: Icon(
                _audioController.currentSpeed.value == speed
                    ? PhosphorIconsLight.check
                    : null,
                size: iconSize,
              ),
              onPressed: () {
                unawaited(setSpeed(speed: speed));
                _audioController.currentSpeed.value = speed;
              },
              child: Center(
                child: Text(speed.toString(), style: itemTextStyle),
              ),
            );
          }).toList(),
        ),
      ),
      SignalBuilder(
        builder: (_) => _createdSubmenuBtn(
          text: '频谱图样式',
          darkColorScheme: darkColorScheme,
          leadingIcon: Icon(
            PhosphorIconsLight.waveTriangle,
            size: iconSize,
            color: iconColor,
          ),
          menuChildren: SettingController.spectrogramStyleMap.entries.map((v) {
            return MenuItemButton(
              closeOnActivate: false,
              leadingIcon: Icon(
                _settingController.spectrogramStyle.value == v.key
                    ? PhosphorIconsLight.check
                    : null,
                size: iconSize,
              ),
              onPressed: () =>
                  _settingController.setSpectrogramStyle(value: v.key),
              child: Center(child: Text(v.value, style: itemTextStyle)),
            );
          }).toList(),
        ),
      ),
      divider,
      _createdSubmenuBtn(
        text: '添加到歌单',
        darkColorScheme: darkColorScheme,
        leadingIcon: Icon(
          PhosphorIconsLight.plus,
          size: iconSize,
          color: iconColor,
        ),
        menuChildren: _userPlayListController.allUserKey.map((v) {
          return MenuItemButton(
            onPressed: () {
              _userPlayListController.addToAudioList(
                metadata: _audioController.currentMetadata.value,
                userKey: v,
              );
            },
            child: Center(
              child: Text(
                UserPlayListController.displayNameOf(v),
                style: itemTextStyle,
              ),
            ),
          );
        }).toList(),
      ),
    ];
  }

  // 0: 默认（封面+歌词）, 1: 仅封面, 2: 封面+详情, 3: 仅歌词
  Widget _buildModeBtn(
    String tip,
    IconData fillIcon,
    IconData lightIcon,
    int id,
    Color? mixColor,
  ) {
    return SignalBuilder(
      builder: (_) {
        final isSelected = _coverViewMode.value == id;
        return GenIconBtn(
          tooltip: tip,
          icon: isSelected ? fillIcon : lightIcon,
          size: PlayPageConstant.ctrlBtnMinSize,
          iconSize: 20,
          color: mixColor,
          fn: () => _coverViewMode.value = id,
        );
      },
    );
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      context.pop();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final width = size.width;
    final height = size.height;
    final halfWidth = width / 2;

    final maxCoverConstraint = (halfWidth - 32).clamp(150.0, 500.0);
    final double coverSize = (width * 0.3).clamp(200.0, maxCoverConstraint);

    const spectrogramBarLength = AudioController.bassDataFFT512 * 0.5625; // 144
    final spectrogramBarWidth =
        (width * PlayPageConstant.spectrogramWidthFactor) /
        spectrogramBarLength;
    final spectrogramPaddingWidth =
        width * PlayPageConstant.spectrogramWidthFactorDiff;

    return Focus(
      autofocus: true,
      onKeyEvent: _onKeyEvent,
      child: BlurWithCoverBackground(
        cover: _audioController.currentSmallCover,
        useGradient: false,
        useMask: true,
        radius: 0,
        meshEnable: true,
        onlyDarkMode: true,
        isPlayPage: true,
        child: AutoHideCursor(
          child: Column(
            children: [
              const WindowControllerBar(
                showLogo: false,
                useCaretDown: true,
                useSearch: false,
                useThemeSwitch: false,
                onlyDarkMode: true,
                useBlur: false,
              ),
              Expanded(
                child: Column(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        onSecondaryTapDown: (details) => _menuController.isOpen
                            ? _menuController.close()
                            : _menuController.open(
                                position: details.localPosition,
                              ),
                        onTapDown: (_) => _menuController.close(),
                        child: MenuAnchor(
                          consumeOutsideTap: false,
                          controller: _menuController,
                          style: MenuStyle(
                            backgroundColor: WidgetStatePropertyAll(
                              _themeService
                                  .darkTheme
                                  .colorScheme
                                  .surfaceContainer
                                  .withValues(alpha: 0.8),
                            ),
                          ),
                          menuChildren: _buildMenuItems(
                            _themeService.darkTheme.colorScheme,
                          ),
                          child: Stack(
                            children: [
                              SignalBuilder(
                                builder: (_) {
                                  final mode = _coverViewMode.value;
                                  final coverOffsetInHalf =
                                      (halfWidth - coverSize) / 2;
                                  final detailWidth = halfWidth - 100;

                                  final (
                                    lyricsRight,
                                    lyricsOpacity,
                                  ) = switch (mode) {
                                    0 || 3 => (0.0, 1.0),
                                    _ => (-halfWidth, 0.0),
                                  };

                                  final coverLeft = switch (mode) {
                                    0 => coverOffsetInHalf, // 居中于左半区
                                    1 => (width - coverSize) / 2, // 居中于全屏
                                    3 => -halfWidth, // 移出左侧屏幕
                                    _ =>
                                      halfWidth + coverOffsetInHalf, // 居中于右半区
                                  };

                                  final (
                                    detailLeft,
                                    detailOpacity,
                                  ) = (mode == 2)
                                      ? (detailWidth / 4, 1.0)
                                      : (-halfWidth, 0.0);

                                  final lyricsWidth = (mode == 3)
                                      ? width
                                      : halfWidth;

                                  Widget buildAnimatedWidget({
                                    double? left,
                                    double? right,
                                    required double width,
                                    required Widget child,
                                  }) {
                                    return AnimatedPositioned(
                                      duration: AppDuration.slow,
                                      curve: Curves.fastOutSlowIn,
                                      top: 0,
                                      bottom: 0,
                                      left: left,
                                      right: right,
                                      width: width,
                                      child: child,
                                    );
                                  }

                                  return Stack(
                                    children: [
                                      buildAnimatedWidget(
                                        right: lyricsRight,
                                        width: lyricsWidth,
                                        child: const _LyricsSide(),
                                      ),

                                      buildAnimatedWidget(
                                        left: coverLeft,
                                        width: coverSize,
                                        child: _CoverSide(
                                          coverSize: coverSize,
                                          titleStyle: _titleStyle,
                                          subTitleStyle: _subTitleStyle,
                                        ),
                                      ),

                                      buildAnimatedWidget(
                                        left: detailLeft,
                                        width: detailWidth,
                                        child: SignalBuilder(
                                          builder: (_) => MetadataDetailSide(
                                            metadata: _audioController
                                                .currentMetadata
                                                .value,
                                            mixColor: _mixColor,
                                          ),
                                        ),
                                      ),
                                    ],
                                  );
                                },
                              ),

                              Positioned(
                                left: 8,
                                top: height / 2 - 36 * 4,
                                child: HoverBuilder(
                                  builder: (_, hovered) {
                                    return SignalBuilder(
                                      builder: (_) {
                                        return AnimatedOpacity(
                                          opacity: hovered ? 1.0 : 0.2,
                                          duration: AppDuration.fast,
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              _buildModeBtn(
                                                '封面+歌词',
                                                PhosphorIconsFill.textbox,
                                                PhosphorIconsLight.textbox,
                                                0,
                                                _mixColor,
                                              ),
                                              _buildModeBtn(
                                                '仅封面',
                                                PhosphorIconsFill.image,
                                                PhosphorIconsLight.image,
                                                1,
                                                _mixColor,
                                              ),
                                              _buildModeBtn(
                                                '详情',
                                                PhosphorIconsFill.note,
                                                PhosphorIconsLight.note,
                                                2,
                                                _mixColor,
                                              ),
                                              _buildModeBtn(
                                                '仅歌词',
                                                PhosphorIconsFill
                                                    .articleNyTimes,
                                                PhosphorIconsLight
                                                    .articleNyTimes,
                                                3,
                                                _mixColor,
                                              ),
                                            ],
                                          ),
                                        );
                                      },
                                    );
                                  },
                                ),
                              ),

                              // --- 频谱图 ---
                              Positioned(
                                left: 0,
                                bottom: 0,
                                child: SignalBuilder(
                                  builder: (_) {
                                    final style = _settingController
                                        .spectrogramStyle
                                        .value;
                                    return switch (style) {
                                      SpectrogramStyleType.none =>
                                        const SizedBox.shrink(),
                                      SpectrogramStyleType.rect ||
                                      SpectrogramStyleType
                                          .pixel => SpectrogramWidget(
                                        gradient: _spectrogramBarGradient,
                                        length: spectrogramBarLength,
                                        barWidth: spectrogramBarWidth,
                                        paddingWidth: spectrogramPaddingWidth,
                                        isPixelStyle:
                                            style == SpectrogramStyleType.pixel,
                                      ),
                                      SpectrogramStyleType.waveform ||
                                      SpectrogramStyleType
                                          .wave => WaveSpectrogramWidget(
                                        color: _activeTrackCover,
                                        length: spectrogramBarLength,
                                        width: width,
                                        isFill:
                                            style == SpectrogramStyleType.wave,
                                      ),
                                      _ => const SizedBox.shrink(),
                                    };
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    ControlBar(
                      mixColor: _mixColor,
                      activeTrackCover: _activeTrackCover,
                      inactiveTrackCover: _inactiveTrackCover,
                      timeCurrentStyle: _timeCurrentStyle,
                      timeTotalStyle: _timeTotalStyle,
                      playQueueScrollController: _playQueueScrollController,
                      playQueueMenuController: _playQueueMenuController,
                      isBarHover: _isBarHover,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
