// The Time page: what time it is now, in the forms a program writes it in, and
// any time typed in one of them said in all the others. A document page.
//
// The arithmetic is `time_formats.dart`, the zones `zones.dart`.

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:moonswing_host/moonswing_host.dart';

import 'package:mooncalc/app/copy_button.dart';
import 'package:mooncalc/time/time_formats.dart';
import 'package:mooncalc/time/zones.dart';

/// One line of a table: what it is called, and the time written that way.
typedef _Line = (String label, String value);

class TimePage extends StatefulWidget {
  const TimePage({super.key, this.active = true, this.clock = DateTime.now});

  /// Whether the page is the one showing. Every page is kept built, and the
  /// clock ticks for nobody behind another.
  final bool active;

  /// Injected by tests.
  final DateTime Function() clock;

  @override
  State<TimePage> createState() => _TimePageState();
}

class _TimePageState extends State<TimePage> {
  final TextEditingController _field = TextEditingController();

  /// What the field is read as; null is whatever it looks like.
  TimeFormat? _format;
  TimeZone _from = timeZones().first;
  TimeZone _to = timeZones().first;

  @override
  void initState() {
    super.initState();
    _field.text = _nowText();
  }

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  String _nowText() => formatTime(
    Instant.of(widget.clock()).wholeSecond,
    _format ?? TimeFormat.dateTime,
    zone: _from,
  );

  /// Switches the format the field is read as, rewriting what is typed in it
  /// so the time on screen stays the same time.
  void _readAs(TimeFormat? format) {
    final current = parseTime(_field.text, format: _format, zone: _from);
    setState(() {
      _format = format;
      if (current != null) {
        _field.text = formatTime(
          current.instant,
          format ?? TimeFormat.dateTime,
          zone: _from,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const MoonswingPageHeader(title: 'Time'),
        MoonswingPageColumn(
          padding: kMoonswingPagePadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _Heading('Now'),
              _Now(active: widget.active, clock: widget.clock),
              const SizedBox(height: 24),
              const _Heading('Convert'),
              ..._converter(),
            ],
          ),
        ),
      ],
    ),
  );

  List<Widget> _converter() {
    final typed = _field.text.trim();
    final parsed = parseTime(typed, format: _format, zone: _from);
    return [
      Row(
        children: [
          Expanded(
            child: MoonswingTextField(
              controller: _field,
              hint: 'A Unix time, or a date like 2027-01-02 15:04',
              onChanged: (_) => setState(() {}),
            ),
          ),
          const SizedBox(width: 10),
          MoonswingIconButton(
            icon: MoonswingGlyph.clock,
            tooltip: 'Use the time now',
            onTap: () => setState(() => _field.text = _nowText()),
          ),
        ],
      ),
      const SizedBox(height: 10),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: _Labelled(
              'Read as',
              MoonswingDropdown<TimeFormat?>(
                items: [
                  const MoonswingDropdownItem(value: null, label: 'Automatic'),
                  for (final format in TimeFormat.values)
                    MoonswingDropdownItem(value: format, label: format.label),
                ],
                selected: _format,
                onSelected: _readAs,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _Labelled(
              'From time zone',
              _ZoneDropdown(
                selected: _from,
                onSelected: (zone) => setState(() => _from = zone),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _Labelled(
              'To time zone',
              _ZoneDropdown(
                selected: _to,
                onSelected: (zone) => setState(() => _to = zone),
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 16),
      if (parsed == null)
        MoonswingHint(
          typed.isEmpty
              ? 'Type a time to convert.'
              : 'Not a time Mooncalc can read'
                    '${_format == null ? '' : ' as ${_format!.label}'}.',
        )
      else ...[
        MoonswingHint('Read as: ${parsed.format.label}.'),
        const SizedBox(height: 10),
        _TimeTable(lines: _conversions(parsed.instant, _to)),
      ],
    ];
  }
}

List<_Line> _conversions(Instant instant, TimeZone zone) => [
  (
    switch (zone) {
      NamedZone(:final name) => name.replaceAll('_', ' '),
      _ => zone.label,
    },
    formatReadable(instant, zone),
  ),
  if (zone is! UtcZone) ('UTC', formatReadable(instant, const UtcZone())),
  ('ISO 8601', formatIso(instant, zone)),
  if (zone is! UtcZone) ('ISO 8601, UTC', formatIso(instant, const UtcZone())),
  ('RFC 2822', formatRfc2822(instant, zone)),
  for (final format in TimeFormat.values)
    if (format.isCount) (format.label, formatTime(instant, format)),
  ('ISO week', formatIsoWeek(instant, zone)),
  ('Day of the year', '${dayOfYear(instant.wallClock(zone))}'),
];

/// The time as it passes, on a timer of its own so a second rebuilds this card
/// and nothing around it.
class _Now extends StatefulWidget {
  const _Now({required this.active, required this.clock});

  final bool active;
  final DateTime Function() clock;

  @override
  State<_Now> createState() => _NowState();
}

class _NowState extends State<_Now> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    if (widget.active) _arm();
  }

  @override
  void didUpdateWidget(_Now old) {
    super.didUpdateWidget(old);
    if (widget.active == old.active) return;
    _tick?.cancel();
    if (widget.active) _arm();
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  /// To the wall clock's next second, worked out afresh each time so that a
  /// late tick delays one reading and never the ones after it.
  void _arm() {
    final into = widget.clock().microsecondsSinceEpoch % 1000000;
    _tick = Timer(Duration(microseconds: 1000000 - into), () {
      setState(() {});
      _arm();
    });
  }

  @override
  Widget build(BuildContext context) {
    const local = LocalZone();
    final now = Instant.of(widget.clock());
    final second = now.wholeSecond;
    return RepaintBoundary(
      child: _TimeTable(
        lines: [
          ('Local time', formatReadable(now, local)),
          ('UTC', formatReadable(now, const UtcZone())),
          ('ISO 8601', formatIso(second, local)),
          (
            TimeFormat.unixSeconds.label,
            formatTime(second, TimeFormat.unixSeconds),
          ),
          (
            TimeFormat.unixMillis.label,
            formatTime(now.wholeMillisecond, TimeFormat.unixMillis),
          ),
          ('ISO week', formatIsoWeek(now, local)),
        ],
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      style: TextStyle(
        color: MoonswingStyle.of(context).popupForeground,
        fontSize: MoonswingFontSizes.label,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

/// A control under its name.
class _Labelled extends StatelessWidget {
  const _Labelled(this.label, this.child);

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: MoonswingStyle.of(
            context,
          ).popupForeground.withValues(alpha: 0.6),
          fontSize: MoonswingFontSizes.secondary,
        ),
      ),
      const SizedBox(height: 4),
      child,
    ],
  );
}

class _ZoneDropdown extends StatelessWidget {
  const _ZoneDropdown({required this.selected, required this.onSelected});

  final TimeZone selected;
  final ValueChanged<TimeZone> onSelected;

  static final List<MoonswingDropdownItem<TimeZone>> _items = [
    for (final zone in timeZones())
      MoonswingDropdownItem(value: zone, label: zone.label),
  ];

  @override
  Widget build(BuildContext context) => MoonswingDropdown<TimeZone>(
    items: _items,
    selected: selected,
    onSelected: onSelected,
  );
}

class _TimeTable extends StatelessWidget {
  const _TimeTable({required this.lines});

  final List<_Line> lines;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    return Container(
      decoration: BoxDecoration(
        color: theme.controlSurface,
        borderRadius: BorderRadius.circular(MoonswingRadii.card),
      ),
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        children: [
          for (final (index, (label, value)) in lines.indexed) ...[
            if (index > 0)
              Container(
                height: 1,
                margin: const EdgeInsets.symmetric(horizontal: 12),
                color: theme.divider,
              ),
            _TimeRow(label: label, value: value),
          ],
        ],
      ),
    );
  }
}

class _TimeRow extends StatelessWidget {
  const _TimeRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 4, 6, 4),
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: theme.popupForeground.withValues(alpha: 0.65),
                fontSize: MoonswingFontSizes.body,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 3,
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                color: theme.popupForeground,
                fontSize: MoonswingFontSizes.label,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(width: 6),
          CopyButton(text: value),
        ],
      ),
    );
  }
}
