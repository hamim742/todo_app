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

/// The phone has no network at all ("Failed host lookup", "Network is unreachable"), as opposed to the server
/// not answering. Read from the error text so it works without dart:io (web).
bool looksOffline(Object error) {
  final t = '$error'.toLowerCase();
  return t.contains('failed host lookup') ||
      t.contains('network is unreachable') ||
      t.contains('no address associated') ||
      t.contains('nodename nor servname') ||
      t.contains('internet connection appears to be offline') ||
      t.contains('errno = 101') ||
      t.contains('errno = 7,');
}

/// The message for a request that never got an answer.
String networkErrorMessage(Object error) => looksOffline(error)
    ? tr('No internet connection', 'ইন্টারনেট সংযোগ নেই')
    : tr(
        "Can't connect to the internet or the server",
        'ইন্টারনেট বা সার্ভারে সংযোগ হচ্ছে না',
      );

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
    } catch (e) {
      throw ApiException(networkErrorMessage(e));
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
                'কাজটা হয়নি (${n(res.statusCode)})',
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
      'এই ইমেইলে আগে থেকেই একটি অ্যাকাউন্ট আছে। লগইন করুন।',
  'User with this email already exists':
      'এই ইমেইলে আগে থেকেই একটি অ্যাকাউন্ট আছে',
  'You already have an account': 'আপনার আগে থেকেই একটি অ্যাকাউন্ট আছে',
  'Invalid credentials': 'ইমেইল বা পাসওয়ার্ড ঠিক নেই',
  'Invalid email address': 'ইমেইল ঠিকানা সঠিক নয়',
  'Old password does not match': 'এখনকার পাসওয়ার্ড মেলেনি',
  'Only pending tasks can be snoozed': 'শুধু বাকি কাজই স্নুজ করা যায়',
  'Task not found': 'কাজটি পাওয়া যায়নি',
  'Goal not found': 'লক্ষ্যটি পাওয়া যায়নি',
  'User not found': 'অ্যাকাউন্ট পাওয়া যায়নি',
  'User not found!': 'অ্যাকাউন্ট পাওয়া যায়নি',
  'User does not exist': 'অ্যাকাউন্ট পাওয়া যায়নি',
  'Your session has expired. Please sign in again.':
      'লগইনের মেয়াদ শেষ। আবার লগইন করুন।',
  'Invalid or expired refresh token': 'লগইনের মেয়াদ শেষ। আবার লগইন করুন।',
  'You can complete this task only on its day':
      'এই কাজটা শুধু ওই দিনেই শেষ করা যাবে',
  'This account signs in with Google, so it has no password to change.':
      'এই অ্যাকাউন্ট Google দিয়ে লগইন করে, তাই বদলানোর মতো পাসওয়ার্ড নেই।',
  'Google sign-in is not configured on the server':
      'সার্ভারে Google লগইন চালু করা নেই',
  'Invalid Google sign-in': 'Google লগইন সঠিক হয়নি',
  'Your Google email is not verified': 'আপনার Google ইমেইল ভেরিফাই করা হয়নি',
  'Could not create guest account': 'গেস্ট অ্যাকাউন্ট খোলা গেল না',
  'Too many attempts. Please wait a few minutes and try again.':
      'অনেকবার চেষ্টা হয়েছে। কয়েক মিনিট পরে আবার চেষ্টা করুন।',
  'You are not authorized!': 'আপনার অনুমতি নেই!',
  'You are not authorized to perform this action!':
      'এই কাজের অনুমতি আপনার নেই!',
  'Invalid data provided': 'তথ্য সঠিক নয়',
  'Title is required': 'কাজের নাম দিতে হবে',
  'Name is required': 'নাম দিতে হবে',
  'Email is required': 'ইমেইল দিতে হবে',
  'Password is required': 'পাসওয়ার্ড দিতে হবে',
  'Date & time is required': 'তারিখ ও সময় দিতে হবে',
  'Password must be at least 6 characters':
      'পাসওয়ার্ড কমপক্ষে ৬ অক্ষরের হতে হবে',
  'New password must be at least 6 characters':
      'নতুন পাসওয়ার্ড কমপক্ষে ৬ অক্ষরের হতে হবে',
  'Old password is required': 'এখনকার পাসওয়ার্ড দিতে হবে',
  'New password is required': 'নতুন পাসওয়ার্ড দিতে হবে',
  'Invalid link': 'লিংকটি সঠিক নয়',
  'This reset link is invalid or has expired. Please request a new one.':
      'এই রিসেট লিংকটি সঠিক নয় বা এর মেয়াদ শেষ। নতুন লিংক চেয়ে নিন।',
  'This confirmation link is invalid or has expired.':
      'এই ভেরিফিকেশন লিংকটি সঠিক নয় বা এর মেয়াদ শেষ।',
  'If an account exists for this email, a reset link has been sent.':
      'এই ইমেইলে অ্যাকাউন্ট থাকলে রিসেট লিংক পাঠানো হয়েছে।',
  'Verification email sent': 'ভেরিফিকেশন ইমেইল পাঠানো হয়েছে',
  'Too many codes today. Please try again tomorrow.':
      'আজ অনেকবার কোড চাওয়া হয়েছে। আগামীকাল আবার চেষ্টা করুন।',
  'Create an account first to set a password.':
      'পাসওয়ার্ড দিতে আগে অ্যাকাউন্ট খুলুন।',
  'This sign-up has expired. Please start again.':
      'সাইন-আপের মেয়াদ শেষ হয়ে গেছে। আবার শুরু করুন।',
  'Name is too long': 'নাম অনেক বড় হয়ে গেছে',
  'Password is too long': 'পাসওয়ার্ড অনেক বড় হয়ে গেছে',
  'Amount must be a number': 'পরিমাণ সংখ্যায় লিখুন',
  'Invalid date': 'তারিখ সঠিক নয়',
};

/// Whether [message] is one of the server messages that has a Bangla translation.
bool isKnownServerMessage(String message) =>
    _serverMessagesBn.containsKey(message.trim());

/// [message] in the current UI language when it is a known server message, otherwise unchanged.
String localizeServerMessage(String message) {
  if (!isBn) return message;
  final known = _serverMessagesBn[message.trim()];
  if (known != null) return known;
  // "Please wait 42 seconds before asking for another code."
  final wait = RegExp(
    r'wait\s*(\d+)\s*sec',
    caseSensitive: false,
  ).firstMatch(message);
  if (wait != null) {
    return 'নতুন কোড চাইতে ${n(int.parse(wait.group(1)!))} সেকেন্ড অপেক্ষা করুন।';
  }
  return message;
}
