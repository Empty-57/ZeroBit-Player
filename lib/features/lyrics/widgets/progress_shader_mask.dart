import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'lyric_arg_constants.dart';

class const _ProgressGradientTransform({required final double offset, required final double scale}) extends GradientTransform {
  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) =>
      (Matrix4.diagonal3Values(scale, 1, 1)
        ..setTranslationRaw(scale * offset, 0, 0));

  @override
  bool operator ==(Object other) =>
      other is _ProgressGradientTransform &&
      other.offset == offset &&
      other.scale == scale;

  @override
  int get hashCode => Object.hash(offset, scale);
}

///逐字渐变遮罩
///
/// 这里自己管理 Shader 生命周期：区域与进度都没变就复用，变了先释放旧的
///
/// 渲染对象销毁时一并释放。
class const ProgressShaderMask({
    super.key,
    required final ValueListenable<double> progressListenable,
    required final double scale,
    required final List<Color> gradientColors,
    required Widget super.child,
  }) extends SingleChildRenderObjectWidget {
  @override
  RenderProgressShaderMask createRenderObject(BuildContext context) =>
      RenderProgressShaderMask(
        progressListenable: progressListenable,
        scale: scale,
        gradientColors: gradientColors,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderProgressShaderMask renderObject,
  ) {
    renderObject
      ..progressListenable = progressListenable
      ..scale = scale
      ..gradientColors = gradientColors;
  }
}

/// [ProgressShaderMask] 的渲染对象，负责着色器的复用与释放。
class RenderProgressShaderMask({
    required var ValueListenable<double> _progressListenable,
    required var double _scale,
    required var List<Color> _gradientColors,
  }) extends RenderProxyBox {
  double _paintedProgress = 0.0;

  set progressListenable(ValueListenable<double> value) {
    if (identical(_progressListenable, value)) return;
    if (attached) _progressListenable.removeListener(_onProgress);
    _progressListenable = value;
    if (attached) _progressListenable.addListener(_onProgress);
    _markShaderDirty();
  }

  void _onProgress() {
    if (_paintedProgress != _progressListenable.value) _markShaderDirty();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _progressListenable.addListener(_onProgress);
    // 离树期间进度可能已改变。
    _shaderDirty = true;
  }

  @override
  void detach() {
    _progressListenable.removeListener(_onProgress);
    super.detach();
  }

  double get scale => _scale;

  set scale(double value) {
    if (_scale == value) return;
    _scale = value;
    _markShaderDirty();
  }

  List<Color> get gradientColors => _gradientColors;

  set gradientColors(List<Color> value) {
    if (listEquals(_gradientColors, value)) return;
    _gradientColors = value;
    _markShaderDirty();
  }

  /// 当前复用中的着色器，以及它对应的区域。
  ui.Shader? _shader;
  Rect? _shaderBounds;
  bool _shaderDirty = true;

  void _markShaderDirty() {
    _shaderDirty = true;
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => child != null;

  @override
  ShaderMaskLayer? get layer => super.layer as ShaderMaskLayer?;

  ui.Shader _buildShader(Rect bounds, double progress) {
    // 颜色平均分三段：高亮区 过渡区 透明区
    // 在动画开始的时候，覆盖到 Text 上的应该是透明区，应该先把整个遮罩层应该向左移动
    // 但是因为遮罩层放大了3倍，所以应该用 -0.666 * bounds.width 得到透明区位置，负号为向左
    // 随着 progress 增大 遮罩会逐渐向右移动
    final double dx =
        LyricConstants.shaderOffsetFactor * bounds.width * (1 - progress);
    return LinearGradient(
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
      colors: _gradientColors,
      stops: LyricConstants.gradientStops,
      transform: _ProgressGradientTransform(offset: dx, scale: _scale),
    ).createShader(bounds);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null) {
      layer = null;
      _releaseShader();
      return;
    }

    final bounds = Offset.zero & size;
    if (_shaderDirty || _shader == null || _shaderBounds != bounds) {
      // 更新shader之前先释放
      _shader?.dispose();
      final progress = _progressListenable.value;
      _shader = _buildShader(bounds, progress);
      _shaderBounds = bounds;
      _shaderDirty = false;
      _paintedProgress = progress;
    }

    layer ??= ShaderMaskLayer();
    layer!
      ..shader = _shader
      ..maskRect = offset & size
      ..blendMode = BlendMode.srcIn;
    context.pushLayer(layer!, super.paint, offset);
  }

  void _releaseShader() {
    _shader?.dispose();
    _shader = null;
    _shaderBounds = null;
    _shaderDirty = true;
  }

  @override
  void dispose() {
    _releaseShader();
    super.dispose();
  }
}
