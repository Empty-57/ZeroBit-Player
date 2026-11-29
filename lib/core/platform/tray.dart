import 'dart:async';
import 'dart:io';

import 'package:signals/signals.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';
import 'package:zerobit_player/core/platform/window_ctrl.dart';
import 'package:zerobit_player/features/player/controller/audio_ctrl.dart';
import 'package:zerobit_player/features/setting/controller/setting_ctrl.dart';

import '../utils/logger.dart';

class TrayManagerService {
  TrayManagerService._();

  static final TrayManagerService instance = TrayManagerService._();

  AudioController get _audioController => AudioController.instance;

  SettingController get _settingController => SettingController.instance;

  TrayIcon? _trayIcon;
  Menu? _menu;
  ListenerId? _trayListener;
  final _itemListeners = <MenuItem, ListenerId>{};
  EffectCleanup? _stopUpdatingLabels;
  String _tooltip = 'ZeroBit Player';

  void init() {
    if (_trayIcon != null) return;
    try {
      final tray = _trayIcon =
          TrayIcon.create() ?? (throw StateError('无法创建托盘图标'));
      final iconPath = Platform.isWindows
          ? 'assets/app_icon.ico'
          : 'assets/app_icon.png';
      final image =
          ImageAsset.fromAsset(iconPath) ??
          (throw StateError('无法加载托盘图标 $iconPath'));
      try {
        tray.icon = image;
      } finally {
        image.dispose();
      }
      tray.setTooltip(_tooltip);
      _trayListener = tray.addListener((event) async {
        if (event is! TrayIconClickedEvent) return;
        if (await windowManager.isVisible()) {
          await windowManager.focus();
        } else {
          await windowManager.show();
        }
      });

      final menu = _menu = Menu.create() ?? (throw StateError('无法创建托盘菜单'));
      final playback = _addAction(menu, '播放', _audioController.audioToggle);
      _addAction(menu, '上一首', _audioController.audioToPrevious);
      _addAction(menu, '下一首', _audioController.audioToNext);
      final lyrics = _addAction(
        menu,
        '显示桌面歌词',
        _settingController.setShowDesktopLyrics,
      );
      menu.addSeparator();
      _addAction(menu, '退出ZeroBit Player', () {
        // 等菜单点击回调返回后，再释放正在处理这次点击的原生菜单项。
        Timer.run(() async {
          if (!identical(_trayIcon, tray)) return;
          destroy();
          await WindowController.instance.closeAndClean();
        });
      });
      _stopUpdatingLabels = effect(() {
        playback.label =
            _audioController.currentState.value == AudioState.playing
            ? '暂停'
            : '播放';
        lyrics.label = _settingController.showDesktopLyrics.value
            ? '关闭桌面歌词'
            : '显示桌面歌词';
      });
      tray
        ..setContextMenu(menu)
        ..setContextMenuTrigger(ContextMenuTrigger.rightClicked)
        ..setVisible(true);
    } catch (e, stackTrace) {
      destroy();
      LoggerUni.w('初始化系统托盘失败', e, stackTrace);
    }
  }

  void setTooltip(String text) {
    // 播放器可能先于托盘恢复上次播放的歌曲。
    _tooltip = text;
    try {
      _trayIcon?.setTooltip(text);
    } catch (e, stackTrace) {
      LoggerUni.w('更新托盘提示失败', e, stackTrace);
    }
  }

  MenuItem _addAction(
    Menu menu,
    String label,
    FutureOr<void> Function() action,
  ) {
    final item =
        MenuItem.createWithLabelAndType(label, MenuItemType.normal) ??
        (throw StateError('无法创建托盘菜单项 $label'));
    _itemListeners[item] = item.addListener((event) async {
      if (event is MenuItemClickedEvent) await action();
    });
    menu.addItem(item);
    return item;
  }

  void destroy() {
    _stopUpdatingLabels?.call();
    _stopUpdatingLabels = null;
    final listener = _trayListener;
    if (listener != null) _trayIcon?.removeListener(listener);
    _trayListener = null;
    for (final entry in _itemListeners.entries) {
      entry.key
        ..removeListener(entry.value)
        ..dispose();
    }
    _itemListeners.clear();
    _trayIcon?.dispose();
    _trayIcon = null;
    _menu?.dispose();
    _menu = null;
  }
}
