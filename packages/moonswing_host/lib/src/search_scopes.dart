// Where a search looks, switched from inside its field.

import 'package:flutter/widgets.dart';

import 'controls.dart';
import 'hover_region.dart';
import 'style.dart';

/// One place a search can look: what it is called, and what its tooltip
/// says of it — the key that picks it, as a rule.
class MoonswingSearchScope<T> {
  const MoonswingSearchScope({
    required this.value,
    required this.label,
    this.tooltip,
  });

  final T value;
  final String label;
  final String? tooltip;
}

/// The places a search can look side by side in one track, the one it is
/// looking in lit: a [MoonswingSearchField]'s `trailing`.
///
/// Drawn from the host's style alone, as the app layout is, so it is the same
/// in every host. Every label is always shown, so the field never changes
/// shape as the scope does.
class MoonswingSearchScopes<T> extends StatelessWidget {
  const MoonswingSearchScopes({
    super.key,
    required this.scopes,
    required this.selected,
    required this.onSelected,
  });

  final List<MoonswingSearchScope<T>> scopes;
  final T selected;

  /// Told of a press on any scope, the selected one included.
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final style = MoonswingStyle.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: style.popupForeground.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(MoonswingRadii.control - 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final scope in scopes)
            MoonswingTooltip(
              message: scope.tooltip,
              child: MoonswingHoverRegion(
                onTap: () => onSelected(scope.value),
                builder: (context, hovered) =>
                    _segment(style, scope, hovered: hovered),
              ),
            ),
        ],
      ),
    );
  }

  Widget _segment(
    MoonswingStyle style,
    MoonswingSearchScope<T> scope, {
    required bool hovered,
  }) {
    final lit = scope.value == selected;
    return Container(
      constraints: const BoxConstraints(minHeight: MoonswingSizes.minTapTarget),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: lit
            ? style.accent.withValues(alpha: 0.25)
            : style.surfaceHover.withValues(
                alpha: hovered ? style.surfaceHover.a : 0,
              ),
        borderRadius: BorderRadius.circular(MoonswingRadii.control - 1),
      ),
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: Text(
          scope.label,
          maxLines: 1,
          style: TextStyle(
            fontSize: MoonswingFontSizes.caption,
            fontFamily: style.fontFamily,
            color: lit
                ? style.accentText
                : style.popupForeground.withValues(alpha: hovered ? 1 : 0.6),
          ),
        ),
      ),
    );
  }
}
