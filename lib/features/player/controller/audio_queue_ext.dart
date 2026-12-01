part of 'audio_ctrl.dart';

/// 播放队列与切歌调度扩展
extension AudioQueueExt on AudioController {
  /// 同步 `currentIndex`
  void syncCurrentIndex() {
    currentIndex.value = playListCacheItems.indexWhere(
      (metadata) => metadata.path == currentPath.value,
    );
  }

  /// 改变播放模式
  void changePlayMode() {
    _settingController.playMode.value =
        (_settingController.playMode.value + 1) % 3;
    _settingController.putCache();
  }

  int? pickNextRandomIndex() {
    final length = playListCacheItems.length;
    if (length == 0) return null;
    if (length == 1) return 0;

    _unplayedIndex.removeWhere((index) => index >= length);
    if (_unplayedIndex.isEmpty) {
      _unplayedIndex.addAll(List.generate(length, (i) => i)..shuffle());
      if (_unplayedIndex.last == currentIndex.value) {
        _unplayedIndex.insert(0, _unplayedIndex.removeLast());
      }
    }

    var next = _unplayedIndex.removeLast();
    // 若剩余随机池最后一个恰好等于当前索引，尽量交换避免重复
    if (next == currentIndex.value) {
      if (_unplayedIndex.isNotEmpty) {
        final alt = _unplayedIndex.removeLast();
        _unplayedIndex.add(next);
        next = alt;
      } else {
        next = (next + 1) % length;
      }
    }
    return next;
  }

  /// 计算环形步进后的合法索引
  int _wrapIndex(int current, int step, int length) {
    if (current < 0 || current >= length) {
      return step > 0 ? 0 : length - 1;
    }
    return (current + step + length) % length;
  }

  /// 根据当前播放模式更新 `_candidateAudioMetadata`
  void _refreshCandidateTrack() {
    final length = playListCacheItems.length;
    if (length == 0 || currentPath.value.isEmpty) {
      _candidateAudioMetadata = null;
      return;
    }

    switch (_settingController.playMode.value) {
      case PlayModeType.loop:
        _candidateAudioMetadata = currentMetadata.value;
      case PlayModeType.queue:
        final nextIdx = _wrapIndex(currentIndex.value, 1, length);
        _candidateAudioMetadata = playListCacheItems[nextIdx];
      case PlayModeType.random:
        final randomIdx = length == 1 ? 0 : (pickNextRandomIndex() ?? 0);
        _candidateAudioMetadata = playListCacheItems[randomIdx];
    }
  }

  /// 播放列表或播放模式变更时，同步索引并保证 `_candidateAudioMetadata` 正确性
  void _syncCandidateOnQueueOrModeChange(List<MusicCache> items, int mode) {
    final modeChanged = mode != _lastPlayMode;
    _lastPlayMode = mode;

    syncCurrentIndex();

    if (items.isEmpty || currentPath.value.isEmpty) {
      _unplayedIndex.clear();
      _candidateAudioMetadata = null;
      _isManualCandidate = false;
      return;
    }

    // 若有手动添加的下一首曲目，优先校验其是否仍在列表内且优先播放
    if (_isManualCandidate && _candidateAudioMetadata != null) {
      final manualIdx = items.indexWhere(
        (v) => v.path == _candidateAudioMetadata!.path,
      );
      if (manualIdx != -1 && items[manualIdx].path != currentPath.value) {
        _candidateAudioMetadata = items[manualIdx];
        return;
      }
      _isManualCandidate = false;
    }

    // 仅列表变动时，若现有候选曲目依然符合当前模式，则刷新引用并复用，避免随机模式重复抽签
    if (!modeChanged && _candidateAudioMetadata != null) {
      final candidateIdx = items.indexWhere(
        (v) => v.path == _candidateAudioMetadata!.path,
      );

      switch (mode) {
        case PlayModeType.loop:
          if (currentMetadata.value.path.isNotEmpty) {
            _candidateAudioMetadata = currentMetadata.value;
            return;
          }
        case PlayModeType.queue:
          final expectedIdx = _wrapIndex(currentIndex.value, 1, items.length);
          if (items[expectedIdx].path == _candidateAudioMetadata!.path) {
            _candidateAudioMetadata = items[expectedIdx];
            return;
          }
        case PlayModeType.random:
          final isValidRandom =
              candidateIdx != -1 &&
              (items.length == 1 ||
                  items[candidateIdx].path != currentPath.value);
          if (isValidRandom) {
            _candidateAudioMetadata = items[candidateIdx];
            return;
          }
      }
    }

    // 候选曲目已失效或播放模式变更，按新状态重新生成
    _refreshCandidateTrack();
  }

  /// 按步进方向（+1 下一首 / -1 上一首）计算目标索引并播放
  Future<void> _playByStep(int step) async {
    final length = playListCacheItems.length;
    if (length == 0) return;

    final int targetIdx;
    if (length == 1) {
      targetIdx = 0;
    } else if (_settingController.playMode.value == PlayModeType.random) {
      targetIdx = pickNextRandomIndex() ?? 0;
    } else {
      targetIdx = _wrapIndex(currentIndex.value, step, length);
    }

    if (targetIdx >= 0 && targetIdx < length) {
      await audioPlay(metadata: playListCacheItems[targetIdx]);
    }
  }

  /// 上一首播放
  Future<void> audioToPrevious() => _playByStep(-1);

  /// 下一首播放
  Future<void> audioToNext() async {
    if (playListCacheItems.isEmpty) return;

    // 手动插队了下一首，或非单曲循环模式时，直接播放候选曲目
    if (_isManualCandidate ||
        _settingController.playMode.value != PlayModeType.loop) {
      final candidate = _candidateAudioMetadata;
      if (candidate != null &&
          playListCacheItems.any((v) => v.path == candidate.path)) {
        await audioPlay(metadata: candidate);
        return;
      }
    }

    // 单曲循环模式下手动点击“下一首”（且无手动插队）仍顺延切歌
    await _playByStep(1);
  }

  /// 自动播放
  Future<void> audioAutoPlay() async {
    if (playListCacheItems.isEmpty) return;

    if (_candidateAudioMetadata == null) {
      _refreshCandidateTrack();
    }

    if (_candidateAudioMetadata != null) {
      await audioPlay(metadata: _candidateAudioMetadata!);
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
      _isManualCandidate = true;
      _candidateAudioMetadata = metadata;
    });

    showSnackBar(type: .success, msg: "已将 ${metadata.title} 添加到下一首播放");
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
      unawaited(audioSetPosition(pos: currentMs100.value));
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
