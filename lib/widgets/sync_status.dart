import 'package:material_ui/material_ui.dart';

import '../l10n/lang.dart';
import '../main.dart';
import '../theme.dart';

/// Quiet one-line status under the app bar: offline / syncing / waiting. Nothing is shown when all is saved.
class SyncStatusBar extends StatelessWidget {
  const SyncStatusBar({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: appState,
    builder: (context, _) => _bar(context),
  );

  Widget _bar(BuildContext context) {
    final pending = appState.pendingChanges;
    final offline = appState.offline;
    final syncing = appState.syncing && pending > 0;
    if (!offline && !syncing && pending == 0) {
      return const SizedBox(width: double.infinity);
    }

    final b = Theme.of(context).brightness;
    final tone = offline ? AppColors.warn(b) : AppColors.today(b);
    final String text;
    if (offline) {
      text = pending > 0
          ? tr(
              'Offline — ${pending == 1 ? '1 change' : '$pending changes'} will sync',
              'অফলাইন — ${n(pending)}টি পরিবর্তন পরে সিঙ্ক হবে',
            )
          : tr(
              'Offline — changes will sync',
              'অফলাইন — পরিবর্তনগুলো পরে সিঙ্ক হবে',
            );
    } else if (syncing) {
      text = tr('Syncing…', 'সিঙ্ক হচ্ছে…');
    } else {
      text = tr(
        '${pending == 1 ? '1 change' : '$pending changes'} waiting to sync',
        '${n(pending)}টি পরিবর্তন সিঙ্কের অপেক্ষায়',
      );
    }
    return Container(
      key: const ValueKey('sync-status'),
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 2),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tone.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          if (syncing && !offline)
            SizedBox(
              height: 14,
              width: 14,
              child: CircularProgressIndicator(strokeWidth: 2, color: tone),
            )
          else
            Icon(
              offline ? Icons.cloud_off_rounded : Icons.cloud_upload_outlined,
              size: 16,
              color: tone,
            ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: tone,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
