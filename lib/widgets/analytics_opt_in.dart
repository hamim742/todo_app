import 'package:material_ui/material_ui.dart';

import '../l10n/lang.dart';
import '../services/analytics.dart';
import '../theme.dart';

/// One plain sentence about what the optional analytics share (used by Settings and the welcome tour).
String analyticsExplain() => tr(
  'Anonymous usage counts only. Never your tasks, your email or anything you type. You can turn it off any time.',
  'শুধু নাম-পরিচয় ছাড়া ব্যবহারের হিসাব। আপনার কাজ, ইমেইল বা লেখা কিছুই নয়। যেকোনো সময় বন্ধ করতে পারবেন।',
);

String analyticsTitle() =>
    tr('Help improve Gochano Life', 'গোছানো লাইফ আরও ভালো করতে সাহায্য করুন');

/// The gentle one-time ask at the end of the welcome tour. Off by default, never pre-ticked.
class AnalyticsOptInCard extends StatelessWidget {
  const AnalyticsOptInCard({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder<bool>(
      valueListenable: Analytics.instance.enabled,
      builder: (context, on, _) => Container(
        key: const ValueKey('ob-analytics'),
        margin: const EdgeInsets.only(top: 16),
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        decoration: BoxDecoration(
          color: scheme.primaryContainer.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Row(
          children: [
            Icon(
              Icons.insights_rounded,
              color: AppColors.today(Theme.of(context).brightness),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    analyticsTitle(),
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14.5,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    analyticsExplain(),
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.35,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Switch(
              key: const ValueKey('ob-analytics-switch'),
              value: on,
              onChanged: (v) => Analytics.instance.setOptIn(v),
            ),
          ],
        ),
      ),
    );
  }
}
