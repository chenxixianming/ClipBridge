import 'dart:convert';
import 'dart:math';

const historyLimit = 10;
const maxTextBytes = 64 * 1024;

String newId() {
  final random = Random.secure();
  return List.generate(
    32,
    (_) => random.nextInt(256),
  ).map((v) => v.toRadixString(16).padLeft(2, '0')).join();
}

class ClipEntry {
  const ClipEntry({
    required this.id,
    required this.deviceId,
    required this.nonce,
    required this.ciphertext,
    required this.createdAt,
    this.text,
    this.decryptFailed = false,
  });
  final String id, deviceId, nonce, ciphertext;
  final DateTime createdAt;
  final String? text;
  final bool decryptFailed;

  factory ClipEntry.fromJson(Map<String, dynamic> json) => ClipEntry(
    id: json['id'] as String,
    deviceId: json['deviceId'] as String,
    nonce: json['nonce'] as String,
    ciphertext: json['ciphertext'] as String,
    createdAt: DateTime.parse(json['createdAt'] as String),
  );

  Map<String, dynamic> toJson() => {
    ...uploadJson(),
    'deviceId': deviceId,
    'createdAt': createdAt.toUtc().toIso8601String(),
  };
  Map<String, dynamic> uploadJson() => {
    'id': id,
    'nonce': nonce,
    'ciphertext': ciphertext,
  };
  ClipEntry decrypted(String? value) => ClipEntry(
    id: id,
    deviceId: deviceId,
    nonce: nonce,
    ciphertext: ciphertext,
    createdAt: createdAt,
    text: value,
    decryptFailed: value == null,
  );
}

class ClipDevice {
  ClipDevice({
    required this.id,
    required this.name,
    required this.platform,
    required this.entries,
  });
  final String id, name, platform;
  final List<ClipEntry> entries;
}

/// Remote selections set the baseline before the OS clipboard is written.
class ClipboardGate {
  String? _last;
  void baseline(String? text) => _last = text;
  bool accept(String? text) {
    if (text == _last) return false;
    _last = text;
    return text != null && text.isNotEmpty;
  }
}

class Outbox {
  final List<ClipEntry> entries = [];
  void add(ClipEntry entry) {
    entries.removeWhere((e) => e.id == entry.id);
    entries.add(entry);
    if (entries.length > historyLimit) {
      entries.removeRange(0, entries.length - historyLimit);
    }
  }

  void restore(List<dynamic> values) {
    entries.clear();
    for (final v in values) {
      add(ClipEntry.fromJson(Map<String, dynamic>.from(v as Map)));
    }
  }

  void acknowledge(String id) => entries.removeWhere((e) => e.id == id);
  List<Map<String, dynamic>> toJson() =>
      entries.map((e) => e.toJson()).toList();
}

void validateText(String text) {
  if (text.isEmpty) throw const FormatException('剪贴板没有可上传的文本');
  if (utf8.encode(text).length > maxTextBytes) {
    throw const FormatException('文本超过 64 KiB，未上传');
  }
}
