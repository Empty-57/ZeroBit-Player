import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_color_utilities/material_color_utilities.dart';
import 'package:material_ui/material_ui.dart';
import 'package:signals/signals_flutter.dart';
import 'package:transparent_image/transparent_image.dart';
import 'package:zerobit_player/core/constants/audio_source.dart';
import 'package:zerobit_player/core/network/apis.dart';
import 'package:zerobit_player/core/platform/tray.dart';
import 'package:zerobit_player/core/platform/window_ctrl.dart';
import 'package:zerobit_player/core/widgets/get_snack_bar.dart';
import 'package:zerobit_player/features/lyrics/controller/lyric_ctrl.dart';
import 'package:zerobit_player/features/setting/controller/setting_ctrl.dart';
import 'package:zerobit_player/features/statistics/controller/statistics_ctrl.dart';
import 'package:zerobit_player/src/rust/api/bass.dart';
import 'package:zerobit_player/src/rust/api/music_tag_tool.dart';
import 'package:zerobit_player/src/rust/api/smtc.dart';

import '../../../core/constants/set_constants.dart';
import '../../../core/platform/windows_taskbar_thumbnail.dart';
import '../../../core/storage/models/music_cache_model.dart';
import '../../../core/utils/cover_lru_cache.dart';
import '../../../core/utils/func_extension.dart';
import '../../../core/utils/logger.dart';
import '../../../core/utils/memory_manager.dart';
import '../../library/controller/music_cache_ctrl.dart';
import '../../lyrics/controller/desktop_lyrics_setting_ctrl.dart';
import '../../lyrics/models/lyric_model.dart';
import '../../lyrics/parsers/get_lyrics.dart';
import '../../lyrics/parsers/parse_lyrics.dart';
import '../../lyrics/parsers/save_lyric.dart';

part 'audio_queue_ext.dart';
part 'audio_resource_ext.dart';

enum AudioState() {
  stop,
  playing,
  pause,
  ended,
}

class AudioController._() {
  static final AudioController instance = AudioController._();

  static const int bassDataFFT512 = 256;
  static const int _paletteCacheMaxSize = 64;
  static const int _maxRetryCount = 4;

  static const _defaultMetadata = MusicCache(
    title: '',
    artist: '',
    album: '',
    trackNumber: 0,
    genre: '',
    duration: 9999,
    bitrate: null,
    sampleRate: null,
    bitDepth: 16,
    channels: 1,
    trackGain: 0.0,
    trackPeak: 1.0,
    path: '',
  );

  static const _defaultPalette = <Color>[
    Color(0xFF035B2D),
    Color(0xFF2A6F97),
    Color(0xFF014F86),
    Color(0xFF037081),
  ];

  final List<double> _defaultFFT = List<double>.unmodifiable(
    List<double>.filled(bassDataFFT512, 0.0),
  );

  SettingController get _settingController => SettingController.instance;
  MusicCacheController get _musicCacheController =>
      MusicCacheController.instance;
  LyricController get _lyricController => LyricController.instance;
  DesktopLyricsSettingController get _desktopLyricsSettingController =>
      DesktopLyricsSettingController.instance;

  int _metadataGeneration = 0; // 防异步竞态版本号
  EffectCleanup? _metadataCleanup;
  EffectCleanup? _queueCleanup;

  final currentPath = signal('');
  final currentDuration = signal(0.0);
  final currentSec = signal(0.0);
  final currentSpeed = signal(1.0);
  final currentState = signal(AudioState.stop);
  late final Signal<MusicCache> currentMetadata = signal(_defaultMetadata);

  final ValueNotifier<double> currentMs100 = ValueNotifier<double>(0.0);
  final ValueNotifier<double> progress = ValueNotifier<double>(0.0);
  final ValueNotifier<List<double>> audioFFT = ValueNotifier<List<double>>([]);

  // 播放队列相关状态
  late final ListSignal<MusicCache> playListCacheItems = listSignal([
    ..._musicCacheController.items,
  ]);
  final currentIndex = signal(-1);
  String currentAudioSource = AudioSource.allMusic;
  final List<int> _unplayedIndex = <int>[];
  MusicCache? _candidateAudioMetadata;
  bool _isManualCandidate = false;
  int _lastPlayMode = PlayModeType.queue;

  // 歌词渲染刷新计数
  final lyricRenderRevision = signal(0);
  final currentLyrics = signal<ParsedLyricModel?>(null);

  // 封面渲染刷新计数
  final coverRevision = signal(0);
  Uint8List currentCover = kTransparentImage;
  final currentSmallCover = signal(kTransparentImage);
  final coverPalette = listSignal([..._defaultPalette]);

  /// 封面调色板缓存（key 为 path）
  final Map<String, List<Color>> _paletteCache = {};

  int reTryCount = 0;
  bool _isFftCleared = true;

  // 这里预先缓存已处理歌词数据
  List<dynamic> lineTextList = [];
  List<String> translateList = [];
  List<double> startTime = [];
  List<String> romaList = [];
  List<List<WordEntry>?> furiganaWordsList = [];
  bool showLyricRender = false;
  String currentLyricType = LyricFormat.lrc;

  bool get _hasActiveTrack =>
      currentMetadata.value.path.isNotEmpty && playListCacheItems.isNotEmpty;

  late final void Function(double pos) throttledSeek = ((
    double pos,
  ) => audioSetPosition(pos: pos)).throttleArgs(ms: 500);
  late final VoidCallback audioToPreviousThrottled = audioToPrevious.throttle();
  late final VoidCallback audioToNextThrottled = audioToNext.throttle();
  late final VoidCallback audioToggleThrottled = audioToggle.throttle(ms: 300);
  late final void Function(MusicCache) audioPlayThrottled = ((
    MusicCache metadata,
  ) => audioPlay(metadata: metadata)).throttleArgs(ms: 300);

  void init() {
    _metadataCleanup?.call();
    _metadataCleanup = effect(() {
      final metadata = currentMetadata.value;
      if (metadata.path.isEmpty) return;

      untracked(() async {
        final generation = ++_metadataGeneration;
        await _handleResourceUpdate(metadata, generation);
      });
    });

    _lastPlayMode = _settingController.playMode.value;
    _queueCleanup?.call();
    _queueCleanup = effect(() {
      final items = playListCacheItems.value;
      final mode = _settingController.playMode.value;

      untracked(() {
        _syncCandidateOnQueueOrModeChange(items, mode);
      });
    });
  }

  Future<void> initRestoreState() async {
    final lastMetadata =
        _settingController.lastAudioInfo[SettingController.lastAudioMetadataKey]
            as MusicCache?;
    if (lastMetadata == null ||
        playListCacheItems.isEmpty ||
        lastMetadata.path.isEmpty) {
      return;
    }

    await setVolume(vol: 0.0);
    await audioPlay(metadata: lastMetadata);
    await audioPause();
    await setVolume(vol: _settingController.volume.value);

    // sync_cache 已经先执行了一次
    // 此操作放在这个位置的原因：需要等待 main.dart 中的 await syncCache() 先执行完，
    // 因为上面两行 await 任务排在 await syncCache() 之后
    final lastPlayPathList =
        _settingController.lastAudioInfo[SettingController
                .lastAudioPlayPathListKey]
            as List<String>?;
    if (lastPlayPathList != null && lastPlayPathList.isNotEmpty) {
      final pathSet = lastPlayPathList.toSet();
      playListCacheItems.value = _musicCacheController.items
          .where((v) => pathSet.contains(v.path))
          .toList();
    }
  }

  void dispose() {
    _metadataGeneration++;
    _metadataCleanup?.call();
    _metadataCleanup = null;
    _queueCleanup?.call();
    _queueCleanup = null;
    _paletteCache.clear();
    _unplayedIndex.clear();
    _candidateAudioMetadata = null;
    _isManualCandidate = false;
    lineTextList = [];
    translateList = [];
    startTime = [];
    romaList = [];
    furiganaWordsList = [];
    currentCover = kTransparentImage;

    coverRevision.dispose();
    currentMs100.dispose();
    progress.dispose();
    audioFFT.dispose();
    currentPath.dispose();
    currentIndex.dispose();
    currentSec.dispose();
    lyricRenderRevision.dispose();
    currentMetadata.dispose();
    currentDuration.dispose();
    currentState.dispose();
    playListCacheItems.dispose();
    currentSmallCover.dispose();
    currentSpeed.dispose();
    currentLyrics.dispose();
    coverPalette.dispose();
  }

  /// 播放音频
  Future<void> audioPlay({required MusicCache metadata}) async {
    final prevMetadata = currentMetadata.value;
    try {
      unawaited(smtcUpdateState(state: SMTCState.playing).catchError((_) {}));

      if (_settingController.useReplayGain.value) {
        await setReplayGain(
          gainDb: metadata.trackGain,
          peak: metadata.trackPeak,
        );
      }
      StatisticsController.instance.updateStatistics();
      await playFile(path: metadata.path);

      if (currentSpeed.value != 1.0) {
        await setSpeed(speed: currentSpeed.value);
      }

      batch(() {
        currentPath.value = metadata.path;
        currentMetadata.value = metadata;
        if (!playListCacheItems.any((v) => v.path == metadata.path)) {
          playListCacheItems.add(metadata);
        }
        syncCurrentIndex();
        _isManualCandidate = false;
        _refreshCandidateTrack();
      });

      reTryCount = 0;
    } catch (e, stackTrace) {
      LoggerUni.w('播放失败 Path: ${metadata.path}', e, stackTrace);
      showSnackBar(type: .error, msg: 'playingERR | $e');
      if (reTryCount > _maxRetryCount || prevMetadata.path.isEmpty) return;
      reTryCount++;
      await audioPlay(metadata: prevMetadata);
    }
  }

  /// 恢复播放
  Future<void> audioResume() async {
    if (!_hasActiveTrack || currentState.value == AudioState.playing) return;
    try {
      unawaited(smtcUpdateState(state: SMTCState.playing).catchError((_) {}));
      await resume();
    } catch (e, stackTrace) {
      LoggerUni.w('恢复播放失败 Path: ${currentPath.value}', e, stackTrace);
      currentState.value = AudioState.stop;
      showSnackBar(type: .error, msg: 'resumeERR | $e');
    }
  }

  /// 暂停播放
  Future<void> audioPause() async {
    if (!_hasActiveTrack || currentState.value == AudioState.pause) return;
    try {
      unawaited(smtcUpdateState(state: SMTCState.paused).catchError((_) {}));
      await pause();
    } catch (e, stackTrace) {
      LoggerUni.w('暂停播放失败 Path: ${currentPath.value}', e, stackTrace);
      currentState.value = AudioState.stop;
      showSnackBar(type: .error, msg: 'pauseERR | $e');
    }
  }

  /// 停止播放
  Future<void> audioStop() async {
    batch(() {
      currentState.value = AudioState.stop;
      currentIndex.value = -1;
      _isManualCandidate = false;
      _candidateAudioMetadata = null;
    });
    try {
      unawaited(smtcUpdateState(state: SMTCState.paused).catchError((_) {}));
      await stop();
    } catch (e, stackTrace) {
      LoggerUni.w('停止播放失败 Path: ${currentPath.value}', e, stackTrace);
      showSnackBar(type: .error, msg: 'stopERR | $e');
    }
  }

  /// 切换播放 / 暂停
  Future<void> audioToggle() async {
    if (!_hasActiveTrack) return;
    try {
      await toggle();
      unawaited(
        smtcUpdateState(
          state: currentState.value == AudioState.playing
              ? SMTCState.playing
              : SMTCState.paused,
        ).catchError((_) {}),
      );
    } catch (e, stackTrace) {
      LoggerUni.w(
        '切换播放 / 暂停失败 Path: ${currentMetadata.value.path}',
        e,
        stackTrace,
      );
      currentState.value = AudioState.stop;
      showSnackBar(type: .error, msg: e.toString());
    }
  }

  /// 获取音量
  Future<double> audioGetVolume() async {
    try {
      return await getVolume();
    } catch (e, stackTrace) {
      LoggerUni.w('获取音量失败 Path: ${currentPath.value}', e, stackTrace);
      showSnackBar(type: .error, msg: e.toString());
      return 0.0;
    }
  }

  /// 设置音量
  Future<void> audioSetVolume({required double vol}) async {
    try {
      await setVolume(vol: vol);
    } catch (e, stackTrace) {
      LoggerUni.w('设置音量失败 Path: ${currentPath.value}', e, stackTrace);
      showSnackBar(type: .error, msg: e.toString());
    }
  }

  /// 跳转进度条
  Future<void> audioSetPosition({required double pos}) async {
    if (currentMetadata.value.path.isEmpty) return;
    try {
      await setPosition(pos: pos);
      await audioResume();
    } catch (e, stackTrace) {
      LoggerUni.w('设置进度失败 Path: ${currentMetadata.value.path}', e, stackTrace);
      showSnackBar(type: .error, msg: e.toString());
    }
  }

  /// 获取音频FFT数据
  Future<void> getAudioFFt() async {
    if (!MemoryManager.tickerEnable.peek()) return;

    if (currentState.value != AudioState.playing) {
      if (!_isFftCleared) {
        audioFFT.value = _defaultFFT;
        _isFftCleared = true;
      }
      return;
    }

    final fft = await getChanData();
    if (fft != null && currentState.value == AudioState.playing) {
      audioFFT.value = fft;
      _isFftCleared = false;
    }
  }

  void updateProgress() {
    if (currentDuration.value > 0 && _hasActiveTrack) {
      progress.value = (currentMs100.value / currentDuration.value).clamp(
        0.0,
        1.0,
      );
    } else {
      progress.value = 0.0;
      currentMs100.value = 0.0;
    }
  }
}
