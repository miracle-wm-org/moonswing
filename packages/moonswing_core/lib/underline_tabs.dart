import 'package:flutter/widgets.dart';

import 'package:moonswing_core/hover_region.dart';
import 'package:moonswing_core/icons/shell_glyph.dart';
import 'package:moonswing_core/icons/shell_icon.dart';
import 'package:moonswing_core/shared_scopes.dart';

/// One tab in an underline tab strip.
///
/// The system monitor's sub-tabs, the audio page's tab bar and the panels editor
/// each hand-rolled this exact treatment — the 2px accent underline sitting on
/// the header's bottom border, and the selected → hovered → rest foreground
/// ladder. Sizes vary per strip; the treatment must not. The overview's own
/// top-level tabs are a `SegmentedTabBar` instead, so a strip inside a tab
/// reads as a level below them.
class UnderlineTab extends StatelessWidget {
  const UnderlineTab({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.iconSize = 13,
    this.fontSize = 14,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    this.trailing,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  final ShellGlyph? icon;
  final double iconSize;
  final double fontSize;
  final EdgeInsetsGeometry padding;

  /// After the label — the panels editor puts its close button here.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    return HoverRegion(
      builder: (context, hovered) {
        final Color foreground;
        if (selected) {
          foreground = theme.accentText;
        } else if (hovered) {
          foreground = theme.popupForeground;
        } else {
          foreground = theme.popupForeground.withValues(alpha: 0.6);
        }
        return GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: selected ? theme.accent : const Color(0x00000000),
                  width: 2,
                ),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  ShellIcon(icon!, size: iconSize, color: foreground),
                  SizedBox(width: iconSize > 12 ? 8 : 6),
                ],
                Text(
                  label,
                  style: TextStyle(
                    fontSize: fontSize,
                    fontFamily: theme.fontFamily,
                    color: foreground,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
        );
      },
    );
  }
}
