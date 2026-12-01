part of 'audio_ctrl.dart';

/// 在独立 Isolate 中量化封面颜色并提取主题评分色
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

/// 切歌资源加载与同步
extension AudioResourceExt on AudioController {
  Future<void> _handleResourceUpdate(
    MusicCache metadata,
    int generation,
  ) async {
    try {
      unawaited(_updateDuration(generation));

      // 封面与调色板完成后立即显示，不等待歌词及日语注音。
      unawaited(_updateCoverResources(metadata, generation));
      _updateWindowTitle(metadata);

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

  Future<void> _updateDuration(int generation) async {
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
  }

  void _updateWindowTitle(MusicCache metadata) {
    final hasArtist =
        metadata.artist.isNotEmpty && metadata.artist != 'UNKNOWN';
    final fullTitle = hasArtist
        ? '${metadata.title} - ${metadata.artist}'
        : metadata.title;
    WindowController.instance.window.title = fullTitle;
    TrayManagerService.instance.setTooltip(fullTitle);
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

      unawaited(_syncSystemCover(metadata, bigCover, smallCover, generation));

      final palette = await _computePalette(path, smallCover, generation);
      if (generation != _metadataGeneration || palette == null) return;
      batch(() => _applyCoverPalette(palette));
    } catch (e, stackTrace) {
      LoggerUni.w("更新封面和调色板失败", e, stackTrace);
    }
  }

  Future<void> _syncSystemCover(
    MusicCache metadata,
    Uint8List bigCover,
    Uint8List smallCover,
    int generation,
  ) async {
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
  }

  /// 读本地封面
  Future<({Uint8List? bigCover, Uint8List? smallCover})> _loadLocalCovers(
    String path,
  ) async {
    final Uint8List? cachedSmall = CoverLRUCache.get(path);

    final bigFuture = getCover(path: path, sizeFlag: CoverQuality.high);
    final smallFuture = cachedSmall != null
        ? Future.value(cachedSmall)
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

    // 命中缓存直接复用并刷新 LRU 顺序
    if (_paletteCache.remove(path) case final cached?) {
      _paletteCache[path] = cached;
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
      final extractedColors = [for (final c in rankedColors) Color(c)];
      final palette = <Color>[
        ...extractedColors.take(4),
        if (extractedColors.length < 4)
          ...AudioController._defaultPalette.take(4 - extractedColors.length),
      ];

      if (_paletteCache.length >= AudioController._paletteCacheMaxSize) {
        _paletteCache.remove(_paletteCache.keys.first);
      }
      _paletteCache[path] = List<Color>.unmodifiable(palette);
      return palette;
    } catch (e, stackTrace) {
      LoggerUni.w("调色板计算异常", e, stackTrace);
      return [...AudioController._defaultPalette];
    } finally {
      image?.dispose();
      codec?.dispose();
    }
  }

  void _applyCoverPalette(List<Color> palette) {
    coverPalette.value = palette;
    if (palette.isNotEmpty) {
      // 第一个颜色即为主题色
      _setThemeColor(color: palette.first.toARGB32());
    }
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

  /// 检查是否有本地歌词，没有则从API获取歌词并判断是否保存到本地
  Future<ParsedLyricModel?> _checkAndGetLyrics4Net(
    ParsedLyricModel? localLyrics,
    MusicCache metadata,
  ) async {
    final hasLocalLyrics = localLyrics?.parsedLrc?.isNotEmpty ?? false;
    if (hasLocalLyrics || !_settingController.autoGetLyrics.value) {
      return localLyrics;
    }

    final netLyrics = await getNetLyrics(metadata: metadata);
    if (netLyrics == null) return null;

    final type = netLyrics.type;
    List<LyricEntry<dynamic>>? parsedResult;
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
            type: type,
          ),
        ),
      );
    }
    return ParsedLyricModel(parsedLrc: parsedResult, type: type);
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
      lineTextList = [for (final v in parsedLrc!) v.lyricText];
      translateList = [for (final v in parsedLrc) v.translate];
      startTime = [for (final v in parsedLrc) v.start];
      romaList = [for (final v in parsedLrc) v.roma];
      furiganaWordsList = [for (final v in parsedLrc) v.furiganaWords];
    } else {
      currentLyricType = LyricFormat.lrc;
      lineTextList.clear();
      translateList.clear();
      startTime.clear();
      romaList.clear();
      furiganaWordsList.clear();
    }
  }

  void refreshLyrics() {
    batch(() {
      _parseLyricLists(currentLyrics.value);
      lyricRenderRevision.value++;
    });
  }

  /// 改变歌词对齐模式
  void changeLrcAlignment() {
    _settingController.lrcAlignment.value =
        (_settingController.lrcAlignment.value + 1) % 3;
    _settingController.putCache();
  }
}
