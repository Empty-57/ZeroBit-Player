import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_color_utilities/material_color_utilities.dart';
import 'package:material_ui/material_ui.dart';
import 'package:signals/signals_flutter.dart';
import 'package:transparent_image/transparent_image.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';
import 'package:zerobit_player/core/constants/audio_source.dart';
import 'package:zerobit_player/core/network/apis.dart';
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

enum AudioState { stop, playing, pause, ended }

Future<List<int>> _quantizeCover(Uint8List rgbaBytes) async {
  final pixelCount = rgbaBytes.length >> 2;
  final argbPixels = Int32List(pixelCount);
  for (int p = 0, i = 0; p < pixelCount; p++, i += 4) {
    argbPixels[p] =
        (rgbaBytes[i + 3] << 24) |
        (rgbaBytes[i] << 16) |
        (rgbaBytes[i + 1] << 8) |
        rgbaBytes[i + 2];
  }
  final quantizerResult = await QuantizerCelebi().quantize(argbPixels, 128);
  return Score.score(quantizerResult.colorToCount);
}

class AudioController {
  AudioController._();

  static final AudioController instance = AudioController._();

  int _metadataGeneration = 0; // 防异步竞态版本号

  final currentPath = signal('');
  final currentIndex = signal(-1);
  final ValueNotifier<double> currentMs100 = ValueNotifier<double>(0.0);
  final currentSec = signal(0.0);
  final ValueNotifier<double> progress = ValueNotifier<double>(0.0);

  // 歌词渲染刷新计数
  final lyricRenderRevision = signal(0);

  // 封面渲染刷新计数
  final coverRevision = signal(0);

  late final Signal<MusicCache> currentMetadata = signal(
    const MusicCache(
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
    ),
  );

  final currentDuration = signal(0.0);
  final currentState = signal(AudioState.stop);

  SettingController get _settingController => SettingController.instance;

  MusicCacheController get _musicCacheController =>
      MusicCacheController.instance;

  late final ListSignal<MusicCache> playListCacheItems = listSignal([
    ..._musicCacheController.items,
  ]);

  MusicCache? _hasNextAudioMetadata;

  Uint8List currentCover = kTransparentImage;
  final currentSmallCover = signal(kTransparentImage);

  final currentSpeed = signal(1.0);

  final currentLyrics = signal<ParsedLyricModel?>(null);
  final ValueNotifier<List<double>> audioFFT = ValueNotifier<List<double>>([]);
  final _defaultFFT = List<double>.generate(bassDataFFT512, (i) => 0.0);
  static const bassDataFFT512 = 256;

  final _unplayedIndex = <int>[];

  static final _defaultPalette = <Color>[
    const Color(0xFF035B2D),
    const Color(0xFF2A6F97),
    const Color(0xFF014F86),
    const Color(0xFF037081),
  ];

  final coverPalette = listSignal([..._defaultPalette]);

  /// 封面调色板缓存（key 为 path）
  final Map<String, List<Color>> _paletteCache = {};
  static const int _paletteCacheMaxSize = 64;

  int reTryCount = 0;

  // 这里预先缓存已处理歌词数据
  List<dynamic> lineTextList = [];
  List<String> translateList = [];
  List<double> startTime = [];
  List<String> romaList = [];
  List<List<WordEntry>?> furiganaWordsList = [];

  bool showLyricRender = false;
  String currentLyricType = LyricFormat.lrc;
  bool _isFftCleared = true;
  String currentAudioSource = AudioSource.allMusic;

  LyricController get _lyricController => LyricController.instance;

  DesktopLyricsSettingController get _desktopLyricsSettingController =>
      DesktopLyricsSettingController.instance;

  late final void Function(double pos) throttledSeek =
      ((double pos) => audioSetPositon(pos: pos)).throttleArgs(ms: 500);
  late final VoidCallback audioToPreviousThrottled = audioToPrevious.throttle();
  late final VoidCallback audioToNextThrottled = audioToNext.throttle();
  late final VoidCallback audioToggleThrottled = audioToggle.throttle(ms: 300);
  late final void Function(MusicCache) audioPlayThrottled =
      ((MusicCache metadata) => audioPlay(
        metadata: metadata,
      )).throttleArgs(ms: 300);

  EffectCleanup? _metadataCleanup;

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
  }

  Future<void> _handleResourceUpdate(
    MusicCache metadata,
    int generation,
  ) async {
    try {
      unawaited(() async {
        try {
          final len = await getLen();
          if (generation == _metadataGeneration) {
            currentDuration.value = len;
          }
        } catch (_) {
          if (generation == _metadataGeneration) {
            currentDuration.value = 999.0;
          }
        }
      }());

      // 封面与调色板完成后立即显示，不等待歌词及日语注音。
      unawaited(_updateCoverResources(metadata, generation));

      final title = metadata.title;
      final artist =
          (metadata.artist.isNotEmpty && metadata.artist != 'UNKNOWN')
          ? ' - ${metadata.artist}'
          : '';
      final fullTitle = title + artist;
      unawaited(windowManager.setTitle(fullTitle).catchError((_) {}));
      unawaited(trayManager.setToolTip(fullTitle).catchError((_) {}));

      ParsedLyricModel? lyrics = await getParsedLyric(filePath: metadata.path);
      if (generation != _metadataGeneration) return;

      lyrics = await _checkAndGetLyrics4Net(lyrics, metadata);
      if (generation != _metadataGeneration) return;

      // 重置状态和提交完整歌词在同一批次，列表只更新一次。
      batch(() {
        _parseLyricLists(lyrics);
        currentLyrics.value = lyrics;
        lyricRenderRevision.value++;
      });

      _settingController.lastAudioInfo[SettingController.lastAudioMetadataKey] =
          metadata;
      unawaited(_settingController.putScalableCache());
    } catch (e, stackTrace) {
      LoggerUni.w("切歌流程异常", e, stackTrace);
    }
  }

  Future<void> _updateCoverResources(
    MusicCache metadata,
    int generation,
  ) async {
    try {
      final path = metadata.path;
      final localCovers = await _loadLocalCovers(path);
      // 封面提前提交后，每次 await 都必须防止旧歌覆盖新歌。
      if (generation != _metadataGeneration) return;

      final smallCover = localCovers.smallCover ?? kTransparentImage;
      final needsNetworkCover =
          localCovers.bigCover == null || localCovers.bigCover!.isEmpty;
      final bigCover = needsNetworkCover ? smallCover : localCovers.bigCover!;

      batch(() {
        currentCover = bigCover;
        currentSmallCover.value = smallCover;
        coverRevision.value++;
      });

      if (needsNetworkCover) {
        unawaited(
          _fetchNetworkCoverInBackground(metadata, path, generation).catchError(
            (Object error, StackTrace stackTrace) {
              LoggerUni.w("获取网络封面失败", error, stackTrace);
            },
          ),
        );
      }

      unawaited(
        smtcUpdateMetadata(
          title: metadata.title,
          artist: metadata.artist,
          album: metadata.album,
          coverSrc: bigCover,
        ).catchError((_) async {
          if (generation != _metadataGeneration) return;
          await smtcClear();
          if (generation != _metadataGeneration) return;
          await initSmtc();
        }),
      );
      if (_settingController.useTaskBarCtrl.value) {
        unawaited(
          WindowsTaskbarThumbnail.setThumbnail(smallCover).catchError((_) {}),
        );
      }

      final palette = await _computePalette(path, smallCover, generation);
      if (generation != _metadataGeneration || palette == null) return;
      batch(() => _applyCoverPalette(palette));
    } catch (e, stackTrace) {
      LoggerUni.w("更新封面和调色板失败", e, stackTrace);
    }
  }

  /// 读本地封面
  Future<({Uint8List? bigCover, Uint8List? smallCover})> _loadLocalCovers(
    String path,
  ) async {
    final Uint8List? smallCover = CoverLRUCache.get(path);

    final bigFuture = getCover(path: path, sizeFlag: CoverQuality.high);
    final smallFuture = smallCover != null
        ? Future.value(smallCover)
        : getCover(path: path, sizeFlag: CoverQuality.low);

    final results = await Future.wait([bigFuture, smallFuture]);
    return (bigCover: results[0], smallCover: results[1]);
  }

  /// 后台静默下载网络封面
  Future<void> _fetchNetworkCoverInBackground(
    MusicCache metadata,
    String songPath,
    int generation,
  ) async {
    final netSrc = await saveCoverByText(
      text: "${metadata.title} - ${metadata.artist}",
      songPath: songPath,
      saveCover: false,
    );

    // await后校验 generation
    if (generation != _metadataGeneration || netSrc == null || netSrc.isEmpty) {
      return;
    }
    currentCover = Uint8List.fromList(netSrc);
    coverRevision.value++;
  }

  /// 提取歌词文本解析逻辑
  void _parseLyricLists(ParsedLyricModel? lyrics) {
    _lyricController.lineUpdatedReset();
    _lyricController.currentLineIndex.value = -1;
    _lyricController.interludeProcess.value = 0;
    _lyricController.showInterlude.value = false;
    _lyricController.recreateViewScrollController();
    _lyricController.springController?.clearState();
    final parsedLrc = lyrics?.parsedLrc;
    showLyricRender = parsedLrc?.isNotEmpty ?? false;
    if (showLyricRender) {
      currentLyricType = lyrics!.type;
      lineTextList = parsedLrc!.map((v) => v.lyricText).toList();
      translateList = parsedLrc.map((v) => v.translate).toList();
      startTime = parsedLrc.map((v) => v.start).toList();
      romaList = parsedLrc.map((v) => v.roma).toList();
      furiganaWordsList = parsedLrc.map((v) => v.furiganaWords).toList();
    } else {
      currentLyricType = LyricFormat.lrc;
      lineTextList.clear();
      translateList.clear();
      startTime.clear();
      romaList.clear();
      furiganaWordsList.clear();
    }
  }

  /// 计算调色板
  Future<List<Color>?> _computePalette(
    String path,
    Uint8List coverBytes,
    int generation,
  ) async {
    if (path.isEmpty ||
        (!_settingController.dynamicThemeColor.value &&
            !_settingController.useMesh.value)) {
      return null;
    }

    // 命中缓存直接复用
    if (_paletteCache[path] case final cached?) {
      return List<Color>.of(cached);
    }

    ui.Codec? codec;
    ui.Image? image;
    try {
      // 裁剪为112*112大小
      codec = await ui.instantiateImageCodec(
        coverBytes,
        targetWidth: 112,
        targetHeight: 112,
      );
      final frameInfo = await codec.getNextFrame();
      image = frameInfo.image;
      // 按RGBA格式转为字节数组
      final byteData = await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      if (byteData == null || generation != _metadataGeneration) return null;

      final rankedColors = await compute(
        _quantizeCover,
        byteData.buffer.asUint8List(),
        debugLabel: 'coverPalette',
      );
      if (generation != _metadataGeneration) return null;
      // 转换格式，填充并更新 coverPalette
      final extractedColors = rankedColors.map((c) => Color(c)).toList();

      final palette = extractedColors.length >= 4
          ? extractedColors.sublist(0, 4)
          : (List<Color>.from(extractedColors)..addAll(
              [..._defaultPalette].sublist(0, 4 - extractedColors.length),
            ));

      if (_paletteCache.length >= _paletteCacheMaxSize) _paletteCache.clear();
      _paletteCache[path] = List<Color>.unmodifiable(palette);
      return palette;
    } catch (e, stackTrace) {
      LoggerUni.w("调色板计算异常", e, stackTrace);
      return [..._defaultPalette];
    } finally {
      image?.dispose();
      codec?.dispose();
    }
  }

  void dispose() {
    _metadataGeneration++;
    _metadataCleanup?.call();
    _metadataCleanup = null;
    _paletteCache.clear();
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
    if (currentDuration.value > 0 &&
        currentMetadata.value.path.isNotEmpty &&
        playListCacheItems.isNotEmpty) {
      progress.value = (currentMs100.value / currentDuration.value).clamp(
        0.0,
        1.0,
      );
    } else {
      progress.value = 0.0;
      currentMs100.value = 0.0;
    }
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
    // 此操作放在这个位置的原因： 需要等待 main.dart 中的 await syncCache()先执行完 ， 因为上面两行await任务排在await syncCache();之后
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

  /// 检查是否有本地歌词，没有则从API获取歌词并判断是否保存到本地
  Future<ParsedLyricModel?> _checkAndGetLyrics4Net(
    ParsedLyricModel? localLyrics,
    MusicCache metadata,
  ) async {
    final hasLocalLyrics = localLyrics?.parsedLrc?.isNotEmpty ?? false;
    if (hasLocalLyrics || !_settingController.autoGetLyrics.value) {
      return localLyrics;
    }
    List<LyricEntry<dynamic>>? parsedResult;
    final netLyrics = await getNetLyrics(metadata: metadata);
    if (netLyrics == null) return null;

    final type = netLyrics.type;
    if (type == LyricFormat.lrc) {
      parsedResult = await parseLrc(
        lyricData: netLyrics.lyrics,
        lyricDataTs: netLyrics.lyricsTs,
      );
    } else if (type == LyricFormat.yrc ||
        type == LyricFormat.qrc ||
        type == LyricFormat.krc) {
      parsedResult = await parseKaraOkLyric(
        lyricData: netLyrics.lyrics,
        lyricDataTs: netLyrics.lyricsTs,
        type: type,
      );
    }

    if (parsedResult == null || parsedResult.isEmpty) return localLyrics;

    if (_settingController.autoDownloadLrc.value) {
      unawaited(
        saveLyrics(
          path: metadata.path,
          lrcData: Get4NetLrcModel(
            lrc: netLyrics.lyrics,
            verbatimLrc: netLyrics.lyrics,
            translate: netLyrics.lyricsTs,
            type: netLyrics.type,
          ),
        ),
      );
    }
    return ParsedLyricModel(parsedLrc: parsedResult, type: type);
  }

  void refreshLyrics() {
    batch(() {
      _parseLyricLists(currentLyrics.value);
      lyricRenderRevision.value++;
    });
  }

  void _setThemeColor({required int color}) {
    if (!_settingController.dynamicThemeColor.value) return;

    if (_settingController.themeColor.value == color) return;

    _settingController.themeColor.value = color;
    if (_desktopLyricsSettingController.useDynamicOverlayColor.value) {
      _desktopLyricsSettingController.setDynamicOverlayColor(color);
    }
    _settingController.putCache();
  }

  void _applyCoverPalette(List<Color> palette) {
    coverPalette.value = palette;
    if (palette.isNotEmpty) {
      // 第一个颜色即为主题色
      _setThemeColor(color: palette.first.toARGB32());
    }
  }

  /// 同步 `currentIndex`
  void syncCurrentIndex() {
    currentIndex.value = playListCacheItems.indexWhere(
      (metadata) => metadata.path == currentPath.value,
    );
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
      });

      reTryCount = 0;
    } catch (e, stackTrace) {
      LoggerUni.w('播放失败 Path: ${currentPath.value}', e, stackTrace);
      showSnackBar(type: .error, msg: 'playingERR | $e');
      if (reTryCount > 4 || prevMetadata.path.isEmpty) return;
      reTryCount++;
      await audioPlay(metadata: prevMetadata);
    }
  }

  /// 恢复播放
  Future<void> audioResume() async {
    if (currentMetadata.value.path.isEmpty ||
        playListCacheItems.isEmpty ||
        currentState.value == AudioState.playing) {
      return;
    }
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
    if (currentMetadata.value.path.isEmpty ||
        playListCacheItems.isEmpty ||
        currentState.value == AudioState.pause) {
      return;
    }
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
    if (currentMetadata.value.path.isEmpty || playListCacheItems.isEmpty) {
      return;
    }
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
  Future<void> audioSetPositon({required double pos}) async {
    if (currentMetadata.value.path.isEmpty) return;
    try {
      await setPosition(pos: pos);
      await audioResume();
    } catch (e, stackTrace) {
      LoggerUni.w('设置进度失败 Path: ${currentMetadata.value.path}', e, stackTrace);
      showSnackBar(type: .error, msg: e.toString());
    }
  }

  /// 改变播放模式
  void changePlayMode() {
    _settingController.playMode.value =
        (_settingController.playMode.value + 1) % 3;
    _settingController.putCache();
  }

  /// 改变歌词对齐模式
  void changeLrcAlignment() {
    _settingController.lrcAlignment.value =
        (_settingController.lrcAlignment.value + 1) % 3;
    _settingController.putCache();
  }

  int? pickNextRandomIndex() {
    final length = playListCacheItems.length;
    if (length == 0) return null;
    if (length == 1) {
      return 0;
    }
    _unplayedIndex.removeWhere((index) => index >= length);
    if (_unplayedIndex.isEmpty) {
      final pool = List.generate(length, (i) => i)..shuffle();
      if (pool.last == currentIndex.value) {
        final lastIdx = pool.length - 1;
        final temp = pool[0];
        pool[0] = pool[lastIdx];
        pool[lastIdx] = temp;
      }
      _unplayedIndex.addAll(pool);
    }

    return _unplayedIndex.removeLast();
  }

  Future<void> _maybeRandomPlay() async {
    if (_settingController.playMode.value == PlayModeType.random &&
        playListCacheItems.length > 1) {
      currentIndex.value = pickNextRandomIndex() ?? 0;
    }

    if (_hasNextAudioMetadata != null) {
      await audioPlay(metadata: _hasNextAudioMetadata!);
      _hasNextAudioMetadata = null;
      return;
    }

    if (playListCacheItems.length == 1) {
      currentIndex.value = 0;
    }

    if (currentIndex.value >= 0 &&
        currentIndex.value < playListCacheItems.length) {
      await audioPlay(metadata: playListCacheItems[currentIndex.value]);
    }
  }

  /// 上一首播放
  Future<void> audioToPrevious() async {
    if (playListCacheItems.isEmpty) return;

    if (_settingController.playMode.value != PlayModeType.random) {
      if (currentIndex.value > 0 &&
          currentIndex.value < playListCacheItems.length) {
        currentIndex.value--;
      } else {
        currentIndex.value = playListCacheItems.length - 1;
      }
    }

    await _maybeRandomPlay();
  }

  /// 下一首播放
  Future<void> audioToNext() async {
    if (playListCacheItems.isEmpty) return;

    if (_settingController.playMode.value != PlayModeType.random) {
      if (currentIndex.value < playListCacheItems.length - 1 &&
          currentIndex.value >= 0) {
        currentIndex.value++;
      } else {
        currentIndex.value = 0;
      }
    }

    await _maybeRandomPlay();
  }

  /// 自动播放
  Future<void> audioAutoPlay() async {
    if (playListCacheItems.isEmpty) return;

    switch (_settingController.playMode.value) {
      case PlayModeType.loop:
        await audioPlay(metadata: currentMetadata.value);
        break;
      case PlayModeType.queue:
        await audioToNext();
        break;
      case PlayModeType.random:
        await _maybeRandomPlay();
        break;
    }
  }

  /// 插入下一首
  void insertNext({required MusicCache metadata}) {
    if (currentMetadata.value.path.isEmpty ||
        currentMetadata.value.path == metadata.path) {
      showSnackBar(type: .warning, msg: "无效操作！");
      return;
    }

    batch(() {
      playListCacheItems.remove(metadata);
      final toIndex =
          (playListCacheItems.indexWhere((v) => v.path == currentPath.value) +
                  1)
              .clamp(0, playListCacheItems.length);
      playListCacheItems.insert(toIndex, metadata);
      syncCurrentIndex();
    });

    showSnackBar(type: .success, msg: "已将 ${metadata.title} 添加到下一首播放");
    _hasNextAudioMetadata = metadata;
  }

  /// 同步元数据更改
  Future<void> audioListSyncMetadata({
    required String path,
    required MusicCache newCache,
  }) async {
    if (playListCacheItems.isEmpty || path != currentMetadata.value.path) {
      return;
    }
    if (currentState.value == AudioState.playing) {
      unawaited(audioSetPositon(pos: currentMs100.value));
    }

    final targetIdx = playListCacheItems.indexWhere((v) => v.path == path);
    batch(() {
      if (targetIdx != -1) {
        playListCacheItems[targetIdx] = newCache;
      }
      currentMetadata.value = newCache;
    });
  }

  /// 若 `metadata` 不在 `playListCacheItems` 内 则添加并播放
  void searchInsert({required MusicCache metadata}) {
    if (!playListCacheItems.any((v) => v.path == metadata.path)) {
      playListCacheItems.add(metadata);
    }
    audioPlay(metadata: metadata);
  }
}
