import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:clipbridge/api.dart';
import 'package:clipbridge/controller.dart';
import 'package:clipbridge/crypto.dart';
import 'package:clipbridge/desktop.dart';
import 'package:clipbridge/models.dart';
import 'package:clipbridge/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:window_manager/window_manager.dart';

Future<void> eventually(
  FutureOr<bool> Function() condition,
  String message,
) async {
  final deadline = DateTime.now().add(const Duration(seconds: 20));
  while (!await condition()) {
    if (DateTime.now().isAfter(deadline)) throw StateError(message);
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'native Linux clipboard, encrypted sync, retention and global hotkey',
    (tester) async {
      // These guards run before any secure-storage or OS clipboard access.
      expect(Platform.environment['CLIPBRIDGE_NATIVE_TEST'], '1');
      final wayland = Platform.environment['CLIPBRIDGE_TEST_WAYLAND'] == '1';
      expect(
        Platform.environment['XDG_SESSION_TYPE'],
        wayland ? 'wayland' : 'x11',
      );
      expect(
        Platform.environment['XDG_DATA_HOME'],
        contains('clipbridge-native-'),
      );
      final server = Platform.environment['CLIPBRIDGE_TEST_SERVER']!;
      final root = Platform.environment['CLIPBRIDGE_PROJECT_ROOT']!;
      final report = Platform.environment['CLIPBRIDGE_REPORT_DIR']!;
      final controller = ClipController();
      final desktop = DesktopIntegration(controller);
      final imageKey = GlobalKey();
      final remote = ApiClient(validateServer(server));
      const username = 'native-test-user';
      const password = 'isolated-test-password-2026';
      try {
        await controller.initialize();
        expect(controller.loggedIn, isFalse);
        expect(
          controller.error,
          isNull,
          reason: 'fresh isolated keyring must be readable',
        );
        await tester.pumpWidget(
          RepaintBoundary(
            key: imageKey,
            child: ClipBridgeApp(controller: controller, desktop: desktop),
          ),
        );
        await desktop.initialize();
        await desktop.show();
        await controller.signIn(
          url: server,
          user: username,
          password: password,
          name: 'Linux 原生测试',
          register: true,
        );
        expect(controller.loggedIn, isTrue, reason: controller.error);
        if (wayland) {
          await eventually(
            () => desktop.extensionCaptureReady,
            'GNOME companion did not connect and enable capture',
          );
          // Wayland requires an actual input serial to change the selection.
          // Give this test window focus using only the private Xvfb display.
          final focus = await Process.run('python3', [
            '$root/scripts/native-input.py',
            '--prime',
          ]);
          expect(focus.exitCode, 0, reason: focus.stderr.toString());
          await Future<void>.delayed(const Duration(milliseconds: 300));
        } else {
          expect(desktop.watching, isTrue);
          expect(desktop.hotkeyReady, isTrue);
        }
        await tester.pumpAndSettle();

        final keys = await deriveKeys(username, password);
        final phoneId = newId();
        final auth = await remote.request('POST', '/v1/login', {
          'username': username,
          'authKey': keys.authKey,
          'deviceId': phoneId,
          'deviceSecret': newId(),
          'deviceName': 'Android 联调设备',
          'platform': 'android',
        });
        remote.token = auth['token'] as String;
        final phoneEntry = await Vault(keys.encryptionKey)
            .encrypt('手机手动上传的测试文字', username, phoneId);
        await remote.request('POST', '/v1/entries', phoneEntry.uploadJson());
        await eventually(
          () => controller.devices.any(
            (d) => d.id == phoneId && d.entries.isNotEmpty,
          ),
          'remote encrypted entry did not reach the native client through SSE',
        );

        for (var i = 0; i < 12; i++) {
          await Clipboard.setData(ClipboardData(text: '原生复制测试 $i'));
          await eventually(
            () =>
                controller.devices.any(
                  (d) =>
                      d.id == controller.deviceId &&
                      d.entries.isNotEmpty &&
                      d.entries.first.text == '原生复制测试 $i',
                ) &&
                controller.outbox.entries.isEmpty,
            'GTK clipboard event $i was not encrypted and uploaded',
          );
        }
        var local = controller.devices.singleWhere(
          (d) => d.id == controller.deviceId,
        );
        expect(local.entries.length, 10);
        expect(local.entries.first.text, '原生复制测试 11');
        expect(local.entries.last.text, '原生复制测试 2');
        final oldIds = local.entries.map((e) => e.id).toList();
        final downloaded = controller.devices
            .singleWhere((d) => d.id == phoneId)
            .entries
            .single;
        await controller.copyEntry(downloaded);
        await Future<void>.delayed(const Duration(milliseconds: 500));
        await controller.refresh();
        expect(
          (await Clipboard.getData(Clipboard.kTextPlain))?.text,
          '手机手动上传的测试文字',
        );
        local = controller.devices.singleWhere(
          (d) => d.id == controller.deviceId,
        );
        expect(
          local.entries.map((e) => e.id),
          oldIds,
          reason: 'shared selection must not re-upload',
        );

        await controller.setPaused(true);
        await Clipboard.setData(const ClipboardData(text: '暂停期间不上传'));
        await Future<void>.delayed(const Duration(milliseconds: 500));
        expect(controller.outbox.entries, isEmpty);
        await controller.setPaused(false);
        if (wayland) {
          await eventually(
            () => desktop.extensionCaptureReady,
            'GNOME companion did not resume capture',
          );
        }
        await Clipboard.setData(const ClipboardData(text: '恢复后自动上传'));
        await eventually(
          () => controller.devices.any(
            (d) =>
                d.id == controller.deviceId &&
                d.entries.first.text == '恢复后自动上传',
          ),
          'resume did not restore capture',
        );

        await desktop.hide();
        expect(await windowManager.isVisible(), isFalse);
        final input = await Process.run('python3', [
          '$root/scripts/native-input.py',
        ]);
        expect(input.exitCode, 0, reason: input.stderr.toString());
        await eventually(
          windowManager.isVisible,
          'global Ctrl+Alt+V failed to show the panel',
        );
        await tester.pumpAndSettle();
        final boundary =
            imageKey.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final rendered = await boundary.toImage(pixelRatio: 1);
        final bytes = await rendered.toByteData(format: ui.ImageByteFormat.png);
        await File('$report/${wayland ? 'gnome' : 'linux'}-native.png')
            .writeAsBytes(bytes!.buffer.asUint8List());
        rendered.dispose();
        expect(tester.takeException(), isNull);
        await controller.signOut();
        expect(controller.loggedIn, isFalse);
      } finally {
        remote.close();
        await desktop.shutdown();
        await tester.pumpWidget(const SizedBox());
        controller.dispose();
      }
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
