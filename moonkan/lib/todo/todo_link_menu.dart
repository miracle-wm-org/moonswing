// What a right click on the board's text finds: whether it landed on a link,
// and whose address that link opens — so a menu can offer to copy it.

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:moonswing_host/moonswing_host.dart';

/// A link's recognizer on the board, which knows the address it opens: what
/// [todoLinkAt] reads it off when a right click lands on the link's text.
class TodoLinkRecognizer extends TapGestureRecognizer {
  TodoLinkRecognizer(this.url);

  final String url;
}

/// [child], a link drawn as something other than underlined text — a host's
/// link chip, the calendar's Join — marked as opening [url], for
/// [todoLinkAt] to find under a right click.
class TodoLinkTarget extends StatelessWidget {
  const TodoLinkTarget({super.key, required this.url, required this.child});

  final String url;
  final Widget child;

  @override
  Widget build(BuildContext context) => MetaData(
    metaData: _TodoLinkMark(url),
    // Over the whole chip, not just what inside it paints.
    behavior: HitTestBehavior.translucent,
    child: child,
  );
}

@immutable
class _TodoLinkMark {
  const _TodoLinkMark(this.url);

  final String url;
}

/// [chip], a host's link chip for [url], marked as a [TodoLinkTarget]. A
/// chip that is not a [WidgetSpan] is handed back as it is.
InlineSpan markTodoLinkChip(InlineSpan chip, String url) => switch (chip) {
  WidgetSpan() => WidgetSpan(
    alignment: chip.alignment,
    baseline: chip.baseline,
    style: chip.style,
    child: TodoLinkTarget(url: url, child: chip.child),
  ),
  _ => chip,
};

/// The address of the link at [position] — global, in [context]'s view — or
/// null where there is none: the innermost [TodoLinkRecognizer] span or
/// [TodoLinkTarget] under it.
///
/// A hit test of its own, made as the right click arrives, rather than a
/// recognizer on each link: the card's right click is heard by the card
/// (through the arena, or a [Listener] on an open card), and a second
/// recognizer contending for it on the link would be a race against the
/// press deadline that both of them would sometimes answer.
String? todoLinkAt(BuildContext context, Offset position) {
  final result = HitTestResult();
  WidgetsBinding.instance.hitTestInView(
    result,
    position,
    View.of(context).viewId,
  );
  for (final entry in result.path) {
    switch (entry.target) {
      case TextSpan(recognizer: TodoLinkRecognizer(:final url)):
        return url;
      case RenderMetaData(metaData: _TodoLinkMark(:final url)):
        return url;
    }
  }
  return null;
}

/// A right-click menu's row that copies [url].
MoonswingMenuEntry copyLinkEntry(String url, ValueChanged<String> onCopy) =>
    MoonswingMenuEntry(
      label: 'Copy link',
      icon: MoonswingGlyph.link,
      onTap: () => onCopy(url),
    );

/// Opens the menu of the link to [url], right-clicked at [at] (global) on a
/// page beside the board, whose menu copies with [copy].
typedef TodoLinkMenuCallback =
    void Function(String url, Offset at, ValueChanged<String> copy);
