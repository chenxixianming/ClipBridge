import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:clipbridge/api.dart';
import 'package:clipbridge/crypto.dart';
import 'package:clipbridge/models.dart';

void check(bool condition, String description) {
  if (!condition) throw StateError(description);
}

Future<void> main(List<String> args) async {
  final url = validateServer(args.single);
  final keys = await deriveKeys('smoke-alice', 'test-only-password-2026');
  final vault = Vault(keys.encryptionKey);
  final linux = ApiClient(url), android = ApiClient(url), bob = ApiClient(url);
  final linuxId = newId(), androidId = newId();
  Future<void> auth(
    ApiClient api,
    String username,
    String id,
    String authKey,
    bool register,
  ) async {
    final result = await api.request(
      'POST',
      register ? '/v1/register' : '/v1/login',
      {
        'username': username,
        'authKey': authKey,
        'deviceId': id,
        'deviceSecret': newId(),
        'deviceName': id == linuxId ? 'Linux test' : 'Android test',
        'platform': id == linuxId ? 'linux' : 'android',
      },
    );
    api.token = result['token'] as String;
  }

  try {
    await auth(linux, 'smoke-alice', linuxId, keys.authKey, true);
    await auth(android, 'smoke-alice', androidId, keys.authKey, false);
    final otherKeys = await deriveKeys(
      'smoke-bob',
      'different-test-password-2026',
    );
    await auth(bob, 'smoke-bob', newId(), otherKeys.authKey, true);
    final events = StreamIterator(android.events());
    check(
      await events.moveNext().timeout(const Duration(seconds: 5)),
      'initial realtime event',
    );
    final initial = events.current;
    for (var i = 0; i < 12; i++) {
      final e = await vault.encrypt(
        'SMOKE_SECRET_COPY_$i 中文',
        'smoke-alice',
        linuxId,
      );
      await linux.request('POST', '/v1/entries', e.uploadJson());
    }
    check(
      await events.moveNext().timeout(const Duration(seconds: 5)) &&
          events.current > initial,
      'realtime invalidation',
    );
    await events.cancel();
    final phone = await vault.encrypt(
      'SMOKE_PHONE_SECRET',
      'smoke-alice',
      androidId,
    );
    await android.request('POST', '/v1/entries', phone.uploadJson());
    await android.request('POST', '/v1/entries', phone.uploadJson());
    final snapshot = await android.request('GET', '/v1/snapshot');
    final devices = snapshot['devices'] as List;
    check(devices.length == 2, 'same-account device list');
    final desktop = devices.singleWhere((d) => d['id'] == linuxId) as Map;
    final entries = (desktop['entries'] as List)
        .map((v) => ClipEntry.fromJson(v as Map<String, dynamic>))
        .toList();
    check(entries.length == 10, 'exactly ten desktop entries');
    check(
      await vault.decrypt(entries.first, 'smoke-alice') ==
          'SMOKE_SECRET_COPY_11 中文',
      'newest copy first',
    );
    check(
      await vault.decrypt(entries.last, 'smoke-alice') ==
          'SMOKE_SECRET_COPY_2 中文',
      'oldest copies evicted',
    );
    final mobile = devices.singleWhere((d) => d['id'] == androidId) as Map;
    check((mobile['entries'] as List).length == 1, 'idempotent phone retry');
    check(
      !jsonEncode(snapshot).contains('SMOKE_'),
      'no plaintext in API response',
    );
    final isolated = await bob.request('GET', '/v1/snapshot');
    check((isolated['devices'] as List).length == 1, 'account isolation');
    await linux.request('DELETE', '/v1/devices/$androidId');
    try {
      await android.request('GET', '/v1/snapshot');
      throw StateError('revoked device was accepted');
    } on ApiException catch (e) {
      check(e.status == 401, 'device revocation');
    }
    stdout.writeln(
      'PASS: real Dart crypto + Go API; 2 accounts, 3 devices, SSE, ten-entry retention, retry, isolation and revocation.',
    );
  } finally {
    linux.close();
    android.close();
    bob.close();
  }
}
