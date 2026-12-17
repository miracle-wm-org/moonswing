// The line under the folder: what is here and what is selected, and — while
// there is one — the copy that is under way or the reason one did not
// finish.

import 'package:flutter/widgets.dart';
import 'package:moonswing_host/format.dart';
import 'package:moonswing_host/moonswing_host.dart';

import 'package:moonfile/browser/browser_content.dart';
import 'package:moonfile/browser/browser_controller.dart';

/// What the status line says of the folder: how much is here, how much of
/// it the search leaves, and how much is selected.
String browserSummary(FileBrowserController controller) {
  String items(int n) => n == 1 ? '1 item' : '$n items';
  final shown = controller.visible.length;
  final total = controller.total;
  final String first;
  if (controller.inSearch) {
    if (controller.query.trim().isEmpty) {
      first = 'Search everywhere';
    } else if (controller.loading) {
      first = shown == 0 ? 'Searching…' : 'Searching… $shown found';
    } else if (controller.searchTruncated) {
      first = 'The first $shown found; there are more';
    } else {
      first = '$shown found';
    }
  } else {
    first = controller.query.isEmpty
        ? items(total)
        : '$shown of ${items(total)} match';
  }
  final parts = <String>[first];
  final selected = controller.selectedEntries;
  if (selected.isNotEmpty) {
    var bytes = 0;
    var sized = false;
    for (final entry in selected) {
      if (!entry.isDirectory && entry.size >= 0) {
        bytes += entry.size;
        sized = true;
      }
    }
    parts.add(
      selected.length == 1
          ? '“${selected.single.name}” selected'
          : '${selected.length} selected',
    );
    if (sized) parts.add(formatBytes(bytes));
  }
  return parts.join('  ·  ');
}

class BrowserStatusBar extends StatefulWidget {
  const BrowserStatusBar({
    super.key,
    required this.controller,
    required this.notice,
  });

  final FileBrowserController controller;

  /// Something the browser has to say that is not a job's: a file nothing
  /// opens, a pin that could not be written.
  final ValueNotifier<String?> notice;

  @override
  State<BrowserStatusBar> createState() => _BrowserStatusBarState();
}

class _BrowserStatusBarState extends State<BrowserStatusBar> {
  late Listenable _listenable = _merge();

  Listenable _merge() => Listenable.merge([
    widget.controller,
    widget.controller.selection,
    widget.controller.jobs,
    widget.notice,
  ]);

  @override
  void didUpdateWidget(BrowserStatusBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller ||
        oldWidget.notice != widget.notice) {
      _listenable = _merge();
    }
  }

  @override
  Widget build(BuildContext context) {
    final style = MoonswingStyle.of(context);
    return Container(
      height: (30 * browserTextScale(context)).roundToDouble(),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: style.divider)),
      ),
      child: ListenableBuilder(
        listenable: _listenable,
        builder: (context, _) => _row(context, style),
      ),
    );
  }

  Widget _row(BuildContext context, MoonswingStyle style) {
    final controller = widget.controller;
    final jobs = controller.jobs;
    final text = TextStyle(
      fontSize: MoonswingFontSizes.secondary,
      fontFamily: style.fontFamily,
      color: style.popupForeground.withValues(alpha: 0.65),
    );
    final summary = Text(
      browserSummary(controller),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: text,
    );
    final running = jobs.running;
    if (running.isNotEmpty) {
      final job = running.first;
      final more = running.length - 1;
      final fraction = job.fraction;
      return Row(
        children: [
          Expanded(child: summary),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              job.cancelling
                  ? 'Stopping…'
                  : '${job.operation.label}'
                        '${more > 0 ? ', and $more more' : ''}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.copyWith(color: style.popupForeground),
            ),
          ),
          const SizedBox(width: 10),
          if (fraction == null)
            const MoonswingLoadingIndicator(size: 12)
          else
            _ProgressBar(fraction: fraction),
          const SizedBox(width: 4),
          MoonswingIconButton(
            icon: MoonswingGlyph.close,
            tooltip: 'Stop',
            enabled: !job.cancelling,
            onTap: () => jobs.cancel(job),
          ),
        ],
      );
    }
    if (jobs.report case final report?) {
      return Row(
        children: [
          const MoonswingIcon(
            MoonswingGlyph.warning,
            size: 12,
            color: kMoonswingErrorColor,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              report.summary,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.copyWith(color: kMoonswingErrorColor),
            ),
          ),
          MoonswingIconButton(
            icon: MoonswingGlyph.close,
            tooltip: 'Dismiss',
            onTap: jobs.dismissReport,
          ),
        ],
      );
    }
    if (widget.notice.value case final notice?) {
      return Row(
        children: [
          Expanded(
            child: Text(
              notice,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.copyWith(color: kMoonswingWarningColor),
            ),
          ),
          MoonswingIconButton(
            icon: MoonswingGlyph.close,
            tooltip: 'Dismiss',
            onTap: () => widget.notice.value = null,
          ),
        ],
      );
    }
    return Align(alignment: Alignment.centerLeft, child: summary);
  }
}

class _ProgressBar extends StatelessWidget {
  const _ProgressBar({required this.fraction});

  final double fraction;

  @override
  Widget build(BuildContext context) {
    final style = MoonswingStyle.of(context);
    return SizedBox(
      width: 120,
      height: 4,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: ColoredBox(
          color: style.sliderTrack,
          child: FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: fraction.clamp(0.0, 1.0),
            child: ColoredBox(color: style.accent),
          ),
        ),
      ),
    );
  }
}
