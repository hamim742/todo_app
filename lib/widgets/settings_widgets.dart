import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import 'common.dart';

/// A captioned, rounded card of rows separated by hairline dividers (iOS / Material-3 grouped style).
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({
    super.key,
    required this.caption,
    required this.children,
    this.index = 0,
  });
  final String caption;
  final List<Widget> children;
  final int index;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        rows.add(
          Divider(
            height: 1,
            thickness: 1,
            indent: 62,
            color: scheme.outlineVariant.withValues(alpha: 0.5),
          ),
        );
      }
      rows.add(children[i]);
    }
    return FadeSlideIn(
      index: index,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
              child: Text(
                caption.toUpperCase(),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.9,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: scheme.outlineVariant.withValues(alpha: 0.6),
                ),
              ),
              child: Column(children: rows),
            ),
          ],
        ),
      ),
    );
  }
}

/// Rounded-square icon tile with a palette-tinted background.
class IconTile extends StatelessWidget {
  const IconTile({super.key, required this.icon, required this.color});
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 36,
    height: 36,
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(11),
    ),
    child: Icon(icon, size: 20, color: color),
  );
}

/// One row: icon tile, title, optional subtitle / value, and a trailing widget (chevron by default).
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.subtitleWidget,
    this.value,
    this.trailing,
    this.onTap,
    this.color,
    this.destructive = false,
    this.busy = false,
    this.showChevron = true,
  });

  final IconData icon;
  final String title;
  final String? subtitle;

  /// Custom subtitle (e.g. a status dot + text); wins over [subtitle].
  final Widget? subtitleWidget;
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Color? color;
  final bool destructive, busy, showChevron;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tint = destructive
        ? scheme.error
        : (color ?? AppColors.today(Theme.of(context).brightness));
    final titleColor = destructive ? scheme.error : scheme.onSurface;

    final Widget end = AnimatedSwitcher(
      duration: const Duration(milliseconds: 180),
      child: busy
          ? const SizedBox(
              key: ValueKey('busy'),
              height: 18,
              width: 18,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            )
          : Row(
              key: const ValueKey('idle'),
              mainAxisSize: MainAxisSize.min,
              children: [
                if (value != null)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 130),
                    child: Text(
                      value!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: scheme.onSurfaceVariant,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ?trailing,
                if (trailing == null && showChevron && onTap != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: Icon(
                      Icons.chevron_right_rounded,
                      color: scheme.outline,
                    ),
                  ),
              ],
            ),
    );

    return Semantics(
      button: onTap != null,
      label: title,
      child: InkWell(
        onTap: busy ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              IconTile(icon: icon, color: tint),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w600,
                        color: titleColor,
                      ),
                    ),
                    if (subtitleWidget != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: subtitleWidget,
                      )
                    else if (subtitle != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          subtitle!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              end,
            ],
          ),
        ),
      ),
    );
  }
}

/// A row with a title and a full-width control underneath (e.g. a segmented button).
class SettingsControlRow extends StatelessWidget {
  const SettingsControlRow({
    super.key,
    required this.icon,
    required this.title,
    required this.child,
    this.color,
  });
  final IconData icon;
  final String title;
  final Widget child;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconTile(
                icon: icon,
                color: color ?? AppColors.today(Theme.of(context).brightness),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

/// Small coloured status dot used in the notifications row.
class StatusDot extends StatelessWidget {
  const StatusDot({super.key, required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 8,
    height: 8,
    margin: const EdgeInsets.only(right: 6),
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

/// Generic "pick one" bottom sheet used for the default-reminder and snooze-length rows.
Future<T?> showOptionSheet<T>(
  BuildContext context, {
  required String title,
  required Map<T, String> options,
  required T selected,
  String? footer,
}) {
  return showModalBottomSheet<T>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (ctx) {
      final scheme = Theme.of(ctx).colorScheme;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: Theme.of(ctx).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final e in options.entries)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          e.value,
                          style: TextStyle(
                            fontWeight: e.key == selected
                                ? FontWeight.w800
                                : FontWeight.w500,
                          ),
                        ),
                        trailing: e.key == selected
                            ? Icon(
                                Icons.check_circle_rounded,
                                color: scheme.primary,
                              )
                            : null,
                        onTap: () => Navigator.pop(ctx, e.key),
                      ),
                  ],
                ),
              ),
              if (footer != null) ...[
                const SizedBox(height: 4),
                Text(
                  footer,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
}
