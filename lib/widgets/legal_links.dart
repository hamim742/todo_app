import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../services/app_links.dart';
import '../l10n/lang.dart';

/// "(prefix) Terms of Service and Privacy Policy." with both names tappable (opens the website).
/// Owns its gesture recognizers and disposes them.
class LegalLinksText extends StatefulWidget {
  const LegalLinksText({
    super.key,
    required this.prefix,
    this.suffix,
    this.style,
    this.linkColor,
  });
  final String prefix;

  /// Text after the links; defaults to "." (English) / "তে সম্মতি দিচ্ছেন।" (Bangla).
  final String? suffix;
  final TextStyle? style;
  final Color? linkColor;

  @override
  State<LegalLinksText> createState() => _LegalLinksTextState();
}

class _LegalLinksTextState extends State<LegalLinksText> {
  late final TapGestureRecognizer _terms = TapGestureRecognizer()
    ..onTap = () => _open(openTerms);
  late final TapGestureRecognizer _privacy = TapGestureRecognizer()
    ..onTap = () => _open(openPrivacy);

  @override
  void dispose() {
    _terms.dispose();
    _privacy.dispose();
    super.dispose();
  }

  Future<void> _open(Future<bool> Function() opener) async {
    if (!await opener()) {
      showToast(
        tr("Couldn't open the link", 'লিংকটি খোলা গেল না'),
        error: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final base =
        widget.style ??
        Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: scheme.onSurfaceVariant);
    final link = base?.copyWith(
      color: widget.linkColor ?? scheme.primary,
      fontWeight: FontWeight.w700,
      decoration: TextDecoration.underline,
    );
    return Text.rich(
      TextSpan(
        style: base,
        children: [
          TextSpan(text: widget.prefix),
          TextSpan(
            text: tr('Terms of Service', 'ব্যবহারের শর্তাবলি'),
            style: link,
            recognizer: _terms,
          ),
          TextSpan(text: tr(' and ', ' ও ')),
          TextSpan(
            text: tr('Privacy Policy', 'গোপনীয়তা নীতি'),
            style: link,
            recognizer: _privacy,
          ),
          TextSpan(text: widget.suffix ?? tr('.', 'তে সম্মতি দিচ্ছেন।')),
        ],
      ),
    );
  }
}
