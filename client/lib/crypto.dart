import 'dart:convert';
import 'dart:isolate';

import 'package:cryptography/cryptography.dart';

import 'models.dart';

class AccountKeys {
  const AccountKeys(this.authKey, this.encryptionKey);
  final String authKey;
  final List<int> encryptionKey;
}

Future<AccountKeys> deriveKeys(String username, String password) =>
    Isolate.run(() async {
      final root =
          await Pbkdf2(
            macAlgorithm: Hmac.sha256(),
            iterations: 600000,
            bits: 256,
          ).deriveKey(
            secretKey: SecretKey(utf8.encode(password)),
            nonce: utf8.encode(
              'clipbridge:v1:password:${username.trim().toLowerCase()}',
            ),
          );
      final hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
      final auth = await hkdf.deriveKey(
        secretKey: root,
        info: utf8.encode('clipbridge:v1:authentication'),
      );
      final encryption = await hkdf.deriveKey(
        secretKey: root,
        info: utf8.encode('clipbridge:v1:encryption'),
      );
      return AccountKeys(
        (await auth.extractBytes())
            .map((v) => v.toRadixString(16).padLeft(2, '0'))
            .join(),
        await encryption.extractBytes(),
      );
    });

class Vault {
  Vault(List<int> key) : _key = SecretKey(key);
  final SecretKey _key;
  final _cipher = AesGcm.with256bits();
  List<int> _aad(String username, String deviceId, String id) =>
      utf8.encode(jsonEncode(['clipbridge', 1, username, deviceId, id]));

  Future<ClipEntry> encrypt(
    String text,
    String username,
    String deviceId,
  ) async {
    validateText(text);
    final id = newId();
    final box = await _cipher.encrypt(
      utf8.encode(text),
      secretKey: _key,
      aad: _aad(username, deviceId, id),
    );
    return ClipEntry(
      id: id,
      deviceId: deviceId,
      nonce: base64Encode(box.nonce),
      ciphertext: base64Encode([...box.cipherText, ...box.mac.bytes]),
      createdAt: DateTime.now().toUtc(),
    );
  }

  Future<String> decrypt(ClipEntry entry, String username) async {
    final bytes = base64Decode(entry.ciphertext);
    if (bytes.length < 17) throw const FormatException('Invalid ciphertext');
    final clear = await _cipher.decrypt(
      SecretBox(
        bytes.sublist(0, bytes.length - 16),
        nonce: base64Decode(entry.nonce),
        mac: Mac(bytes.sublist(bytes.length - 16)),
      ),
      secretKey: _key,
      aad: _aad(username, entry.deviceId, entry.id),
    );
    return utf8.decode(clear);
  }
}
