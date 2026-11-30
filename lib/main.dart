import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:windows_single_instance/windows_single_instance.dart';
import 'package:zerobit_player/src/rust/frb_generated.dart';

import 'app/app.dart';
import 'app/bootstrap.dart';
import 'core/platform/window_ctrl.dart';
import 'core/utils/memory_manager.dart';

class CustomHttpOverrides() extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)
      ..userAgent =
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/138.0.0.0 Safari/537.36';
  }
}

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  await WindowsSingleInstance.ensureSingleInstance(args, 'zerobit_player');

  HttpOverrides.global = CustomHttpOverrides();

  final windowController = WindowController.instance;
  await RustLib.init();

  await initLog();
  initResourceLimit();

  await initBassSupport();
  await initSmtcSupport();

  await initHive();
  await initDependency();
  windowController.init();

  initDebugOption();
  runApp(const MainFrame());

  loadAudioResource();

  await initStream();
  initTaskbar();

  MemoryManager.startLoopTrim(windowController.window, 'Loop');
}
