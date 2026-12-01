import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config.dart';
import '../l10n/lang.dart';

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
    'Accept-Language': appLang.value.name,
    // Same sign convention as JS getTimezoneOffset (Bangladesh = -360): lets the server know "today".
    'X-Tz-Offset': '${-DateTime.now().timeZoneOffset.inMinutes}',
    if (token != null) 'Authorization': 'Bearer $token',
  };

  Future<dynamic> _once(
    String method,
    String path,
    Object? body,
    Map<String, String>? query,
  ) async {
    final uri = Uri.parse('$apiUrl$path').replace(queryParameters: query);
    final req = http.Request(method, uri)..headers.addAll(_headers);
    if (body != null) req.body = jsonEncode(body);
    http.Response res;
    try {
      res = await http.Response.fromStream(
        await req.send().timeout(const Duration(seconds: 15)),
      );
    } catch (_) {
      throw ApiException(
        tr('Cannot reach the server', 'সার্ভারের সাথে যোগাযোগ করা যাচ্ছে না'),
      );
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
      throw ApiException(
        msg != null
            ? localizeServerMessage(msg.toString())
            : tr(
                'Request failed (${res.statusCode})',
                'অনুরোধ ব্যর্থ হয়েছে (${n(res.statusCode)})',
              ),
        res.statusCode,
      );
    }
    return decoded is Map ? decoded['data'] : decoded;
  }

  Future<dynamic> _send(
    String method,
    String path, {
    Object? body,
    Map<String, String>? query,
    bool retryOn401 = true,
  }) async {
    try {
      return await _once(method, path, body, query);
    } on ApiException catch (e) {
      if (e.statusCode == 401 && retryOn401 && reauth != null) {
        var ok = false;
        try {
          ok = await reauth!();
        } catch (_) {}
        if (ok) {
          return _once(
            method,
            path,
            body,
            query,
          ); // retry exactly once with the new token
        }
      }
      rethrow;
    }
  }

  Future<dynamic> get(String path, {Map<String, String>? query}) =>
      _send('GET', path, query: query);
  Future<dynamic> post(String path, {Object? body, bool retryOn401 = true}) =>
      _send('POST', path, body: body, retryOn401: retryOn401);
  Future<dynamic> patch(String path, {Object? body}) =>
      _send('PATCH', path, body: body);
  Future<dynamic> delete(String path) => _send('DELETE', path);
}

/// Known server error messages (the backend answers in English) shown in Bangla when the UI is Bangla.
const _serverMessagesBn = <String, String>{
  'An account with this email already exists. Sign in instead.':
      'এই ইমেইলে আগে থেকেই একটি অ্যাকাউন্ট আছে। সাইন ইন করুন।',
  'User with this email already exists':
      'এই ইমেইলে আগে থেকেই একটি অ্যাকাউন্ট আছে',
  'You already have an account': 'আপনার আগে থেকেই একটি অ্যাকাউন্ট আছে',
  'Invalid credentials': 'ইমেইল বা পাসওয়ার্ড ঠিক নেই',
  'Invalid email address': 'ইমেইল ঠিকানা সঠিক নয়',
  'Old password does not match': 'বর্তমান পাসওয়ার্ড মেলেনি',
  'Only pending tasks can be snoozed': 'শুধু বাকি কাজই স্নুজ করা যায়',
  'Task not found': 'কাজটি পাওয়া যায়নি',
  'Goal not found': 'লক্ষ্যটি পাওয়া যায়নি',
  'User not found': 'অ্যাকাউন্ট পাওয়া যায়নি',
  'User not found!': 'অ্যাকাউন্ট পাওয়া যায়নি',
  'User does not exist': 'অ্যাকাউন্ট পাওয়া যায়নি',
  'Your session has expired. Please sign in again.':
      'আপনার সেশনের মেয়াদ শেষ। আবার সাইন ইন করুন।',
  'Invalid or expired refresh token':
      'আপনার সেশনের মেয়াদ শেষ। আবার সাইন ইন করুন।',
  'You can complete this task only on its day':
      'এই কাজটি শুধু নির্ধারিত দিনেই সম্পন্ন করা যাবে',
  'This account signs in with Google, so it has no password to change.':
      'এই অ্যাকাউন্ট Google দিয়ে সাইন ইন করে, তাই বদলানোর মতো পাসওয়ার্ড নেই।',
  'Google sign-in is not configured on the server':
      'সার্ভারে Google সাইন-ইন চালু করা নেই',
  'Invalid Google sign-in': 'Google সাইন-ইন সঠিক হয়নি',
  'Your Google email is not verified': 'আপনার Google ইমেইল যাচাই করা হয়নি',
  'Could not create guest account': 'অতিথি অ্যাকাউন্ট খোলা গেল না',
  'Too many attempts. Please wait a few minutes and try again.':
      'অনেকবার চেষ্টা হয়েছে। কয়েক মিনিট পরে আবার চেষ্টা করুন।',
  'You are not authorized!': 'আপনার অনুমতি নেই!',
  'You are not authorized to perform this action!':
      'এই কাজের অনুমতি আপনার নেই!',
  'Invalid data provided': 'তথ্য সঠিক নয়',
  'Title is required': 'শিরোনাম দিতে হবে',
  'Name is required': 'নাম দিতে হবে',
  'Email is required': 'ইমেইল দিতে হবে',
  'Password is required': 'পাসওয়ার্ড দিতে হবে',
  'Date & time is required': 'তারিখ ও সময় দিতে হবে',
  'Password must be at least 6 characters':
      'পাসওয়ার্ড কমপক্ষে ৬ অক্ষরের হতে হবে',
  'New password must be at least 6 characters':
      'নতুন পাসওয়ার্ড কমপক্ষে ৬ অক্ষরের হতে হবে',
  'Old password is required': 'বর্তমান পাসওয়ার্ড দিতে হবে',
  'New password is required': 'নতুন পাসওয়ার্ড দিতে হবে',
  'Invalid link': 'লিংকটি সঠিক নয়',
  'This reset link is invalid or has expired. Please request a new one.':
      'এই রিসেট লিংকটি সঠিক নয় বা এর মেয়াদ শেষ। নতুন লিংক চেয়ে নিন।',
  'This confirmation link is invalid or has expired.':
      'এই যাচাইয়ের লিংকটি সঠিক নয় বা এর মেয়াদ শেষ।',
  'If an account exists for this email, a reset link has been sent.':
      'এই ইমেইলে অ্যাকাউন্ট থাকলে রিসেট লিংক পাঠানো হয়েছে।',
  'Verification email sent': 'যাচাইয়ের ইমেইল পাঠানো হয়েছে',
};

/// [message] in the current UI language when it is a known server message, otherwise unchanged.
String localizeServerMessage(String message) =>
    isBn ? (_serverMessagesBn[message] ?? message) : message;
