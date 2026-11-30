import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:signals/signals_flutter.dart';
import 'package:zerobit_player/core/theme/theme_manager.dart';
import 'package:zerobit_player/core/widgets/covers.dart';
import 'package:zerobit_player/features/player/widgets/play_page_mesh.dart';
import 'package:zerobit_player/features/setting/controller/setting_ctrl.dart';

import '../utils/paint_cache.dart';

final LinearGradient _maskGradient = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  colors: <Color>[Colors.white.withValues(alpha: 0.4), Colors.transparent],
  tileMode: TileMode.clamp,
);

final GradientShaderCache _gradientShaderCache = GradientShaderCache();

class const BlurWithCoverBackground({
    super.key,
    required final Signal<Uint8List> cover,
    required final Widget child,
    final double sigma = 48,
    final double coverScale = 1,
    final bool useGradient = true,
    final bool useMask = false,
    final double radius = 8.0,
    final bool meshEnable = false,
    final bool onlyDarkMode = false,
    final bool isPlayPage = false,
  }) extends StatelessWidget {
  SettingController get _settingController => SettingController.instance;

  @override
  Widget build(BuildContext context) =>
      SignalBuilder(builder: _buildBackground);

  Widget _buildBackground(BuildContext ctx) {
    final useMesh = _settingController.useMesh.value && meshEnable;
    final backgroundColor = onlyDarkMode
        ? ThemeService.instance.darkTheme.colorScheme.surface
        : Theme.of(ctx).colorScheme.surface;
    return Stack(
      children: [
        Container(
          color:
              _settingController.backgroundImagePath.value.isNotEmpty ||
                  _settingController.useTransparencyBackground.value
              ? null
              : backgroundColor,
        ),

        RepaintBoundary(
          child: () {
            if (useMesh) {
              return const PlayPageMesh();
            }

            if (!isPlayPage &&
                (_settingController.backgroundImagePath.value.isNotEmpty ||
                    _settingController.useTransparencyBackground.value)) {
              return const SizedBox.shrink();
            }

            return SignalBuilder(
              builder: (_) {
                final String themeMode = _settingController.themeMode.value;
                final Uint8List coverBytes = cover.value;

                final rawCover = Transform.scale(
                  scale: coverScale,
                  child: SizedBox.expand(
                    child: LoadU8Cover(
                      key: ValueKey(coverBytes),
                      data: coverBytes,
                    ),
                  ),
                );

                return Opacity(
                  opacity: isPlayPage
                      ? 1.0
                      : themeMode == 'dark'
                      ? 0.9
                      : 0.6,
                  child: ClipRRect(
                    borderRadius: BorderRadius.only(
                      topLeft: Radius.circular(radius),
                    ),
                    child: ImageFiltered(
                      enabled: sigma > 0,
                      imageFilter: ImageFilterCache.imageFilter(
                        sigma: sigma,
                        tileMode: TileMode.clamp,
                      ),
                      child: useGradient
                          ? ShaderMask(
                              blendMode: BlendMode.modulate,
                              shaderCallback: (Rect bounds) {
                                return _gradientShaderCache.shader(
                                  gradient: _maskGradient,
                                  rect: bounds,
                                );
                              },
                              child: rawCover,
                            )
                          : rawCover,
                    ),
                  ),
                );
              },
            );
          }(),
        ),

        if (useMask)
          Container(
            color: backgroundColor.withValues(
              alpha:
                  _settingController.themeMode.value == 'dark' || onlyDarkMode
                  ? 0.4
                  : 0.2,
            ),
          ),
        RepaintBoundary(child: child),
      ],
    );
  }
}
