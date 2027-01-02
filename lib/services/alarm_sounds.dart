import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// A tone the alarm can ring with.
typedef AlarmTone = ({String uri, String title});

/// The phone's tones, and a song from the user's files (see android/.../AlarmSounds.kt). Android only.
/// Tests replace [instance] with a fake.
class AlarmSounds {
  static AlarmSounds instance = AlarmSounds();
  static const _channel = MethodChannel('com.shomoymoto.app/sounds');

  bool get supported => !kIsWeb && Platform.isAndroid;

  Future<T?> _call<T>(String method, [Object? args]) async {
    if (!supported) return null;
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  Future<({List<AlarmTone> tones, bool canPickFile})> list() async {
    final m = await _call<Map<Object?, Object?>>('list');
    return (
      tones: [
        for (final t in (m?['tones'] as List<Object?>? ?? const []))
          if (t case {'uri': final String uri, 'title': final String title})
            (uri: uri, title: title),
      ],
      canPickFile: m?['canPickFile'] == true,
    );
  }

  /// Previews [uri] (null: the phone's default alarm tone).
  Future<void> play(String? uri) => _call<bool>('play', uri);

  Future<void> stop() => _call<bool>('stop');

  /// Opens the file chooser. `tone` is null when the user backed out; `error` is 'too_big' or 'failed'.
  Future<({AlarmTone? tone, String? error})> pickFile() async {
    final m = await _call<Map<Object?, Object?>>('pickFile');
    if (m case {'uri': final String uri, 'title': final String title}) {
      return (tone: (uri: uri, title: title), error: null);
    }
    return (tone: null, error: m?['error'] as String?);
  }
}
