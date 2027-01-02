import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/lang.dart';
import '../main.dart';
import '../services/alarm_sounds.dart';
import '../services/notification_service.dart';

const _raw = 'android.resource://com.shomoymoto.app/raw/tone_';

/// The tones that come with the app (android/app/src/main/res/raw, made by tool/alarm_tones_gen.py).
List<AlarmTone> get appTones => [
  (uri: '${_raw}morning_bell', title: tr('Morning bells', 'ভোরের ঘণ্টা')),
  (uri: '${_raw}soft_chime', title: tr('Soft chime', 'নরম সুর')),
  (uri: '${_raw}marimba', title: tr('Marimba', 'মারিম্বা')),
  (uri: '${_raw}birds', title: tr('Birdsong', 'পাখির ডাক')),
  (uri: '${_raw}waves', title: tr('Calm waves', 'শান্ত ঢেউ')),
  (uri: '${_raw}classic_beep', title: tr('Classic beep', 'ঘড়ির বিপ')),
  (uri: '${_raw}digital', title: tr('Digital', 'ডিজিটাল')),
  (uri: '${_raw}urgent', title: tr('Urgent siren', 'জরুরি সাইরেন')),
];

/// What to call the chosen tone in Settings (a built-in one follows the app's language).
String alarmToneLabel() =>
    appTones.where((t) => t.uri == alarmSound.uri).firstOrNull?.title ??
    alarmSound.name ??
    tr('Phone default', 'ফোনের ডিফল্ট');

/// Settings → Alarm tone: the phone's default, a song from the user's files, or one of the phone's tones.
/// Tapping a tone plays it and selects it; tapping it again stops the preview.
class AlarmToneScreen extends StatefulWidget {
  const AlarmToneScreen({super.key});

  @override
  State<AlarmToneScreen> createState() => _AlarmToneScreenState();
}

class _AlarmToneScreenState extends State<AlarmToneScreen> {
  List<AlarmTone>? _tones;
  bool _canPickFile = false;
  bool _picking = false;
  String? _previewing; // '' = the default tone

  @override
  void initState() {
    super.initState();
    AlarmSounds.instance.list().then((r) {
      if (!mounted) return;
      setState(() {
        _tones = r.tones;
        _canPickFile = r.canPickFile;
      });
    });
  }

  @override
  void dispose() {
    AlarmSounds.instance.stop();
    super.dispose();
  }

  Future<void> _choose(String? uri, String? name) async {
    HapticFeedback.selectionClick();
    if (_previewing == (uri ?? '')) {
      setState(() => _previewing = null);
      await AlarmSounds.instance.stop();
    } else {
      setState(() => _previewing = uri ?? '');
      await AlarmSounds.instance.play(uri);
    }
    await appState.setAlarmTone(uri, name);
    if (mounted) setState(() {});
  }

  Future<void> _pickFile() async {
    setState(() {
      _picking = true;
      _previewing = null;
    });
    await AlarmSounds.instance.stop();
    final r = await AlarmSounds.instance.pickFile();
    if (!mounted) return;
    setState(() => _picking = false);
    if (r.tone case final tone?) {
      await _choose(tone.uri, tone.title);
    } else if (r.error != null) {
      showToast(
        r.error == 'too_big'
            ? tr(
                'That file is too big (20 MB at most)',
                'ফাইলটা বেশি বড় (সর্বোচ্চ ২০ MB)',
              )
            : tr('Couldn\'t use that file', 'ফাইলটা নেওয়া গেল না'),
        error: true,
      );
    }
  }

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
    child: Text(
      text,
      style: TextStyle(
        fontWeight: FontWeight.w800,
        color: Theme.of(context).colorScheme.primary,
      ),
    ),
  );

  Widget _tile(String? uri, String title, {String? subtitle, Key? key}) {
    final scheme = Theme.of(context).colorScheme;
    final selected = alarmSound.uri == uri;
    final playing = _previewing == (uri ?? '');
    return ListTile(
      key: key,
      leading: Icon(
        playing ? Icons.stop_circle_outlined : Icons.music_note_rounded,
        color: selected ? scheme.primary : scheme.onSurfaceVariant,
      ),
      title: Text(
        title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
        ),
      ),
      subtitle: subtitle == null ? null : Text(subtitle),
      trailing: selected
          ? Icon(Icons.check_circle_rounded, color: scheme.primary)
          : null,
      onTap: () => _choose(uri, uri == null ? null : title),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tones = _tones;
    final own =
        alarmSound.uri != null &&
        tones != null &&
        !appTones.any((t) => t.uri == alarmSound.uri) &&
        !tones.any((t) => t.uri == alarmSound.uri);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          tr('Alarm tone', 'অ্যালার্ম টোন'),
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: tones == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.only(bottom: 32),
              children: [
                _tile(
                  null,
                  tr('Phone default', 'ফোনের ডিফল্ট'),
                  subtitle: tr(
                    'The same tone your clock app uses',
                    'ঘড়ির অ্যাপে যেটা বাজে সেটাই',
                  ),
                  key: const ValueKey('tone-default'),
                ),
                if (own)
                  _tile(
                    alarmSound.uri,
                    alarmToneLabel(),
                    subtitle: tr('From your files', 'আপনার ফাইল থেকে'),
                    key: const ValueKey('tone-own'),
                  ),
                if (_canPickFile)
                  ListTile(
                    key: const ValueKey('tone-pick-file'),
                    leading: const Icon(Icons.folder_open_rounded),
                    title: Text(
                      tr('Add your own song (MP3)', 'নিজের গান যোগ করুন (MP3)'),
                    ),
                    trailing: _picking
                        ? const SizedBox(
                            height: 18,
                            width: 18,
                            child: CircularProgressIndicator(strokeWidth: 2.2),
                          )
                        : const Icon(Icons.chevron_right_rounded),
                    onTap: _picking ? null : _pickFile,
                  ),
                _heading(tr('App tones', 'অ্যাপের টোন')),
                for (final t in appTones) _tile(t.uri, t.title),
                if (tones.isNotEmpty) _heading(tr('Phone tones', 'ফোনের টোন')),
                for (final t in tones) _tile(t.uri, t.title),
              ],
            ),
    );
  }
}
