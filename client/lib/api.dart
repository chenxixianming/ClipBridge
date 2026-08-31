import 'dart:async';
import 'dart:convert';
import 'dart:io';

class ApiException implements Exception {
  const ApiException(this.status, this.message);
  final int status;
  final String message;
  @override
  String toString() => message;
}

Uri validateServer(String value) {
  final uri = Uri.parse(value.trim());
  final local = ['localhost', '127.0.0.1', '::1'].contains(uri.host);
  final ip = InternetAddress.tryParse(uri.host);
  final bytes = ip?.rawAddress;
  final privateIPv4 =
      bytes != null &&
      bytes.length == 4 &&
      (bytes[0] == 10 ||
          (bytes[0] == 172 && bytes[1] >= 16 && bytes[1] <= 31) ||
          (bytes[0] == 192 && bytes[1] == 168));
  if (uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      (uri.path.isNotEmpty && uri.path != '/') ||
      (uri.scheme != 'https' &&
          !(uri.scheme == 'http' && (local || privateIPv4)))) {
    throw const FormatException('请输入 HTTPS 地址，或可信局域网的 HTTP 私有 IPv4 地址');
  }
  return uri.replace(path: '');
}

class ApiClient {
  ApiClient(this.base, {this.token = ''});
  final Uri base;
  String token;
  final HttpClient _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 10);

  Future<Map<String, dynamic>> request(
    String method,
    String path, [
    Map<String, dynamic>? data,
  ]) async {
    final req = await _http
        .openUrl(method, base.resolve(path))
        .timeout(const Duration(seconds: 12));
    req.followRedirects = false;
    if (token.isNotEmpty) {
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    }
    if (data != null) {
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(data));
    }
    try {
      final response = await req.close().timeout(const Duration(seconds: 15));
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 15));
      Map<String, dynamic> json;
      try {
        json = jsonDecode(body) as Map<String, dynamic>;
      } catch (_) {
        throw ApiException(response.statusCode, '服务器返回了无效响应');
      }
      if (response.statusCode >= 300) {
        throw ApiException(
          response.statusCode,
          json['error'] as String? ?? '请求失败',
        );
      }
      return json;
    } on TimeoutException {
      req.abort();
      rethrow;
    }
  }

  Stream<int> events() async* {
    final req = await _http
        .getUrl(base.resolve('/v1/events'))
        .timeout(const Duration(seconds: 12));
    req.followRedirects = false;
    req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    final response = await req.close().timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      await response.drain<void>();
      throw ApiException(response.statusCode, '实时连接失效');
    }
    await for (final line
        in response
            .timeout(const Duration(seconds: 35))
            .transform(utf8.decoder)
            .transform(const LineSplitter())) {
      if (line.startsWith('data: ')) {
        final revision = int.tryParse(line.substring(6));
        if (revision != null) yield revision;
      }
    }
  }

  void close() => _http.close(force: true);
}
