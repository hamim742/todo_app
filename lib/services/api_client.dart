import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config.dart';

class ApiException implements Exception {
  ApiException(this.message, [this.statusCode]);
  final String message;
  final int? statusCode;
  bool get isNetwork => statusCode == null;
  @override
  String toString() => message;
}

class ApiClient {
  String? token;

  /// Called once when a request comes back 401; returns true if a fresh token was obtained.
  Future<bool> Function()? reauth;

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        // Same sign convention as JS getTimezoneOffset (Bangladesh = -360): lets the server know "today".
        'X-Tz-Offset': '${-DateTime.now().timeZoneOffset.inMinutes}',
        if (token != null) 'Authorization': 'Bearer $token',
      };

  Future<dynamic> _once(String method, String path, Object? body, Map<String, String>? query) async {
    final uri = Uri.parse('$apiUrl$path').replace(queryParameters: query);
    final req = http.Request(method, uri)..headers.addAll(_headers);
    if (body != null) req.body = jsonEncode(body);
    http.Response res;
    try {
      res = await http.Response.fromStream(await req.send().timeout(const Duration(seconds: 15)));
    } catch (_) {
      throw ApiException('Cannot reach the server');
    }
    dynamic decoded;
    try {
      decoded = res.body.isEmpty ? null : jsonDecode(res.body);
    } catch (_) {
      decoded = null;
    }
    if (res.statusCode >= 400) {
      final details = decoded is Map ? decoded['errorDetails'] : null;
      final msg = (details is List && details.isNotEmpty)
          ? details.first['message']
          : (decoded is Map ? decoded['message'] : null);
      throw ApiException(msg?.toString() ?? 'Request failed (${res.statusCode})', res.statusCode);
    }
    return decoded is Map ? decoded['data'] : decoded;
  }

  Future<dynamic> _send(String method, String path,
      {Object? body, Map<String, String>? query, bool retryOn401 = true}) async {
    try {
      return await _once(method, path, body, query);
    } on ApiException catch (e) {
      if (e.statusCode == 401 && retryOn401 && reauth != null) {
        var ok = false;
        try {
          ok = await reauth!();
        } catch (_) {}
        if (ok) return _once(method, path, body, query); // retry exactly once with the new token
      }
      rethrow;
    }
  }

  Future<dynamic> get(String path, {Map<String, String>? query}) => _send('GET', path, query: query);
  Future<dynamic> post(String path, {Object? body, bool retryOn401 = true}) =>
      _send('POST', path, body: body, retryOn401: retryOn401);
  Future<dynamic> patch(String path, {Object? body}) => _send('PATCH', path, body: body);
  Future<dynamic> delete(String path) => _send('DELETE', path);
}
