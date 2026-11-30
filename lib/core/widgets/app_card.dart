import 'package:material_ui/material_ui.dart';
import 'package:zerobit_player/core/theme/style_manager.dart';

import 'app_button/app_tappable.dart';

/// 应用级卡片外壳
class const AppCard({
    super.key,
    required final Widget child,
    final EdgeInsetsGeometry padding = const EdgeInsets.all(AppSpacing.xl),
    /// 是否加一圈主色描边，用于需要强调的卡片
  final bool emphasized = false,
    /// 覆盖默认表面色，用于卡片内嵌卡片这类需要区分层级的场合
  final Color? color,
    final VoidCallback? onTap,
    final BorderRadius borderRadius = AppRadius.mdAll,
    final double borderWidth = AppSize.hairline,
    final Color? hoverBackground,
  }) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    final background =
        color ??
        colorScheme.surfaceContainer.withValues(alpha: AppAlpha.surface);
    final border = Border.all(
      color: emphasized
          ? colorScheme.primary.withValues(alpha: AppAlpha.borderStrong)
          : colorScheme.outlineVariant.withValues(alpha: AppAlpha.border),
      width: borderWidth,
    );

    if (onTap == null) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: background,
          borderRadius: borderRadius,
          border: border,
        ),
        child: padding == EdgeInsets.zero
            ? child
            : Padding(padding: padding, child: child),
      );
    }

    return AppTappable(
      onPressed: onTap,
      borderRadius: borderRadius,
      background: background,
      hoverBackground:
          hoverBackground ??
          Color.alphaBlend(
            colorScheme.primary.withValues(alpha: AppAlpha.hover),
            background,
          ),
      border: border,
      child: padding == EdgeInsets.zero
          ? child
          : Padding(padding: padding, child: child),
    );
  }
}
