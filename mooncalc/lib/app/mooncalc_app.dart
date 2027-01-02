// Mooncalc's window: the calculator, plain and scientific, the converter, the
// number bases and the times, filling a `MoonswingStandaloneApp` drawn through the standalone host in the
// shell's theme.

import 'package:flutter/widgets.dart';
import 'package:moonswing_host/moonswing_host.dart';
import 'package:moonswing_host/standalone.dart';

import 'package:mooncalc/calculator/calculator_page.dart';
import 'package:mooncalc/calculator/calculator_session.dart';
import 'package:mooncalc/converter/converter_page.dart';
import 'package:mooncalc/programmer/programmer_page.dart';
import 'package:mooncalc/time/time_page.dart';

/// Mooncalc's pages, in its sidebar's order.
enum MooncalcPage {
  calculator('Calculator', MoonswingGlyph.equals),
  scientific('Scientific', MoonswingGlyph.function),
  converter('Converter', MoonswingGlyph.swap),
  programmer('Programmer', MoonswingGlyph.code),
  time('Time', MoonswingGlyph.clock);

  const MooncalcPage(this.label, this.glyph);

  final String label;
  final MoonswingGlyph glyph;

  /// The page a command line names (`mooncalc converter`), or null.
  static MooncalcPage? named(String name) {
    for (final page in values) {
      if (page.name == name.toLowerCase()) return page;
    }
    return null;
  }
}

class MooncalcApp extends StatelessWidget {
  const MooncalcApp({
    super.key,
    required this.settings,
    this.initialPage = MooncalcPage.calculator,
    this.host = const StandaloneMoonswingHost(),
  });

  final ValueNotifier<MoonswingSettings> settings;
  final MooncalcPage initialPage;

  /// Injected by tests, which write down what is copied.
  final MoonswingHost host;

  @override
  Widget build(BuildContext context) => MoonswingStandaloneApp(
    title: 'Mooncalc',
    settings: settings,
    host: host,
    // Tooltips and the converter's list of units float, so the window has an
    // overlay.
    child: Overlay(
      initialEntries: [
        OverlayEntry(
          builder: (context) => MooncalcHome(initialPage: initialPage),
        ),
      ],
    ),
  );
}

/// The layout every Moonswing app has ([MoonswingAppScaffold]): the header,
/// and the pages in a sidebar that folds to its icons, beside the page.
class MooncalcHome extends StatefulWidget {
  const MooncalcHome({
    super.key,
    this.initialPage = MooncalcPage.calculator,
    this.session,
  });

  final MooncalcPage initialPage;

  /// The calculator's tape. Injected by tests; null is the window's own.
  final CalculatorSession? session;

  @override
  State<MooncalcHome> createState() => _MooncalcHomeState();
}

class _MooncalcHomeState extends State<MooncalcHome> {
  /// The page showing, and the way back and forward through the pages —
  /// what the mouse's back and forward buttons step along.
  late final MoonswingHistory<MooncalcPage> _page = MoonswingHistory(
    widget.initialPage,
  );

  /// Whether the sidebar is folded, for as long as the window is open.
  final ValueNotifier<bool> _collapsed = ValueNotifier(false);

  late final CalculatorSession _session = widget.session ?? CalculatorSession();

  @override
  void dispose() {
    _collapsed.dispose();
    _page.dispose();
    if (widget.session == null) _session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MoonswingHost.of(context).wrapSurface(
    context,
    MoonswingMouseNavigation.history(
      _page,
      child: ValueListenableBuilder<MooncalcPage>(
        valueListenable: _page,
        builder: (context, shown, _) => MoonswingAppScaffold(
          header: const MoonswingAppHeader(title: 'Mooncalc'),
          sidebar: MoonswingSidebar<MooncalcPage>(
            items: [
              for (final page in MooncalcPage.values)
                MoonswingSidebarItem(
                  id: page,
                  label: page.label,
                  glyph: page.glyph,
                ),
            ],
            selected: shown,
            onSelected: (page) => _page.value = page,
            collapsed: _collapsed,
          ),
          // Every page kept built, so the tape, an amount being converted
          // and a number being read survive a visit elsewhere. The two
          // calculators are one, with more keys or fewer.
          body: IndexedStack(
            index: switch (shown) {
              MooncalcPage.calculator || MooncalcPage.scientific => 0,
              MooncalcPage.converter => 1,
              MooncalcPage.programmer => 2,
              MooncalcPage.time => 3,
            },
            children: [
              CalculatorPage(
                session: _session,
                scientific: shown == MooncalcPage.scientific,
                active:
                    shown == MooncalcPage.calculator ||
                    shown == MooncalcPage.scientific,
              ),
              const ConverterPage(),
              const ProgrammerPage(),
              TimePage(active: shown == MooncalcPage.time),
            ],
          ),
        ),
      ),
    ),
  );
}
