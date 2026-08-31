import 'dart:convert';

import 'package:clipbridge/api.dart';
import 'package:clipbridge/crypto.dart';
import 'package:clipbridge/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('remote selections do not re-upload; later local copies still do', () {
    final gate = ClipboardGate()..baseline('already on clipboard');
    expect(gate.accept('already on clipboard'), isFalse);
    expect(gate.accept('new copy'), isTrue);
    expect(gate.accept('new copy'), isFalse);
    gate.baseline('selected remote text');
    expect(gate.accept('selected remote text'), isFalse);
    expect(gate.accept('different text'), isTrue);
    expect(gate.accept('selected remote text'), isTrue);
    expect(gate.accept(null), isFalse);
  });

  test('offline queue keeps ten encrypted records and supports safe acknowledgement', () {
    final outbox = Outbox();
    for (var i = 0; i < 25; i++) {
      outbox.add(
        ClipEntry(
          id: '$i',
          deviceId: 'device',
          nonce: 'nonce',
          ciphertext: 'cipher',
          createdAt: DateTime.utc(2026),
        ),
      );
    }
    expect(outbox.entries.length, 10);
    expect(outbox.entries.first.id, '15');
    expect(outbox.entries.last.id, '24');
    outbox.acknowledge('0');
    expect(outbox.entries.length, 10);
    outbox.acknowledge('15');
    expect(outbox.entries.length, 9);
    final restored = Outbox()
      ..restore(jsonDecode(jsonEncode(outbox.toJson())) as List);
    expect(restored.entries.map((e) => e.id), outbox.entries.map((e) => e.id));
    expect(jsonEncode(restored.toJson()), isNot(contains('"text"')));
  });

  test(
    'encryption rejects tampering, wrong key, account and device substitution',
    () async {
      final vault = Vault(List.generate(32, (i) => i));
      final e = await vault.encrypt(
        '中文\nhttps://example.test/',
        'alice',
        'linux-device',
      );
      expect(await vault.decrypt(e, 'alice'), '中文\nhttps://example.test/');
      expect(e.text, isNull);
      final other = await vault.encrypt(
        '中文\nhttps://example.test/',
        'alice',
        'linux-device',
      );
      expect(other.nonce, isNot(e.nonce));
      expect(other.ciphertext, isNot(e.ciphertext));
      await expectLater(vault.decrypt(e, 'bob'), throwsA(anything));
      await expectLater(
        Vault(List.filled(32, 99)).decrypt(e, 'alice'),
        throwsA(anything),
      );
      final forged = ClipEntry.fromJson({
        ...e.toJson(),
        'deviceId': 'other-device',
      });
      await expectLater(vault.decrypt(forged, 'alice'), throwsA(anything));
      final bytes = base64Decode(e.ciphertext);
      bytes[0] ^= 1;
      await expectLater(
        vault.decrypt(
          ClipEntry.fromJson({
            ...e.toJson(),
            'ciphertext': base64Encode(bytes),
          }),
          'alice',
        ),
        throwsA(anything),
      );
    },
  );

  test(
    'key derivation is stable between devices and domain separated',
    () async {
      final a = await deriveKeys(' Alice ', 'long-password-for-tests');
      final b = await deriveKeys('alice', 'long-password-for-tests');
      final c = await deriveKeys('bobby', 'long-password-for-tests');
      expect(a.authKey, b.authKey);
      expect(a.encryptionKey, b.encryptionKey);
      expect(a.authKey, isNot(c.authKey));
      expect(a.encryptionKey, isNot(c.encryptionKey));
      expect(
        a.authKey,
        isNot(
          a.encryptionKey
              .map((v) => v.toRadixString(16).padLeft(2, '0'))
              .join(),
        ),
      );
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test('text limit uses UTF-8 bytes and server URLs enforce HTTPS', () {
    expect(() => validateText(''), throwsFormatException);
    expect(() => validateText('中' * 22000), throwsFormatException);
    expect(() => validateText('a' * 65536), returnsNormally);
    expect(validateServer('http://127.0.0.1:8787').host, '127.0.0.1');
    expect(validateServer('https://example.test').scheme, 'https');
    expect(() => validateServer('http://example.test'), throwsFormatException);
    expect(
      () => validateServer('https://user:secret@example.test'),
      throwsFormatException,
    );
    expect(
      () => validateServer('https://example.test/path'),
      throwsFormatException,
    );
  });
}
