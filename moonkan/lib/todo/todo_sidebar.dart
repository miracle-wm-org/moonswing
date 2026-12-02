// The board's navigation: a column down its left side choosing what fills the
// rest — the board itself, the announcements (the standup summaries), or the
// backups — which collapses to its icons alone. And the header each of the
// pages beside the board opens with.

import 'package:flutter/widgets.dart';

import 'package:moonswing_host/moonswing_host.dart';

/// What the area beside the sidebar shows.
enum TodoView {
  board('Kanban', MoonswingGlyph.listCheck),
  announcements('Announcements', MoonswingGlyph.bullhorn),
  backups('Backups', MoonswingGlyph.upload);

  const TodoView(this.label, this.glyph);

  final String label;
  final MoonswingGlyph glyph;
}

/// The sidebar's width, open.
const double kTodoSidebarWidth = 184;

/// The sidebar's width, collapsed to its icons.
const double kTodoSidebarCollapsedWidth = 52;

/// The height of one of its rows.
const double kTodoSidebarRowHeight = 36;

/// A column of [TodoView]s, the one [view] holds marked, and the button at its
/// foot that folds it down to icons ([collapsed]), each then named on hover.
///
/// A view in [disabled] is drawn dimmed and takes no click: the
/// announcements, while the board did not read and has nothing true to say.
class TodoSidebar extends StatelessWidget {
  const TodoSidebar({
    super.key,
    required this.view,
    required this.collapsed,
    this.disabled = const {},
  });

  final ValueNotifier<TodoView> view;
  final ValueNotifier<bool> collapsed;
  final Set<TodoView> disabled;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([view, collapsed]),
      builder: (context, _) {
        final folded = collapsed.value;
        return SizedBox(
          width: folded ? kTodoSidebarCollapsedWidth : kTodoSidebarWidth,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final item in TodoView.values) ...[
                  if (item != TodoView.values.first) const SizedBox(height: 2),
                  _SidebarRow(
                    glyph: item.glyph,
                    label: item.label,
                    collapsed: folded,
                    selected: view.value == item,
                    enabled: !disabled.contains(item),
                    onTap: () => view.value = item,
                  ),
                ],
                const Spacer(),
                _SidebarRow(
                  glyph: folded
                      ? MoonswingGlyph.chevronRight
                      : MoonswingGlyph.chevronLeft,
                  label: folded ? 'Expand' : 'Collapse',
                  collapsed: folded,
                  selected: false,
                  dim: true,
                  onTap: () => collapsed.value = !folded,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SidebarRow extends StatelessWidget {
  const _SidebarRow({
    required this.glyph,
    required this.label,
    required this.collapsed,
    required this.selected,
    required this.onTap,
    this.enabled = true,
    this.dim = false,
  });

  final MoonswingGlyph glyph;
  final String label;
  final bool collapsed;
  final bool selected;
  final bool enabled;

  /// Drawn quieter than a view: the collapse button.
  final bool dim;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    final row = MoonswingHoverRegion(
      enabled: enabled,
      onTap: enabled ? onTap : null,
      builder: (context, hovered) {
        final alpha = !enabled
            ? 0.3
            : selected
            ? 1.0
            : hovered
            ? 0.9
            : dim
            ? 0.5
            : 0.7;
        final color = selected
            ? theme.accentText
            : theme.popupForeground.withValues(alpha: alpha);
        return Container(
          height: kTodoSidebarRowHeight,
          padding: EdgeInsets.symmetric(horizontal: collapsed ? 0 : 10),
          alignment: collapsed ? Alignment.center : Alignment.centerLeft,
          decoration: BoxDecoration(
            color: selected
                ? theme.accent.withValues(alpha: 0.18)
                : hovered && enabled
                ? theme.surfaceHover
                : const Color(0x00000000),
            borderRadius: BorderRadius.circular(MoonswingRadii.control),
          ),
          child: collapsed
              ? MoonswingIcon(
                  glyph,
                  size: MoonswingFontSizes.body,
                  color: color,
                )
              : Row(
                  children: [
                    SizedBox(
                      width: 18,
                      child: Center(
                        child: MoonswingIcon(
                          glyph,
                          size: MoonswingFontSizes.body,
                          color: color,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: MoonswingFontSizes.body,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.normal,
                          color: color,
                        ),
                      ),
                    ),
                  ],
                ),
        );
      },
    );
    // Folded to an icon, the row is named on hover instead.
    return collapsed ? MoonswingTooltip(message: label, child: row) : row;
  }
}

/// The title a page beside the board opens with, a line under it saying what
/// the page is for, and the page's own buttons at the far end.
class TodoPageHeader extends StatelessWidget {
  const TodoPageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const [],
  });

  final String title;
  final String? subtitle;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: MoonswingFontSizes.title,
                  fontWeight: FontWeight.w600,
                  color: theme.popupForeground,
                ),
              ),
              if (subtitle case final subtitle?) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: MoonswingFontSizes.secondary,
                    color: theme.popupForeground.withValues(alpha: 0.6),
                  ),
                ),
              ],
            ],
          ),
        ),
        for (final (i, action) in actions.indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          action,
        ],
      ],
    );
  }
}
