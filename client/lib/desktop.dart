import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hotkey_manager/hotkey_manager.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import 'controller.dart';
import 'models.dart';

class DesktopIntegration extends ChangeNotifier
    with WindowListener, TrayListener {
  DesktopIntegration(this.controller);
  final ClipController controller;
  static const _linux = MethodChannel('io.clipbridge/desktop');
  HotKey shortcut = HotKey(
    key: PhysicalKeyboardKey.keyV,
    modifiers: [HotKeyModifier.control, HotKeyModifier.alt],
  );
  bool trayReady = false, hotkeyReady = false, watching = false;
  String? warning;
  HttpServer? _bridge;
  File? _config;
  DateTime? _lastHello;
  bool _lastReportedCaptureEnabled = false;
  Timer? _health;
  String _bridgeToken = '';
  bool get enabled => Platform.isLinux || Platform.isWindows;
  bool get wayland =>
      Platform.isLinux && Platform.environment['XDG_SESSION_TYPE'] == 'wayland';
  bool get gnome =>
      wayland &&
      (Platform.environment['XDG_CURRENT_DESKTOP'] ?? '')
          .toLowerCase()
          .contains('gnome');
  bool get extensionConnected =>
      _lastHello != null &&
      DateTime.now().difference(_lastHello!).inSeconds < 12;
  bool get extensionCaptureReady =>
      extensionConnected &&
      _lastReportedCaptureEnabled &&
      controller.captureEnabled;
  bool get canHide => Platform.isWindows
      ? trayReady || hotkeyReady
      : (wayland ? extensionConnected : hotkeyReady);
  String get shortcutLabel => [
    ...?shortcut.modifiers?.map(
      (m) => switch (m) {
        HotKeyModifier.control => 'Ctrl',
        HotKeyModifier.alt => 'Alt',
        HotKeyModifier.shift => 'Shift',
        HotKeyModifier.meta => 'Super',
        _ => m.name,
      },
    ),
    shortcut.logicalKey.keyLabel.toUpperCase(),
  ].join(' + ');
  String get accelerator => [
    ...?shortcut.modifiers?.map(
      (m) => switch (m) {
        HotKeyModifier.control => '<Control>',
        HotKeyModifier.alt => '<Alt>',
        HotKeyModifier.shift => '<Shift>',
        HotKeyModifier.meta => '<Super>',
        _ => '',
      },
    ),
    shortcut.logicalKey.keyLabel.toLowerCase(),
  ].join();

  Future<void> initialize() async {
    if (!enabled) return;
    await windowManager.ensureInitialized();
    await windowManager.setMinimumSize(const Size(440, 540));
    await windowManager.setSize(const Size(1000, 740));
    await windowManager.setTitle('ClipBridge');
    await windowManager.setPreventClose(true);
    windowManager.addListener(this);
    trayManager.addListener(this);
    try {
      final saved = await const FlutterSecureStorage().read(key: 'shortcut-v1');
      if (saved != null) {
        shortcut = HotKey.fromJson(jsonDecode(saved) as Map<String, dynamic>);
      }
    } catch (_) {
      warning = '快捷键配置读取失败，使用 Ctrl + Alt + V。';
    }
    try {
      await trayManager.setIcon(
        Platform.isWindows ? 'assets/tray.ico' : 'assets/tray.png',
      );
      await trayManager.setContextMenu(
        Menu(
          items: [
            MenuItem(key: 'show', label: '打开共享剪贴板'),
            MenuItem.separator(),
            MenuItem(key: 'quit', label: '退出 ClipBridge'),
          ],
        ),
      );
      trayReady = true;
    } catch (_) {
      warning = '系统托盘不可用。窗口将保持可恢复状态。';
    }
    if (gnome) {
      await _startBridge();
      _health = Timer.periodic(
        const Duration(seconds: 5),
        (_) => notifyListeners(),
      );
    } else if (wayland) {
      warning = '当前 Wayland 桌面尚未适配后台监听；请手动上传，或切换 X11。';
    } else {
      try {
        await _register(shortcut);
      } catch (_) {
        warning = '全局快捷键注册失败，请换一个组合。';
      }
    }
    _linux.setMethodCallHandler((call) async {
      if (call.method == 'clipboardChanged' && !wayland) {
        controller.observe(call.arguments as String?);
      }
    });
    controller.onSessionChanged = updateWatching;
    await updateWatching();
    notifyListeners();
  }

  Future<void> _register(HotKey key) async {
    await hotKeyManager.register(
      key,
      keyDownHandler: (_) {
        unawaited(show());
      },
    );
    hotkeyReady = true;
  }

  Future<void> setShortcut(HotKey key) async {
    final label = key.logicalKey.keyLabel;
    if (!RegExp(r'^[a-zA-Z]$').hasMatch(label) ||
        (key.modifiers?.isEmpty ?? true) ||
        key.modifiers!.any(
          (m) => ![
            HotKeyModifier.control,
            HotKeyModifier.alt,
            HotKeyModifier.shift,
            HotKeyModifier.meta,
          ].contains(m),
        )) {
      throw const FormatException('请选择 Ctrl / Alt / Shift / Super 与一个字母的组合');
    }
    final old = shortcut;
    if (!wayland) {
      await hotKeyManager.unregister(old);
      try {
        await _register(key);
      } catch (_) {
        await _register(old);
        rethrow;
      }
    }
    try {
      await const FlutterSecureStorage().write(
        key: 'shortcut-v1',
        value: jsonEncode(key.toJson()),
      );
    } catch (_) {
      if (!wayland) {
        await hotKeyManager.unregister(key);
        await _register(old);
      }
      rethrow;
    }
    shortcut = key;
    notifyListeners();
  }

  Future<void> updateWatching() async {
    if (!enabled || wayland) return;
    try {
      if (controller.loggedIn && !watching) {
        controller.gate.baseline(
          (await Clipboard.getData(Clipboard.kTextPlain))?.text,
        );
        await _linux.invokeMethod<void>('start');
        watching = true;
      } else if (!controller.loggedIn && watching) {
        await _linux.invokeMethod<void>('stop');
        watching = false;
      }
    } catch (_) {
      warning = '剪贴板监听启动失败；仍可使用手动上传。';
    }
    notifyListeners();
  }

  Future<void> _startBridge() async {
    final runtime = Platform.environment['XDG_RUNTIME_DIR'];
    if (runtime == null) {
      warning = '缺少 XDG_RUNTIME_DIR，无法启用 GNOME 桥接。';
      return;
    }
    final dir = Directory('$runtime/clipbridge');
    await dir.create(recursive: true);
    final chmod = await Process.run('chmod', ['700', dir.path]);
    if (chmod.exitCode != 0) {
      throw const FileSystemException('Cannot secure bridge directory');
    }
    _bridgeToken = newId();
    _bridge = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _config = File('${dir.path}/bridge.json');
    await _config!.writeAsString(
      jsonEncode({'port': _bridge!.port, 'token': _bridgeToken}),
      flush: true,
    );
    await Process.run('chmod', ['600', _config!.path]);
    _bridge!.listen((r) {
      unawaited(_handleBridge(r));
    });
  }

  Future<void> _handleBridge(HttpRequest r) async {
    try {
      if (r.method != 'POST' ||
          r.uri.path != '/bridge' ||
          r.headers.value('origin') != null ||
          r.headers.value('authorization') != 'Bearer $_bridgeToken') {
        r.response.statusCode = 403;
        return;
      }
      final bytes = <int>[];
      await for (final part in r.timeout(const Duration(seconds: 3))) {
        if (bytes.length + part.length > 400000) {
          r.response.statusCode = 413;
          return;
        }
        bytes.addAll(part);
      }
      final json = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      _lastHello = DateTime.now();
      if (json['action'] == 'show') await show();
      if (json['action'] == 'clipboard' && controller.captureEnabled) {
        controller.observe(json['text'] as String?);
      }
      r.response.headers.contentType = ContentType.json;
      _lastReportedCaptureEnabled = controller.captureEnabled;
      r.response.write(
        jsonEncode({
          'enabled': controller.captureEnabled,
          'shortcut': accelerator,
        }),
      );
      notifyListeners();
    } catch (_) {
      r.response.statusCode = 400;
    } finally {
      await r.response.close();
    }
  }

  Future<void> show() async {
    if (!enabled) return;
    await windowManager.show();
    await windowManager.restore();
    await windowManager.focus();
    unawaited(controller.refresh());
  }

  Future<void> hide() async {
    if (!enabled) return;
    if (canHide) {
      await windowManager.hide();
    } else {
      await windowManager.minimize();
    }
  }

  @override
  void onWindowClose() {
    unawaited(hide());
  }

  @override
  void onTrayIconMouseDown() {
    unawaited(show());
  }

  @override
  void onTrayIconRightMouseDown() {
    unawaited(trayManager.popUpContextMenu());
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    if (menuItem.key == 'show') unawaited(show());
    if (menuItem.key == 'quit') unawaited(quit());
  }

  Future<void> shutdown() async {
    controller.onSessionChanged = null;
    _health?.cancel();
    _linux.setMethodCallHandler(null);
    if (watching) {
      await _linux.invokeMethod<void>('stop');
      watching = false;
    }
    if (hotkeyReady) {
      await hotKeyManager.unregister(shortcut);
      hotkeyReady = false;
    }
    await _bridge?.close(force: true);
    if (_config != null && await _config!.exists()) await _config!.delete();
    if (trayReady) await trayManager.destroy();
    windowManager.removeListener(this);
    trayManager.removeListener(this);
  }

  Future<void> quit() async {
    await shutdown();
    await windowManager.setPreventClose(false);
    await windowManager.destroy();
  }
}
