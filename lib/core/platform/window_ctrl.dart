import 'dart:async';
import 'dart:ui';

import 'package:signals/signals_flutter.dart';
import 'package:window_manager/window_manager.dart';
import 'package:zerobit_player/features/lyrics/server/desktop_lyrics_server.dart';
import 'package:zerobit_player/features/setting/controller/setting_ctrl.dart';
import 'package:zerobit_player/src/rust/api/smtc.dart';

import '../utils/logger.dart';
import '../utils/memory_manager.dart';

class WindowController {
  WindowController._();

  static final WindowController instance = WindowController._();

  // 启动时绑定主窗口，隐藏到托盘后仍使用同一个窗口对象。
  final Window window =
      WindowManager.instance.getCurrent() ?? (throw StateError('无法获取播放器主窗口'));

  final isMaximized = signal(false);
  final isFullScreen = signal(false);

  SettingController get _settings => SettingController.instance;
  ListenerId? _listener;
  Future<void>? _closing;

  void init() {
    if (_listener != null) return;
    final info = _settings.lastWindowInfo;
    final size = switch (info[SettingController.lastWindowSizeKey]) {
      [num width, num height, ...] => Size(width.toDouble(), height.toDouble()),
      _ => const Size(1200, 800),
    };

    window
      ..titleBarStyle = TitleBarStyle.hidden
      ..minimumSize = const Size(1000, 750).toNative()
      ..backgroundColor = const Color(0x00000000).toNative()
      ..isVisibleInTaskbar = true
      ..hasShadow = true
      ..title = 'ZeroBit Player'
      ..setSize(size.toNative(), false);
    if (info[SettingController.lastWindowPositonKey] case [
      final num x,
      final num y,
      ...,
    ]) {
      window.position = Offset(x.toDouble(), y.toDouble()).toNative();
    }
    if (info[SettingController.lastWindowIsMaximizedKey] == true) {
      window.maximize();
    }

    isMaximized.value = window.isMaximized;
    isFullScreen.value = window.isFullScreen;
    _listener = window.addListener(_onWindowEvent);
    show();
  }

  void show() {
    if (window.isMinimized) window.restore();
    if (!window.isVisible) window.show();
    window.focus();
  }

  void toggleMaximize() {
    if (window.isMaximized) {
      window.unmaximize();
    } else {
      window.maximize();
    }
  }

  void toggleFullScreen() {
    window.isFullScreen = !window.isFullScreen;
  }

  // 只保存普通窗口的尺寸和位置，供下次启动或取消最大化时还原。
  bool get _inNormalState =>
      !window.isMinimized && !window.isMaximized && !window.isFullScreen;

  void _onWindowEvent(WindowEvent event) {
    final info = _settings.lastWindowInfo;
    switch (event) {
      case WindowFocusedEvent():
        MemoryManager.cancelDisableTicker();
        MemoryManager.cancelTrim('onWindowFocus');
      case WindowBlurredEvent():
        MemoryManager.startDisableTicker(window);
        MemoryManager.startTrim('onWindowBlur');
      case WindowEnteredFullScreenEvent() || WindowExitedFullScreenEvent():
        isFullScreen.value = window.isFullScreen;
      case WindowMaximizedEvent() || WindowRestoredEvent():
        if (window.isMinimized || window.isFullScreen) return;
        final maximized = window.isMaximized;
        isMaximized.value = maximized;
        if (info[SettingController.lastWindowIsMaximizedKey] != maximized) {
          info[SettingController.lastWindowIsMaximizedKey] = maximized;
          unawaited(_settings.putScalableCache());
        }
      case WindowResizedEvent(:final newSize) when _inNormalState:
        info[SettingController.lastWindowSizeKey] = [
          newSize.width,
          newSize.height,
        ];
        unawaited(_settings.putScalableCache());
      case WindowMovedEvent(:final newPosition) when _inNormalState:
        info[SettingController.lastWindowPositonKey] = [
          newPosition.x,
          newPosition.y,
        ];
        unawaited(_settings.putScalableCache());
      default:
        break;
    }
  }

  Future<void> closeAndClean() => _closing ??= _close();

  Future<void> _close() async {
    try {
      await smtcClear();
      await DesktopLyricsSever.instance.close();
    } catch (e, stackTrace) {
      LoggerUni.w('资源清理异常', e, stackTrace);
    } finally {
      final listener = _listener;
      if (listener != null) window.removeListener(listener);
      isMaximized.dispose();
      isFullScreen.dispose();
      window.close();
    }
  }
}
