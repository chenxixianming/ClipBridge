import 'dart:io';

import 'package:clipbridge/controller.dart';
import 'package:clipbridge/desktop.dart';
import 'package:clipbridge/models.dart';
import 'package:clipbridge/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class TestController extends ClipController {
  TestController({this.signedIn = true, this.isDesktop = true}) {
    ready = true;
    online = true;
  }
  final bool signedIn, isDesktop;
  String? copied;
  int uploads = 0;
  @override
  bool get loggedIn => signedIn;
  @override
  bool get desktop => isDesktop;
  @override
  String get username => 'test-user';
  @override
  String get deviceId => 'linux-test-device';
  @override
  String get server => 'https://clipboard.example.test';
  @override
  Future<void> refresh() async {}
  @override
  Future<void> flush() async {}
  @override
  Future<void> uploadClipboard() async {
    uploads++;
  }

  @override
  Future<void> copyEntry(ClipEntry entry) async {
    copied = entry.text;
  }
}

class TestDesktop extends DesktopIntegration {
  TestDesktop(super.controller);
  @override
  bool get enabled => false;
  @override
  bool get gnome => false;
  @override
  bool get wayland => false;
  @override
  Future<void> hide() async {}
}

ClipEntry sample(String id, String device, String text) => ClipEntry(
  id: id,
  deviceId: device,
  nonce: 'test-only',
  ciphertext: 'test-only',
  createdAt: DateTime.utc(2026, 8, 31, 10, 30),
  text: text,
);
TestController populated({bool desktop = true}) {
  final c = TestController(isDesktop: desktop);
  c.devices = [
    ClipDevice(
      id: 'linux-test-device',
      name: '工作电脑',
      platform: 'linux',
      entries: [
        sample('1', 'linux-test-device', '把想法从一台设备，带到另一台。'),
        sample('2', 'linux-test-device', 'https://docs.flutter.dev/'),
        sample('3', 'linux-test-device', '周末计划：整理笔记，读完一本书。'),
      ],
    ),
    ClipDevice(
      id: 'android-test-device',
      name: '我的手机',
      platform: 'android',
      entries: [sample('4', 'android-test-device', '下次会议：周三 14:30，讨论第一版同步体验。')],
    ),
    ClipDevice(
      id: 'windows-test-device',
      name: '家用电脑',
      platform: 'windows',
      entries: [],
    ),
  ];
  return c;
}

Future<void> mount(WidgetTester tester, TestController c, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(c.dispose);
  await tester.pumpWidget(
    ClipBridgeApp(controller: c, desktop: TestDesktop(c)),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
    // A local CJK font makes optional visual QA images readable. Not required by CI.
    final font = File('/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc');
    if (await font.exists()) {
      final loader = FontLoader('Roboto')
        ..addFont(Future.value(ByteData.sublistView(await font.readAsBytes())));
      await loader.load();
    }
  });
  testWidgets('desktop search and selection copy the chosen record', (
    tester,
  ) async {
    final c = populated();
    await mount(tester, c, const Size(1000, 740));
    expect(find.text('共享剪贴板'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '会议');
    await tester.pumpAndSettle();
    expect(find.text('把想法从一台设备，带到另一台。'), findsNothing);
    await tester.tap(find.text('下次会议：周三 14:30，讨论第一版同步体验。'));
    await tester.pumpAndSettle();
    expect(c.copied, '下次会议：周三 14:30，讨论第一版同步体验。');
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'Android offers explicit upload and never starts automatic upload',
    (tester) async {
      final c = populated(desktop: false);
      await mount(tester, c, const Size(390, 844));
      expect(c.uploads, 0);
      expect(find.text('自动同步已开启'), findsNothing);
      await tester.tap(find.text('上传当前剪贴板'));
      await tester.pumpAndSettle();
      expect(c.uploads, 1);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('login requires consent before connection', (tester) async {
    final c = TestController(signedIn: false);
    await mount(tester, c, const Size(440, 900));
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '登录并连接'),
    );
    expect(button.onPressed, isNull);
    expect(tester.takeException(), isNull);
  });
  testWidgets('HTTP requires separate consent and changing URL resets it', (
    tester,
  ) async {
    final c = TestController(signedIn: false);
    await mount(tester, c, const Size(600, 1400));
    final address = find.byType(TextField).first;
    final button = find.widgetWithText(FilledButton, '登录并连接');
    await tester.enterText(address, 'http://192.168.1.100:8788');
    await tester.pumpAndSettle();
    await tester.tap(find.byType(CheckboxListTile).first);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    await tester.tap(find.byType(CheckboxListTile).last);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
    await tester.enterText(address, 'http://192.168.1.101:8788');
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    expect(tester.takeException(), isNull);
  });
  testWidgets('desktop and phone visual QA', (tester) async {
    if (!const bool.fromEnvironment('VISUAL_QA')) return;
    final c = populated();
    await mount(tester, c, const Size(1000, 740));
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/desktop.png'),
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    final phone = populated(desktop: false);
    await mount(tester, phone, const Size(390, 844));
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/android.png'),
    );
    expect(tester.takeException(), isNull);
  });
}
