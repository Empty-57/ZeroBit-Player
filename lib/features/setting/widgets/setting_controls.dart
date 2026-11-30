import 'package:material_ui/material_ui.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:signals/signals_flutter.dart';
import 'package:zerobit_player/core/theme/style_manager.dart';
import 'package:zerobit_player/core/widgets/app_interaction_widget.dart';
import 'package:zerobit_player/core/widgets/app_text_segmented.dart';
import 'package:zerobit_player/features/setting/widgets/setting_constant.dart';

import '../../../core/widgets/app_button/app_button.dart';

/// 开关
class const SettingSwitch({
    super.key,
    required final Signal<bool> value,
    required final ValueChanged<bool> onChanged,
  }) extends SignalWidget {
  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Switch(
        value: value.value,
        onChanged: onChanged,
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
    );
  }
}

/// 文字分段控件
class const SettingSegmented({
    super.key,
    required final Map<int, String> options,
    required final Signal<int> value,
    required final ValueChanged<int> onChanged,
  }) extends SignalWidget {
  @override
  Widget build(BuildContext context) {
    return AppTextSegmented<int>(
      options: options,
      value: value.value,
      onChanged: onChanged,
    );
  }
}

/// 整数滑块 + 步进器 支持滚轮
class const SettingIntSlider({
    super.key,
    required final Signal<int> value,
    required final int min,
    required final int max,
    /// 值确定下来时调用
  required final ValueChanged<int> onCommit,
    /// 显示值的格式化
  final String Function(int)? formatter,
    /// 拖动过程是否触发 [onCommit]
  final bool live = false,
  }) extends SignalWidget {
  void _adjust(int direction) {
    final next = (value.value + direction).clamp(min, max);
    if (next == value.value) return;
    value.value = next;
    onCommit(next);
  }

  @override
  Widget build(BuildContext context) {
    final current = value.value.clamp(min, max);

    return _SliderShell(
      valueText: formatter?.call(current) ?? '$current',
      sliderValue: current.toDouble(),
      min: min.toDouble(),
      max: max.toDouble(),
      divisions: max > min ? max - min : null,
      onSliderChanged: (v) {
        final next = v.round();
        value.value = next;
        if (live) onCommit(next);
      },
      onSliderCommit: (v) => onCommit(v.round()),
      onDecrease: current > min ? () => _adjust(-1) : null,
      onIncrease: current < max ? () => _adjust(1) : null,
      onScroll: _adjust,
    );
  }
}

/// 浮点数滑块 步长按 [divisions] 等分 ，功能同 [SettingIntSlider]
class const SettingSlider({
    super.key,
    required final Signal<double> value,
    required final double min,
    required final double max,
    required final ValueChanged<double> onCommit,
    final int? divisions,
    final String Function(double)? formatter,
    final bool live = false,
  }) extends SignalWidget {
  /// 没有分段时按百分之一量程步进
  double get _step =>
      divisions != null ? (max - min) / divisions! : (max - min) / 100;

  void _adjust(int direction) {
    final current = value.value;
    final next = (current + _step * direction).clamp(min, max);
    if (next == current) return;
    value.value = next;
    onCommit(next);
  }

  @override
  Widget build(BuildContext context) {
    final current = value.value.clamp(min, max);

    return _SliderShell(
      valueText: formatter?.call(current) ?? current.toStringAsFixed(2),
      sliderValue: current,
      min: min,
      max: max,
      divisions: divisions,
      onSliderChanged: (v) {
        value.value = v;
        if (live) onCommit(v);
      },
      onSliderCommit: onCommit,
      onDecrease: current > min ? () => _adjust(-1) : null,
      onIncrease: current < max ? () => _adjust(1) : null,
      onScroll: _adjust,
    );
  }
}

/// 两种滑块共用的外壳
class const _SliderShell({
    required final String valueText,
    required final double sliderValue,
    required final double min,
    required final double max,
    required final int? divisions,
    required final ValueChanged<double> onSliderChanged,
    required final ValueChanged<double> onSliderCommit,
    required final VoidCallback? onDecrease,
    required final VoidCallback? onIncrease,
    required final ValueChanged<int> onScroll,
  }) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ScrollAdjustRegion(
      onAdjust: onScroll,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: AppSpacing.sm,
        children: [
          _StepButton(
            icon: PhosphorIconsLight.minus,
            tooltip: '减小',
            onPressed: onDecrease,
          ),
          SizedBox(
            width: SettingControlSpec.sliderWidth,
            child: Material(
              color: Colors.transparent,
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  showValueIndicator: ShowValueIndicator.never,
                  overlayShape: SliderComponentShape.noOverlay,
                ),
                child: Slider(
                  min: min,
                  max: max,
                  divisions: divisions,
                  value: sliderValue,
                  onChanged: onSliderChanged,
                  onChangeEnd: onSliderCommit,
                ),
              ),
            ),
          ),
          _StepButton(
            icon: PhosphorIconsLight.plus,
            tooltip: '增大',
            onPressed: onIncrease,
          ),
          Container(
            width: SettingControlSpec.sliderValueWidth,
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
            decoration: BoxDecoration(
              color: colorScheme.primary.withValues(alpha: AppAlpha.fill),
              borderRadius: AppRadius.xsAll,
            ),
            child: Text(
              valueText,
              textAlign: TextAlign.center,
              style: context.createTextStyle(
                size: AppFontSize.sm,
                color: colorScheme.primary,
                weight: FontWeight.w600,
                tabularFigures: true,
              ),
              maxLines: 1,
              softWrap: false,
            ),
          ),
        ],
      ),
    );
  }
}

class const _StepButton({
    required final IconData icon,
    required final String tooltip,
    required final VoidCallback? onPressed,
  }) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return AppButton.icon(
      onPressed: onPressed,
      style: .secondary,
      tooltip: enabled ? tooltip : null,
      icon: icon,
      size: .small,
    );
  }
}

/// 设置页的操作按钮
class const SettingActionButton({
    super.key,
    required final String label,
    required final VoidCallback? onPressed,
    final IconData? icon,
    /// 自定义前置组件
  final Widget? leading,
  }) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return AppButton.secondary(
      onPressed: onPressed,
      leading: leading,
      icon: icon,
      size: .medium,
      label: label,
      selected: true,
      spacing: AppSpacing.sm,
      minWidth: SettingControlSpec.buttonMinWidth,
      maxWidth: SettingControlSpec.buttonMaxWidth,
    );
  }
}

/// 方形图标按钮
class const SettingIconButton({
    super.key,
    required final IconData icon,
    required final String tooltip,
    required final VoidCallback? onPressed,
    final bool danger = false,
  }) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return AppButton.icon(
      danger: danger,
      onPressed: onPressed,
      tooltip: tooltip,
      style: .secondary,
      icon: icon,
    );
  }
}

/// 只读值展示
class const SettingValueText({super.key, required final String text}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Text(
      text,
      style: context.createTextStyle(
        size: AppFontSize.md,
        color: colorScheme.primary,
        weight: FontWeight.w600,
        tabularFigures: true,
      ),
      maxLines: 1,
      softWrap: false,
    );
  }
}
