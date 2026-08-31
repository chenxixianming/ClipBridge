import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:hotkey_manager/hotkey_manager.dart';

import 'controller.dart';
import 'desktop.dart';
import 'models.dart';

const ink = Color(0xFF172E2B);
const accent = Color(0xFF087F6B);
const canvas = Color(0xFFF5F7F4);
const muted = Color(0xFF657773);

class ClipBridgeApp extends StatelessWidget {
  const ClipBridgeApp({
    super.key,
    required this.controller,
    required this.desktop,
  });
  final ClipController controller;
  final DesktopIntegration desktop;
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'ClipBridge',
    debugShowCheckedModeBanner: false,
    locale: const Locale('zh', 'CN'),
    supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: canvas,
      colorScheme: ColorScheme.fromSeed(
        seedColor: accent,
        surface: Colors.white,
      ),
      textTheme: ThemeData.light().textTheme.apply(
        bodyColor: ink,
        displayColor: ink,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFDCE5DF)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFDCE5DF)),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: Colors.white,
          minimumSize: const Size(0, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    ),
    home: ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        if (!controller.ready) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        return controller.loggedIn
            ? ClipboardHome(controller: controller, desktop: desktop)
            : LoginPage(controller: controller);
      },
    ),
  );
}

class Brand extends StatelessWidget {
  const Brand({super.key, this.large = false});
  final bool large;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: large ? 52 : 38,
        height: large ? 52 : 38,
        decoration: BoxDecoration(
          color: accent,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(
          Icons.content_paste_rounded,
          color: Colors.white,
          size: large ? 28 : 22,
        ),
      ),
      const SizedBox(width: 12),
      Text(
        'ClipBridge',
        style: TextStyle(
          fontSize: large ? 28 : 21,
          fontWeight: FontWeight.w800,
          letterSpacing: -.7,
        ),
      ),
    ],
  );
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key, required this.controller});
  final ClipController controller;
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final url = TextEditingController(
    text: const String.fromEnvironment('CLIPBRIDGE_SERVER', defaultValue: ''),
  );
  final user = TextEditingController();
  final password = TextEditingController();
  final name = TextEditingController(
    text: Platform.isAndroid ? '我的手机' : Platform.localHostname,
  );
  bool register = false, obscure = true, consent = false;
  bool insecureConsent = false;
  bool get usesHttp => Uri.tryParse(url.text.trim())?.scheme == 'http';
  @override
  void dispose() {
    url.dispose();
    user.dispose();
    password.dispose();
    name.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (widget.controller.busy || !consent || (usesHttp && !insecureConsent)) {
      return;
    }
    await widget.controller.signIn(
      url: url.text,
      user: user.text,
      password: password.text,
      name: name.text,
      register: register,
    );
    if (widget.controller.loggedIn) password.clear();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Brand(large: true),
                ),
                const SizedBox(height: 30),
                const Text(
                  '复制一次，\n在你的设备间接着用。',
                  style: TextStyle(
                    fontSize: 30,
                    height: 1.3,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  '每台设备最近 10 条 · 内容端到端加密',
                  style: TextStyle(color: muted),
                ),
                const SizedBox(height: 28),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('登录账号')),
                    ButtonSegment(value: true, label: Text('创建账号')),
                  ],
                  selected: {register},
                  onSelectionChanged: widget.controller.busy
                      ? null
                      : (v) => setState(() => register = v.first),
                ),
                const SizedBox(height: 22),
                TextField(
                  controller: url,
                  onChanged: (_) => setState(() => insecureConsent = false),
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: '同步服务器',
                    hintText: 'http://192.168.1.100:8788',
                    helperText: '填写你自己的局域网服务器地址，所有设备保持一致',
                    prefixIcon: Icon(Icons.dns_outlined),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: user,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: const InputDecoration(
                    labelText: '账号',
                    hintText: '例如 myname',
                    prefixIcon: Icon(Icons.person_outline),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: password,
                  obscureText: obscure,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: '密码（至少 12 个字符）',
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: IconButton(
                      tooltip: obscure ? '显示密码' : '隐藏密码',
                      onPressed: () => setState(() => obscure = !obscure),
                      icon: Icon(
                        obscure
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: name,
                  decoration: const InputDecoration(
                    labelText: '这台设备的名称',
                    prefixIcon: Icon(Icons.devices_outlined),
                  ),
                ),
                const SizedBox(height: 16),
                CheckboxListTile(
                  value: consent,
                  onChanged: (v) => setState(() => consent = v ?? false),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(
                    widget.controller.desktop
                        ? '登录后自动同步本机新复制的文本'
                        : '仅在我点击上传时共享剪贴板',
                    style: const TextStyle(fontSize: 14),
                  ),
                  subtitle: const Text(
                    '剪贴板可能包含密码等敏感信息；可随时暂停。',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
                if (usesHttp)
                  CheckboxListTile(
                    value: insecureConsent,
                    onChanged: (v) =>
                        setState(() => insecureConsent = v ?? false),
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: const Text('我确认这是可信的私人局域网'),
                    subtitle: const Text(
                      'HTTP 会明文传输认证凭据，可能被截获或篡改。内容加密不能保护登录凭据；公共 Wi-Fi 请使用 HTTPS。',
                    ),
                  ),
                if (register)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 16),
                    child: Text(
                      '请妥善保存密码。第一版不提供找回密码或恢复加密内容的功能。',
                      style: TextStyle(color: muted, fontSize: 12),
                    ),
                  ),
                if (widget.controller.error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Notice(widget.controller.error!, warning: true),
                  ),
                FilledButton(
                  onPressed:
                      !consent ||
                          widget.controller.busy ||
                          (usesHttp && !insecureConsent)
                      ? null
                      : submit,
                  child: widget.controller.busy
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(register ? '创建账号并连接' : '登录并连接'),
                ),
                const SizedBox(height: 18),
                const Text(
                  '服务器只保存密文；本机密钥保存在系统安全存储中。',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: muted, fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class Notice extends StatelessWidget {
  const Notice(this.text, {super.key, this.warning = false});
  final String text;
  final bool warning;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: warning ? const Color(0xFFFFF1D8) : const Color(0xFFE6F3ED),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          warning ? Icons.info_outline : Icons.lock_outline,
          size: 18,
          color: warning ? const Color(0xFF8B6019) : accent,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 13,
              height: 1.5,
              color: warning ? const Color(0xFF8B6019) : accent,
            ),
          ),
        ),
      ],
    ),
  );
}

class ClipboardHome extends StatefulWidget {
  const ClipboardHome({
    super.key,
    required this.controller,
    required this.desktop,
  });
  final ClipController controller;
  final DesktopIntegration desktop;
  @override
  State<ClipboardHome> createState() => _ClipboardHomeState();
}

class _ClipboardHomeState extends State<ClipboardHome>
    with WidgetsBindingObserver {
  String? selectedDevice;
  String query = '';
  int selectedIndex = 0;
  bool actionBusy = false;
  final search = TextEditingController();
  ClipController get c => widget.controller;
  DesktopIntegration get desktop => widget.desktop;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    search.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(c.refresh());
      unawaited(c.flush());
    }
  }

  Future<void> action(Future<void> Function() work, {String? success}) async {
    if (actionBusy) return;
    setState(() => actionBusy = true);
    try {
      await work();
      if (mounted && success != null) message(success);
    } catch (e) {
      if (mounted) message(ClipController.friendly(e));
    } finally {
      if (mounted) setState(() => actionBusy = false);
    }
  }

  void message(String text) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
    );
  }

  Future<bool> confirm(String title, String text) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('确认'),
            ),
          ],
        ),
      ) ??
      false;
  List<ClipEntry> get visible {
    final items = c.devices
        .where((d) => selectedDevice == null || d.id == selectedDevice)
        .expand((d) => d.entries)
        .where(
          (e) =>
              query.isEmpty ||
              (e.text ?? '').toLowerCase().contains(query.toLowerCase()),
        )
        .toList();
    items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return items;
  }

  Future<void> copy(ClipEntry e) => action(() async {
    await c.copyEntry(e);
    if (c.desktop) await desktop.hide();
  }, success: '已复制到本机，可直接粘贴');
  IconData platformIcon(String platform) => switch (platform) {
    'android' => Icons.phone_android_rounded,
    'windows' => Icons.desktop_windows_rounded,
    _ => Icons.laptop_rounded,
  };
  String deviceLabel(String id) {
    for (final d in c.devices) {
      if (d.id == id) return d.name;
    }
    return '未知设备';
  }

  String timestamp(DateTime value) {
    final t = value.toLocal();
    return '${t.month.toString().padLeft(2, '0')}/${t.day.toString().padLeft(2, '0')} ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: desktop,
    builder: (context, _) {
      final entries = visible;
      if (selectedIndex >= entries.length) selectedIndex = 0;
      return Scaffold(
        body: SafeArea(
          child: Focus(
            autofocus: true,
            onKeyEvent: (node, event) {
              if (event is! KeyDownEvent) return KeyEventResult.ignored;
              if (event.logicalKey == LogicalKeyboardKey.escape && c.desktop) {
                unawaited(desktop.hide());
                return KeyEventResult.handled;
              }
              if (entries.isEmpty) return KeyEventResult.ignored;
              if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                setState(
                  () => selectedIndex = (selectedIndex + 1) % entries.length,
                );
                return KeyEventResult.handled;
              }
              if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                setState(
                  () => selectedIndex =
                      (selectedIndex - 1 + entries.length) % entries.length,
                );
                return KeyEventResult.handled;
              }
              if (event.logicalKey == LogicalKeyboardKey.enter) {
                unawaited(copy(entries[selectedIndex]));
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 20, 16, 18),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Brand(),
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: c.online
                              ? const Color(0xFFE4F2E9)
                              : const Color(0xFFFFF1D8),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.circle,
                              size: 7,
                              color: c.online ? accent : Colors.orange,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              c.online ? '已连接' : '离线重连中',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton(
                        tooltip: '设置与快捷键',
                        onPressed: settings,
                        icon: const Icon(Icons.tune_rounded),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, color: Color(0xFFE0E7E2)),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final wide = constraints.maxWidth >= 760;
                      return Row(
                        children: [
                          if (wide) SizedBox(width: 230, child: sidebar()),
                          Expanded(
                            child: Padding(
                              padding: EdgeInsets.all(wide ? 28 : 18),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              selectedDevice == null
                                                  ? '共享剪贴板'
                                                  : deviceLabel(
                                                      selectedDevice!,
                                                    ),
                                              style: const TextStyle(
                                                fontSize: 27,
                                                fontWeight: FontWeight.w700,
                                                letterSpacing: -.7,
                                              ),
                                            ),
                                            const SizedBox(height: 7),
                                            const Text(
                                              '每台设备保留最近 10 条，新的替换最旧的。',
                                              style: TextStyle(
                                                fontSize: 13,
                                                color: muted,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: '刷新记录',
                                        onPressed: () => action(c.refresh),
                                        icon: const Icon(Icons.refresh_rounded),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 20),
                                  if (!wide)
                                    Padding(
                                      padding: const EdgeInsets.only(
                                        bottom: 14,
                                      ),
                                      child: SingleChildScrollView(
                                        scrollDirection: Axis.horizontal,
                                        child: Row(
                                          children: [
                                            ChoiceChip(
                                              label: const Text('全部设备'),
                                              selected: selectedDevice == null,
                                              onSelected: (_) => setState(
                                                () => selectedDevice = null,
                                              ),
                                            ),
                                            for (final d in c.devices)
                                              Padding(
                                                padding: const EdgeInsets.only(
                                                  left: 8,
                                                ),
                                                child: ChoiceChip(
                                                  label: Text(
                                                    '${d.name} · ${d.entries.length}/10',
                                                  ),
                                                  selected:
                                                      selectedDevice == d.id,
                                                  onSelected: (_) => setState(
                                                    () => selectedDevice = d.id,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  TextField(
                                    controller: search,
                                    onChanged: (v) => setState(() {
                                      query = v;
                                      selectedIndex = 0;
                                    }),
                                    decoration: InputDecoration(
                                      hintText: '搜索复制过的文字或链接',
                                      prefixIcon: const Icon(
                                        Icons.search_rounded,
                                      ),
                                      suffixIcon: query.isEmpty
                                          ? null
                                          : IconButton(
                                              tooltip: '清除搜索',
                                              onPressed: () {
                                                search.clear();
                                                setState(() => query = '');
                                              },
                                              icon: const Icon(
                                                Icons.close,
                                                size: 18,
                                              ),
                                            ),
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                  if (c.desktop)
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 8,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        FilterChip(
                                          selected: !c.paused,
                                          label: Text(
                                            c.paused ? '自动同步已暂停' : '自动同步已开启',
                                          ),
                                          avatar: Icon(
                                            c.paused
                                                ? Icons.pause_circle_outline
                                                : Icons.sync,
                                            size: 18,
                                          ),
                                          onSelected: (v) =>
                                              action(() => c.setPaused(!v)),
                                        ),
                                        Text(
                                          '待上传 ${c.outbox.entries.length} 条',
                                          style: const TextStyle(
                                            color: muted,
                                            fontSize: 12,
                                          ),
                                        ),
                                        TextButton.icon(
                                          onPressed: actionBusy
                                              ? null
                                              : () => action(
                                                  c.uploadClipboard,
                                                  success: '已加入上传队列',
                                                ),
                                          icon: const Icon(
                                            Icons.upload_rounded,
                                            size: 18,
                                          ),
                                          label: const Text('手动上传'),
                                        ),
                                      ],
                                    )
                                  else
                                    SizedBox(
                                      width: double.infinity,
                                      child: FilledButton.icon(
                                        onPressed: actionBusy
                                            ? null
                                            : () => action(
                                                c.uploadClipboard,
                                                success: '已加入上传队列',
                                              ),
                                        icon: const Icon(Icons.upload_rounded),
                                        label: Text(
                                          '上传当前剪贴板${c.outbox.entries.isEmpty ? '' : ' · 待上传 ${c.outbox.entries.length} 条'}',
                                        ),
                                      ),
                                    ),
                                  if (desktop.gnome &&
                                      !desktop.extensionConnected)
                                    const Padding(
                                      padding: EdgeInsets.only(top: 12),
                                      child: Notice(
                                        'GNOME Wayland 需要启用 ClipBridge Companion 扩展，才能后台自动同步和使用快捷键。当前仍可手动上传。',
                                        warning: true,
                                      ),
                                    ),
                                  if (desktop.warning != null)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 12),
                                      child: Notice(
                                        desktop.warning!,
                                        warning: true,
                                      ),
                                    ),
                                  if (c.error != null)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 12),
                                      child: Notice(c.error!, warning: true),
                                    ),
                                  const SizedBox(height: 18),
                                  Expanded(
                                    child: entries.isEmpty
                                        ? empty()
                                        : ListView.separated(
                                            itemCount: entries.length,
                                            separatorBuilder: (_, _) =>
                                                const SizedBox(height: 10),
                                            itemBuilder: (context, i) =>
                                                entryCard(entries[i], i),
                                          ),
                                  ),
                                  const SizedBox(height: 12),
                                  Row(
                                    children: [
                                      const Icon(
                                        Icons.lock_outline,
                                        size: 13,
                                        color: muted,
                                      ),
                                      const SizedBox(width: 5),
                                      const Expanded(
                                        child: Text(
                                          '收到的内容不会自动覆盖本机剪贴板',
                                          style: TextStyle(
                                            color: muted,
                                            fontSize: 11,
                                          ),
                                        ),
                                      ),
                                      if (wide)
                                        const Text(
                                          '↑ ↓ 选择   ↵ 复制   Esc 收起',
                                          style: TextStyle(
                                            color: muted,
                                            fontSize: 11,
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget sidebar() => Container(
    decoration: const BoxDecoration(
      color: Color(0xFFEEF3EE),
      border: Border(right: BorderSide(color: Color(0xFFE0E7E2))),
    ),
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 10, vertical: 16),
          child: Text(
            '我的设备',
            style: TextStyle(
              color: muted,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 2,
            ),
          ),
        ),
        deviceTile(
          null,
          '全部设备',
          Icons.devices_rounded,
          c.devices.fold(0, (n, d) => n + d.entries.length),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: ListView(
            children: [
              for (final d in c.devices)
                deviceTile(
                  d.id,
                  d.name,
                  platformIcon(d.platform),
                  d.entries.length,
                ),
            ],
          ),
        ),
        const Notice('只保留需要的 10 条。\n内容在设备上加密后传输。'),
        const SizedBox(height: 20),
        Row(
          children: [
            CircleAvatar(
              radius: 17,
              backgroundColor: const Color(0xFFD6E6DB),
              child: Text(
                c.username.isEmpty ? '?' : c.username[0].toUpperCase(),
                style: const TextStyle(color: ink, fontSize: 13),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    c.username,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                  Text(
                    '已连接 ${c.devices.length} 台设备',
                    style: const TextStyle(fontSize: 11, color: muted),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
      ],
    ),
  );

  Widget deviceTile(String? id, String title, IconData icon, int count) {
    final selected = selectedDevice == id;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: selected ? Colors.white : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() {
            selectedDevice = id;
            selectedIndex = 0;
          }),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
            child: Row(
              children: [
                Icon(icon, size: 19, color: selected ? accent : muted),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                      if (id == c.deviceId)
                        const Text(
                          '本机',
                          style: TextStyle(color: muted, fontSize: 10),
                        ),
                    ],
                  ),
                ),
                Text(
                  id == null ? '$count' : '$count/10',
                  style: const TextStyle(color: muted, fontSize: 11),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget empty() => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: const Color(0xFFE7EFE7),
            borderRadius: BorderRadius.circular(24),
          ),
          child: const Icon(
            Icons.content_paste_search_rounded,
            size: 42,
            color: accent,
          ),
        ),
        const SizedBox(height: 20),
        Text(
          query.isEmpty ? '你的下一次复制，会出现在这里' : '没有匹配的记录',
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 9),
        Text(
          query.isEmpty
              ? (c.desktop ? '复制一段文字，或先试试手动上传。' : '复制一段文字，再点击上方的上传按钮。')
              : '换一个关键词试试。',
          style: const TextStyle(color: muted, fontSize: 13),
        ),
      ],
    ),
  );

  Widget entryCard(ClipEntry entry, int index) {
    final selected = index == selectedIndex;
    final isLink = (entry.text ?? '').startsWith(RegExp(r'https?://'));
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: entry.text == null ? null : () => copy(entry),
        onHover: (hover) {
          if (hover) setState(() => selectedIndex = index);
        },
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? accent.withValues(alpha: .5)
                  : const Color(0xFFE0E7E2),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: canvas,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  isLink ? Icons.link : Icons.notes_rounded,
                  size: 18,
                  color: accent,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.text ?? '无法解密此记录，请确认所有设备使用相同账号密码。',
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.5,
                        color: entry.decryptFailed
                            ? Colors.orange.shade800
                            : ink,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        Text(
                          deviceLabel(entry.deviceId),
                          style: const TextStyle(
                            fontSize: 11,
                            color: accent,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          timestamp(entry.createdAt),
                          style: const TextStyle(fontSize: 11, color: muted),
                        ),
                        if (entry.deviceId == c.deviceId)
                          const Text(
                            '本机',
                            style: TextStyle(fontSize: 11, color: muted),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                tooltip: '记录操作',
                icon: const Icon(Icons.more_horiz, size: 20, color: muted),
                onSelected: (v) async {
                  if (v == 'preview') {
                    await showDialog<void>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('完整内容'),
                        content: SizedBox(
                          width: 560,
                          child: SingleChildScrollView(
                            child: SelectableText(entry.text ?? '无法解密'),
                          ),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('关闭'),
                          ),
                        ],
                      ),
                    );
                  }
                  if (v == 'delete' &&
                      await confirm(
                        '删除这条记录？',
                        '该记录将从此账号的共享列表中删除；已经复制出去的内容不会被清除。',
                      )) {
                    await action(() => c.deleteEntry(entry.id));
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'preview', child: Text('查看完整内容')),
                  PopupMenuItem(value: 'delete', child: Text('删除记录')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> settings() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('设置与设备'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '账号：${c.username}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Text(
                  c.server,
                  style: const TextStyle(color: muted, fontSize: 12),
                ),
                const SizedBox(height: 20),
                if (c.desktop)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.keyboard_outlined),
                    title: const Text('弹出共享剪贴板'),
                    subtitle: Text(desktop.shortcutLabel),
                    trailing: TextButton(
                      onPressed: () async {
                        Navigator.pop(ctx);
                        await recordShortcut();
                      },
                      child: const Text('修改'),
                    ),
                  ),
                const Divider(),
                const Text(
                  '已登录设备',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
                for (final d in c.devices)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(platformIcon(d.platform)),
                    title: Text(d.name),
                    subtitle: Text(
                      '${d.entries.length}/10 条${d.id == c.deviceId ? ' · 本机' : ''}',
                    ),
                    trailing: IconButton(
                      tooltip: '移除设备',
                      icon: const Icon(Icons.link_off_rounded),
                      onPressed: () async {
                        Navigator.pop(ctx);
                        if (await confirm(
                          '移除 ${d.name}？',
                          '这会删除该设备的共享记录并撤销当前登录；重新登录账号后仍可添加设备。',
                        )) {
                          await action(() => c.removeDevice(d.id));
                        }
                      },
                    ),
                  ),
                const SizedBox(height: 12),
                const Text(
                  '图片和文件暂不支持。离线仅保存本机最近 10 条待上传密文；收到远端记录不会自动粘贴。',
                  style: TextStyle(color: muted, fontSize: 12, height: 1.6),
                ),
              ],
            ),
          ),
        ),
        actions: [
          if (c.desktop)
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                unawaited(desktop.quit());
              },
              child: const Text('退出软件'),
            ),
          TextButton(
            onPressed: () async {
              Navigator.pop(ctx);
              if (await confirm('退出账号？', '退出会清除本机密钥和待上传记录，但保留服务器上已有的最近记录。')) {
                await action(c.signOut);
              }
            },
            child: const Text('退出账号'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('完成'),
          ),
        ],
      ),
    );
  }

  Future<void> recordShortcut() async {
    HotKey? recorded;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: const Text('设置弹出快捷键'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('按下修饰键和一个字母，例如 Ctrl + Alt + V。请避开系统已有快捷键。'),
                const SizedBox(height: 24),
                HotKeyRecorder(
                  onHotKeyRecorded: (key) => update(() => recorded = key),
                ),
                if (desktop.gnome)
                  const Padding(
                    padding: EdgeInsets.only(top: 16),
                    child: Text(
                      'GNOME 扩展会在约 5 秒内应用新组合。',
                      style: TextStyle(color: muted, fontSize: 12),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: recorded == null
                  ? null
                  : () async {
                      try {
                        await desktop.setShortcut(recorded!);
                        if (ctx.mounted) Navigator.pop(ctx);
                      } catch (e) {
                        if (mounted) message(ClipController.friendly(e));
                      }
                    },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
  }
}
