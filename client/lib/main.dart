import 'dart:io';

import 'package:flutter/material.dart';

import 'controller.dart';
import 'desktop.dart';
import 'ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = ClipController();
  final desktop = DesktopIntegration(controller);
  await controller.initialize();
  if (Platform.isLinux || Platform.isWindows) {
    try {
      await desktop.initialize();
    } catch (_) {
      desktop.warning = '桌面集成未能完整启动，请检查系统依赖。';
    }
  }
  runApp(ClipBridgeApp(controller: controller, desktop: desktop));
}
