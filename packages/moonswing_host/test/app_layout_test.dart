// The layout every Moonswing app shares: header, sidebar beside the page, and
// a page's header and column — drawn through the standalone host here, as any
// app outside the shell draws it.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:moonswing_host/moonswing_host.dart';
import 'package:moonswing_host/standalone.dart';

void main() {
  Future<List<String>> pump(
    WidgetTester tester, {
    ValueNotifier<bool>? collapsed,
    String selected = 'one',
  }) async {
    tester.view.physicalSize = const Size(1400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final settings = ValueNotifier(MoonswingSettings.defaults);
    addTearDown(settings.dispose);
    final picked = <String>[];
    await tester.pumpWidget(
      MoonswingStandaloneApp(
        title: 'Test',
        settings: settings,
        child: Overlay(
          initialEntries: [
            OverlayEntry(
              builder: (context) => MoonswingAppScaffold(
                header: const MoonswingAppHeader(
                  title: 'An app',
                  trailing: Text('search'),
                ),
                sidebar: MoonswingSidebar<String>(
                  items: const [
                    MoonswingSidebarItem(
                      id: 'one',
                      label: 'First',
                      glyph: MoonswingGlyph.inbox,
                    ),
                    MoonswingSidebarItem(
                      id: 'two',
                      label: 'Second',
                      glyph: MoonswingGlyph.bullhorn,
                    ),
                    MoonswingSidebarItem(
                      id: 'off',
                      label: 'Unavailable',
                      glyph: MoonswingGlyph.ban,
                      disabledReason: 'Not here.',
                    ),
                  ],
                  selected: selected,
                  onSelected: picked.add,
                  collapsed: collapsed,
                ),
                body: const Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    MoonswingPageHeader(
                      title: 'Page title',
                      subtitle: 'What the page is for.',
                      trailing: Text('action'),
                    ),
                    MoonswingPageColumn(
                      padding: kMoonswingPagePadding,
                      child: Text('content'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    return picked;
  }

  testWidgets('a header, the sidebar beside the page, and the page\'s '
      'header over its column', (tester) async {
    final picked = await pump(tester);
    expect(find.text('An app'), findsOneWidget);
    expect(find.text('search'), findsOneWidget);
    expect(find.text('Page title'), findsOneWidget);
    expect(find.text('What the page is for.'), findsOneWidget);

    // The sidebar is its own width; the page starts after it.
    final sidebar = tester.getRect(find.byType(MoonswingSidebar<String>));
    expect(sidebar.width, kMoonswingSidebarWidth);
    expect(sidebar.top, greaterThan(tester.getRect(find.text('An app')).top));

    // The page's title and content start on one edge, in a column centred
    // in the page and no wider than the cap.
    final title = tester.getRect(find.text('Page title'));
    final content = tester.getRect(find.text('content'));
    expect(title.left, content.left);
    final page = 1400 - kMoonswingSidebarWidth - 1;
    final inset = (page - kMoonswingPageMaxWidth) / 2;
    expect(title.left, moreOrLessEquals(sidebar.right + 1 + inset));

    await tester.tap(find.text('Second'));
    expect(picked, ['two']);
    // Without a notifier the sidebar does not fold.
    expect(find.text('Collapse'), findsNothing);
  });

  testWidgets('the header is a band of its own, closed by a rule, across the '
      'whole window', (tester) async {
    await pump(tester);
    final style = MoonswingSettings.defaults.style;
    final header = find.byType(MoonswingAppHeader);
    final band =
        tester
                .widget<DecoratedBox>(
                  find
                      .descendant(
                        of: header,
                        matching: find.byType(DecoratedBox),
                      )
                      .first,
                )
                .decoration
            as BoxDecoration;
    // Its own fill over the window's, so it is not the page's first row…
    expect(
      band.color,
      style.popupForeground.withValues(alpha: kMoonswingAppHeaderWash),
    );
    expect(band.color, isNot(style.popupBackground));
    // …and a rule under it, and under it alone.
    final border = band.border! as Border;
    expect(
      border.bottom,
      BorderSide(color: style.divider, width: kMoonswingAppHeaderRule),
    );
    expect(border.top, BorderSide.none);

    // The band runs edge to edge, and the sidebar and the page start where
    // its rule ends.
    final rect = tester.getRect(header);
    expect(rect.left, 0);
    expect(rect.right, 1400);
    expect(
      tester.getRect(find.byType(MoonswingSidebar<String>)).top,
      rect.bottom,
    );
    // The rule is part of the header's height, under its padding.
    final row = tester.getRect(
      find.descendant(of: header, matching: find.byType(Row)).first,
    );
    expect(
      row.bottom,
      rect.bottom - kMoonswingAppHeaderPadding.bottom - kMoonswingAppHeaderRule,
    );
    expect(row.top, rect.top + kMoonswingAppHeaderPadding.top);
  });

  testWidgets('a row given a reason is inert, and the reason is its tooltip', (
    tester,
  ) async {
    final picked = await pump(tester);
    await tester.tap(find.text('Unavailable'), warnIfMissed: false);
    expect(picked, isEmpty);
    expect(
      find.byWidgetPredicate(
        (w) => w is MoonswingTooltip && w.message == 'Not here.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('the sidebar folds to its icons and back', (tester) async {
    final collapsed = ValueNotifier(false);
    addTearDown(collapsed.dispose);
    final picked = await pump(tester, collapsed: collapsed);

    await tester.tap(find.text('Collapse'));
    await tester.pumpAndSettle();
    expect(collapsed.value, isTrue);
    expect(find.text('First'), findsNothing);
    expect(
      tester.getSize(find.byType(MoonswingSidebar<String>)).width,
      kMoonswingSidebarCollapsedWidth,
    );
    // Folded, each row is named by its tooltip, and still a page away.
    final second = find.byWidgetPredicate(
      (w) => w is MoonswingTooltip && w.message == 'Second',
    );
    expect(second, findsOneWidget);
    await tester.tap(second);
    expect(picked, ['two']);

    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is MoonswingTooltip && w.message == 'Expand',
      ),
    );
    await tester.pumpAndSettle();
    expect(collapsed.value, isFalse);
    expect(find.text('First'), findsOneWidget);
    expect(tester.binding.transientCallbackCount, 0);
  });
}
