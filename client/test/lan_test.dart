import 'package:clipbridge/api.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('HTTP is limited to loopback and literal RFC1918 IPv4 addresses', () {
    for (final host in [
      '127.0.0.1',
      'localhost',
      '10.0.0.1',
      '172.16.0.1',
      '172.31.255.254',
      '192.168.1.100',
    ]) {
      expect(validateServer('http://$host:8788').host, host);
    }
    for (final host in [
      'example.com',
      '8.8.8.8',
      '172.15.0.1',
      '172.32.0.1',
      '192.169.0.1',
      '169.254.169.254',
      '0.0.0.0',
      '2130706433',
    ]) {
      expect(() => validateServer('http://$host:8788'), throwsFormatException);
    }
    expect(validateServer('https://sync.example.com').scheme, 'https');
    for (final value in [
      'http://user:password@192.168.1.1',
      'http://192.168.1.1/other',
      'http://192.168.1.1?key=foo',
      'ftp://192.168.1.1',
      'http://192.168.1.1#fragment',
    ]) {
      expect(() => validateServer(value), throwsFormatException);
    }
  });
}
