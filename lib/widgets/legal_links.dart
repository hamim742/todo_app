import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../services/app_links.dart';

/// "(prefix) Terms of Service and Privacy Policy." with both names tappable (opens the website).
/// Owns its gesture recognizers and disposes them.
class LegalLinksText extends StatefulWidget {
  const LegalLinksText({super.key, required this.prefix, this.style, this.linkColor});
  final String prefix;
  final TextStyle? style;
  final Color? linkColor;

  @override
  State<LegalLinksText> createState() => _LegalLinksTextState();
}

class _LegalLinksTextState extends State<LegalLinksText> {
  late final TapGestureRecognizer _terms = TapGestureRecognizer()..onTap = () => _open(openTerms);
  late final TapGestureRecognizer _privacy = TapGestureRecognizer()..onTap = () => _open(openPrivacy);

  @override
  void dispose() {
    _terms.dispose();
    _privacy.dispose();
    super.dispose();
  }

  Future<void> _open(Future<bool> Function() opener) async {
    if (!await opener()) showToast("Couldn't open the link", error: true);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final base = widget.style ?? Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final link = base?.copyWith(
      color: widget.linkColor ?? scheme.primary,
      fontWeight: FontWeight.w700,
      decoration: TextDecoration.underline,
    );
    return Text.rich(
      TextSpan(style: base, children: [
        TextSpan(text: widget.prefix),
        TextSpan(text: 'Terms of Service', style: link, recognizer: _terms),
        const TextSpan(text: ' and '),
        TextSpan(text: 'Privacy Policy', style: link, recognizer: _privacy),
        const TextSpan(text: '.'),
      ]),
    );
  }
}
