import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'api.dart';
import 'crypto.dart';
import 'models.dart';

class ClipController extends ChangeNotifier {
  final _storage = const FlutterSecureStorage();
  final gate = ClipboardGate();
  final outbox = Outbox();
  ApiClient? _api;
  Vault? _vault;
  Map<String, dynamic>? _session;
  Future<void> _writes = Future.value();
  Future<void> _captures = Future.value();
  bool ready = false, busy = false, online = false, paused = false;
  String? error;
  List<ClipDevice> devices = [];
  int _epoch = 0, _revision = -1;
  bool _flushing = false, _refreshing = false, _refreshAgain = false;
  Timer? _retry;
  Future<void> Function()? onSessionChanged;
  bool get loggedIn => _session != null;
  bool get desktop => Platform.isLinux || Platform.isWindows;
  bool get captureEnabled => loggedIn && desktop && !paused;
  String get username => _session?['username'] as String? ?? '';
  String get deviceId => _session?['deviceId'] as String? ?? '';
  String get server => _session?['server'] as String? ?? '';
  String get deviceName => _session?['deviceName'] as String? ?? '';

  Future<void> initialize() async {
    try {
      final saved = await _storage.read(key: 'active-session-v1');
      if (saved != null) {
        _session = jsonDecode(saved) as Map<String, dynamic>;
        _api = ApiClient(
          validateServer(server),
          token: _session!['token'] as String,
        );
        _vault = Vault(base64Decode(_session!['encryptionKey'] as String));
        paused = _session!['paused'] as bool? ?? false;
        outbox.restore(_session!['outbox'] as List? ?? []);
        _startConnection();
      }
    } catch (_) {
      _session = null;
      _api?.close();
      _api = null;
      error = '无法读取安全存储，请确认系统密钥环已解锁。';
    }
    ready = true;
    notifyListeners();
  }

  Future<void> signIn({
    required String url,
    required String user,
    required String password,
    required String name,
    required bool register,
  }) async {
    if (busy || loggedIn) return;
    busy = true;
    error = null;
    notifyListeners();
    ApiClient? candidate;
    try {
      final base = validateServer(url);
      user = user.trim().toLowerCase();
      if (!RegExp(r'^[a-z0-9][a-z0-9_.-]{2,63}$').hasMatch(user)) {
        throw const FormatException('账号需为 3–64 位小写字母、数字、点、下划线或短横线');
      }
      if (password.length < 12) throw const FormatException('密码至少 12 个字符');
      if (name.trim().isEmpty || utf8.encode(name.trim()).length > 120) {
        throw const FormatException('请输入不超过 120 字节的设备名称');
      }
      final identityKey = 'identity:${base.toString()}:$user';
      final saved = await _storage.read(key: identityKey);
      final identity = saved == null
          ? {'id': newId(), 'secret': newId()}
          : jsonDecode(saved) as Map<String, dynamic>;
      await _storage.write(key: identityKey, value: jsonEncode(identity));
      final keys = await deriveKeys(user, password);
      candidate = ApiClient(base);
      final response = await candidate.request(
        'POST',
        register ? '/v1/register' : '/v1/login',
        {
          'username': user,
          'authKey': keys.authKey,
          'deviceId': identity['id'],
          'deviceSecret': identity['secret'],
          'deviceName': name.trim(),
          'platform': Platform.operatingSystem,
        },
      );
      candidate.token = response['token'] as String;
      final session = <String, dynamic>{
        'server': base.toString(),
        'username': user,
        'deviceId': identity['id'],
        'deviceName': name.trim(),
        'token': candidate.token,
        'encryptionKey': base64Encode(keys.encryptionKey),
        'paused': false,
        'outbox': <dynamic>[],
      };
      // Do not start automatic capture unless credentials were safely persisted.
      await _storage.write(
        key: 'active-session-v1',
        value: jsonEncode(session),
      );
      _session = session;
      _api = candidate;
      candidate = null;
      _vault = Vault(keys.encryptionKey);
      paused = false;
      outbox.entries.clear();
      _revision = -1;
      _startConnection();
      await onSessionChanged?.call();
    } catch (e) {
      error = friendly(e);
    } finally {
      candidate?.close();
      busy = false;
      notifyListeners();
    }
  }

  Future<void> _persist() {
    final session = _session;
    if (session == null) return Future.value();
    final json = jsonEncode({
      ...session,
      'paused': paused,
      'outbox': outbox.toJson(),
    });
    final epoch = _epoch;
    final next = _writes.catchError((Object _) {}).then((_) async {
      if (epoch == _epoch && loggedIn) {
        await _storage.write(key: 'active-session-v1', value: json);
      }
    });
    _writes = next;
    return next;
  }

  void _startConnection() {
    final epoch = ++_epoch;
    unawaited(_listen(epoch));
    _retry?.cancel();
    _retry = Timer.periodic(const Duration(seconds: 10), (_) {
      unawaited(refresh());
      unawaited(flush());
    });
    unawaited(refresh());
    unawaited(flush());
  }

  Future<void> _listen(int epoch) async {
    var delay = 1;
    while (loggedIn && epoch == _epoch) {
      try {
        await for (final revision in _api!.events()) {
          if (epoch != _epoch) return;
          online = true;
          delay = 1;
          if (revision != _revision) await refresh();
          await flush();
          notifyListeners();
        }
      } catch (e) {
        if (epoch != _epoch) return;
        if (e is ApiException && e.status == 401) {
          await _clear('登录已过期或设备已被移除，请重新登录。');
          return;
        }
      }
      if (epoch != _epoch) return;
      online = false;
      notifyListeners();
      await Future<void>.delayed(Duration(seconds: delay));
      delay = (delay * 2).clamp(1, 30);
    }
  }

  Future<void> refresh() async {
    if (!loggedIn) return;
    if (_refreshing) {
      _refreshAgain = true;
      return;
    }
    _refreshing = true;
    final epoch = _epoch;
    try {
      do {
        _refreshAgain = false;
        final snap = await _api!.request('GET', '/v1/snapshot');
        if (epoch != _epoch) return;
        final vault = _vault!, user = username;
        final next = <ClipDevice>[];
        for (final raw in snap['devices'] as List) {
          final d = raw as Map<String, dynamic>;
          final entries = <ClipEntry>[];
          for (final item in d['entries'] as List) {
            final e = ClipEntry.fromJson(item as Map<String, dynamic>);
            try {
              entries.add(e.decrypted(await vault.decrypt(e, user)));
            } catch (_) {
              entries.add(e.decrypted(null));
            }
          }
          next.add(
            ClipDevice(
              id: d['id'] as String,
              name: d['name'] as String,
              platform: d['platform'] as String,
              entries: entries,
            ),
          );
        }
        if (epoch != _epoch) return;
        devices = next;
        _revision = snap['revision'] as int;
        online = true;
        notifyListeners();
      } while (_refreshAgain && epoch == _epoch);
    } catch (e) {
      if (epoch == _epoch) {
        online = false;
        if (e is ApiException && e.status == 401) await _clear('登录已失效，请重新登录。');
        notifyListeners();
      }
    } finally {
      _refreshing = false;
    }
  }

  void observe(String? text) {
    if (!captureEnabled || !gate.accept(text)) return;
    unawaited(
      queueText(text!).catchError((Object e) {
        error = friendly(e);
        notifyListeners();
      }),
    );
  }

  Future<void> uploadClipboard() async {
    if (!loggedIn) return;
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    await queueText(data?.text ?? '');
  }

  Future<void> queueText(String text) async {
    validateText(text);
    final epoch = _epoch;
    final next = _captures.catchError((Object _) {}).then((_) async {
      if (!loggedIn || epoch != _epoch) return;
      final entry = await _vault!.encrypt(text, username, deviceId);
      if (epoch != _epoch) return;
      outbox.add(entry);
      try {
        await _persist();
      } catch (_) {
        paused = true;
        error = '无法安全保存待上传记录，自动同步已暂停。';
        notifyListeners();
        rethrow;
      }
      notifyListeners();
      unawaited(flush());
    });
    _captures = next;
    return next;
  }

  Future<void> flush() async {
    if (_flushing || !loggedIn || paused) return;
    _flushing = true;
    final epoch = _epoch;
    try {
      while (outbox.entries.isNotEmpty && epoch == _epoch && !paused) {
        final entry = outbox.entries.first;
        await _api!.request('POST', '/v1/entries', entry.uploadJson());
        if (epoch != _epoch) return;
        outbox.acknowledge(entry.id);
        await _persist();
        online = true;
        notifyListeners();
      }
      if (epoch == _epoch) await refresh();
    } catch (e) {
      if (epoch == _epoch) {
        online = false;
        if (e is ApiException && e.status == 401) {
          await _clear('设备已被移除或登录过期，待上传记录已清除。');
        } else if (e is ApiException && e.status != 429 && e.status < 500) {
          paused = true;
          error = '上传被拒绝，已暂停：${friendly(e)}';
        }
        notifyListeners();
      }
    } finally {
      _flushing = false;
    }
  }

  Future<void> copyEntry(ClipEntry entry) async {
    if (entry.text == null) throw const FormatException('内容无法解密，不能复制');
    gate.baseline(entry.text);
    await Clipboard.setData(ClipboardData(text: entry.text!));
  }

  Future<void> setPaused(bool value) async {
    // Reset baseline when resuming so a pre-existing clipboard is not uploaded.
    if (!value && desktop) {
      gate.baseline((await Clipboard.getData(Clipboard.kTextPlain))?.text);
    }
    paused = value;
    await _persist();
    notifyListeners();
    if (!paused) unawaited(flush());
  }

  Future<void> deleteEntry(String id) async {
    await _api!.request('DELETE', '/v1/entries/$id');
    await refresh();
  }

  Future<void> removeDevice(String id) async {
    await _api!.request('DELETE', '/v1/devices/$id');
    if (id == deviceId) {
      await _clear('本机已从账号中移除。');
    } else {
      await refresh();
    }
  }

  Future<void> signOut() async {
    // A failed network logout must be visible; never claim remote revocation.
    if (_api != null) {
      try {
        await _api!.request('POST', '/v1/logout');
      } on ApiException catch (e) {
        if (e.status != 401) rethrow;
      }
    }
    await _clear(null);
  }

  Future<void> _clear(String? message) async {
    _epoch++;
    _retry?.cancel();
    _api?.close();
    _api = null;
    _session = null;
    _vault = null;
    outbox.entries.clear();
    devices = [];
    online = false;
    paused = false;
    _revision = -1;
    gate.baseline(null);
    await _writes.catchError((Object _) {});
    try {
      await _storage.delete(key: 'active-session-v1');
    } catch (_) {
      message = '安全存储清除失败，请解锁系统密钥环后重试。';
    }
    error = message;
    notifyListeners();
    await onSessionChanged?.call();
  }

  static String friendly(Object e) {
    if (e is FormatException) return e.message;
    if (e is SocketException || e is TimeoutException) {
      return '无法连接服务器，请检查地址和网络。';
    }
    if (e is ApiException) {
      return switch (e.status) {
        401 => '账号或密码错误，或登录已过期',
        409 => e.message.contains('username') ? '账号已存在，请切换到登录' : e.message,
        429 => '操作过于频繁，请稍后重试',
        _ => e.message,
      };
    }
    if (e is PlatformException) return '系统功能不可用，请检查密钥环或桌面权限：${e.code}';
    return '操作未完成，请重试。';
  }

  @override
  void dispose() {
    _epoch++;
    _retry?.cancel();
    _api?.close();
    super.dispose();
  }
}
