// The standalone app: the board drawn with the app's own controls, from the
// shell's theme file.

import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:moonkan/app/moonkan_app.dart';
import 'package:moonswing_accounts/github_account_store.dart';
import 'package:moonswing_accounts/github_api.dart';
import 'package:moonswing_accounts/github_link_chip.dart';
import 'package:moonswing_accounts/github_link_store.dart';
import 'package:moonswing_accounts/github_token_store.dart';
import 'package:moonswing_accounts/testing.dart';
import 'package:moonswing_host/moonswing_host.dart';
import 'package:moonswing_host/standalone.dart';
import 'package:moonkan/todo/todo_model.dart';
import 'package:moonkan/todo/todo_sidebar.dart';
import 'package:moonkan/todo/todo_store.dart';

void main() {
  final now = DateTime(2026, 9, 24, 12);

  TodoItem item(String id, TodoColumn column) => TodoItem(
    id: id,
    title: 'Card $id',
    body: '',
    column: column,
    created: DateTime(2026, 9, 20),
    history: [TodoMove(from: null, to: column, at: DateTime(2026, 9, 20))],
  );

  Future<TodoStore> pump(
    WidgetTester tester,
    List<TodoItem> items, {
    StandaloneMoonswingHost host = const StandaloneMoonswingHost(),
  }) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = TodoStore.forTesting(items: items, now: () => now);
    addTearDown(store.dispose);
    final settings = ValueNotifier(MoonswingSettings.defaults);
    addTearDown(settings.dispose);
    await tester.pumpWidget(
      MoonkanApp(settings: settings, store: store, host: host),
    );
    await tester.pumpAndSettle();
    return store;
  }

  testWidgets('draws the board in the app\'s own controls', (tester) async {
    await pump(tester, [item('a', TodoColumn.inbox)]);
    for (final column in TodoColumn.values) {
      expect(find.text(column.label), findsOneWidget);
    }
    expect(find.text('Card a'), findsOneWidget);
    expect(find.byType(StandaloneSearchField), findsOneWidget);
    expect(
      find.byType(StandaloneIconButton),
      findsAtLeastNWidgets(TodoColumn.values.length),
    );
  });

  testWidgets('a GitHub link is its title', (tester) async {
    final tokens = Directory.systemTemp.createTempSync('moonkan-github-');
    addTearDown(() => tokens.deleteSync(recursive: true));
    final client = FakeGithubClient()
      ..issues['o/r/12'] = const GithubIssue(
        number: 12,
        title: 'Fix the thing',
        state: GithubIssueState.open,
        isPullRequest: true,
      );
    final account = GithubAccountStore.forTesting(
      client: client,
      tokens: GithubTokenStore(directory: tokens.path),
    )..seed();
    addTearDown(account.dispose);
    final links = GithubLinkStore.forTesting(account: account);
    addTearDown(links.dispose);
    const url = 'https://github.com/o/r/pull/12';
    await pump(tester, [
      TodoItem(
        id: 'a',
        title: 'Review $url',
        body: '',
        column: TodoColumn.inbox,
        created: DateTime(2026, 9, 20),
      ),
    ], host: StandaloneMoonswingHost(chips: GithubLinkChips.of(links)));

    expect(find.text('Fix the thing #12', findRichText: true), findsOneWidget);
    expect(find.textContaining(url, findRichText: true), findsNothing);

    // Signed out, the address is the address again.
    account.seed(stage: GithubAuthStage.signedOut);
    await tester.pumpAndSettle();
    expect(find.text('Fix the thing #12', findRichText: true), findsNothing);
    expect(find.text('Review $url', findRichText: true), findsOneWidget);
  });

  testWidgets('a card is made through the editor', (tester) async {
    final store = await pump(tester, []);
    await tester.tap(find.byType(StandaloneIconButton).first);
    await tester.pumpAndSettle();
    expect(find.text('New item'), findsOneWidget);

    // The first field is the board's search; the editor's title is next.
    await tester.enterText(find.byType(EditableText).at(1), 'Write report');
    tester
        .widget<StandaloneDatePickerButton>(
          find.byType(StandaloneDatePickerButton).first,
        )
        .spec
        .onPicked(DateTime(2026, 9, 25));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final made = store.itemsIn(TodoColumn.inbox).single;
    expect(made.title, 'Write report');
    expect(made.due, DateTime(2026, 9, 25));
    expect(find.text('Write report'), findsOneWidget);
  });

  testWidgets('the column dropdown and the date picker float, and Escape '
      'closes them first', (tester) async {
    final store = await pump(tester, []);
    await tester.tap(find.byType(StandaloneIconButton).first);
    await tester.pumpAndSettle();

    // The column: Inbox, picked from the list for Todo.
    await tester.tap(find.text('Inbox').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Todo').last);
    await tester.pumpAndSettle();

    // The due date's picker: open, then backed out of with Escape, which
    // leaves the editor up.
    await tester.tap(find.byType(StandaloneDatePickerButton).first);
    await tester.pumpAndSettle();
    expect(find.text('September 2026'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('September 2026'), findsNothing);
    expect(find.text('New item'), findsOneWidget);

    // Picked from the month this time.
    await tester.tap(find.byType(StandaloneDatePickerButton).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('30'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(EditableText).at(1), 'Plan');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final made = store.itemsIn(TodoColumn.todo).single;
    expect(made.title, 'Plan');
    expect(made.due, DateTime(2026, 9, 30));
  });

  testWidgets('a delete is confirmed on the app\'s own card', (tester) async {
    final store = await pump(tester, [item('a', TodoColumn.inbox)]);
    // Opened in place, then its editor, which holds the delete.
    await tester.tap(find.text('Card a'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is StandaloneIconButton && w.spec.tooltip == 'Edit',
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete this item?'), findsOneWidget);
    // Escape answers no.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(store.item('a'), isNotNull);

    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();
    expect(store.item('a'), isNull);
  });

  testWidgets('the sidebar switches between the board, the announcements '
      'and the backups, and folds to its icons', (tester) async {
    await pump(tester, [item('a', TodoColumn.inbox)]);
    expect(find.text('Kanban'), findsOneWidget);
    // The layout every Moonswing app shares, Settings' too: a titled header
    // with the search at its far end, and the shared sidebar.
    final header = find.byType(MoonswingAppHeader);
    expect(
      find.descendant(of: header, matching: find.text('Moonkan')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: header, matching: find.byType(StandaloneSearchField)),
      findsOneWidget,
    );
    expect(find.byType(MoonswingSidebar<TodoView>), findsOneWidget);

    await tester.tap(find.text('Announcements'));
    await tester.pumpAndSettle();
    expect(find.text('Card a'), findsNothing);
    expect(find.textContaining('No summaries yet'), findsOneWidget);

    await tester.tap(find.text('Backups'));
    await tester.pumpAndSettle();
    expect(find.text('Backup file'), findsOneWidget);

    // Escape goes back to the board rather than leaving the window.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Card a'), findsOneWidget);
    expect(find.text('Backup file'), findsNothing);

    // Collapsed, the rows are icons; the views are still a click away.
    await tester.tap(find.text('Collapse'));
    await tester.pumpAndSettle();
    expect(find.text('Kanban'), findsNothing);
    expect(find.text('Announcements'), findsNothing);
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is MoonswingTooltip && w.message == 'Announcements',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('No summaries yet'), findsOneWidget);
    expect(tester.binding.transientCallbackCount, 0);

    // And opens again — which the session remembers, so leave it open.
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is MoonswingTooltip && w.message == 'Expand',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Kanban'), findsOneWidget);
  });

  testWidgets('the mouse\'s back and forward buttons step through the '
      'pages shown, never from under the editor', (tester) async {
    await pump(tester, [item('a', TodoColumn.inbox)]);
    Future<void> button(int button) async {
      final gesture = await tester.startGesture(
        const Offset(800, 500),
        kind: PointerDeviceKind.mouse,
        buttons: button,
      );
      await gesture.up();
      await tester.pumpAndSettle();
    }

    await tester.tap(find.text('Announcements'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Backups'));
    await tester.pumpAndSettle();
    expect(find.text('Backup file'), findsOneWidget);

    await button(kBackMouseButton);
    expect(find.textContaining('No summaries yet'), findsOneWidget);
    await button(kBackMouseButton);
    expect(find.text('Card a'), findsOneWidget);
    await button(kForwardMouseButton);
    expect(find.textContaining('No summaries yet'), findsOneWidget);
    await button(kBackMouseButton);
    expect(find.text('Card a'), findsOneWidget);

    // An open editor is a layer over every page: the buttons leave it be.
    await tester.tap(find.byType(StandaloneIconButton).first);
    await tester.pumpAndSettle();
    expect(find.text('New item'), findsOneWidget);
    await button(kForwardMouseButton);
    expect(find.text('New item'), findsOneWidget);
    expect(find.textContaining('No summaries yet'), findsNothing);
  });

  testWidgets('an announcement draws a GitHub link as a chip, and is edited '
      'in place', (tester) async {
    final tokens = Directory.systemTemp.createTempSync('moonkan-github-');
    addTearDown(() => tokens.deleteSync(recursive: true));
    final client = FakeGithubClient()
      ..issues['o/r/12'] = const GithubIssue(
        number: 12,
        title: 'Fix the thing',
        state: GithubIssueState.open,
        isPullRequest: true,
      );
    final account = GithubAccountStore.forTesting(
      client: client,
      tokens: GithubTokenStore(directory: tokens.path),
    )..seed();
    addTearDown(account.dispose);
    final links = GithubLinkStore.forTesting(account: account);
    addTearDown(links.dispose);
    const url = 'https://github.com/o/r/pull/12';
    final store = await pump(tester, [
      TodoItem(
        id: 'a',
        title: 'Review $url',
        body: '',
        column: TodoColumn.inProgress,
        created: DateTime(2026, 9, 20),
      ),
    ], host: StandaloneMoonswingHost(chips: GithubLinkChips.of(links)));

    await tester.tap(find.text('Announcements'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New summary'));
    await tester.pumpAndSettle();
    expect(store.standups, hasLength(1));
    expect(
      find.text('• Review Fix the thing #12', findRichText: true),
      findsNothing,
      reason: 'the chip is a widget of its own, not text in the line',
    );
    // The board's card is offstage: only the announcement's chip is found.
    expect(find.text('Fix the thing #12', findRichText: true), findsOneWidget);
    expect(find.textContaining(url, findRichText: true), findsNothing);

    // Edit: the text box holds the summary; Save keeps what was added.
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    final field = find.byType(EditableText).last;
    final text = tester.widget<EditableText>(field).controller.text;
    expect(text, contains('In progress:\n• Review $url'));
    await tester.enterText(field, '$text\n\nDemo on Friday.');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(store.standups.single.report, endsWith('Demo on Friday.'));
    expect(
      find.textContaining('Demo on Friday.', findRichText: true),
      findsOneWidget,
    );

    // Escape gives an edit up, and leaves the page where it is.
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).last, 'Gone');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(store.standups.single.report, endsWith('Demo on Friday.'));
    expect(find.text('New summary'), findsOneWidget);

    // Signed out, the address is the address again.
    account.seed(stage: GithubAuthStage.signedOut);
    await tester.pumpAndSettle();
    expect(find.text('Fix the thing #12', findRichText: true), findsNothing);
    expect(find.textContaining(url, findRichText: true), findsOneWidget);
  });

  testWidgets('Escape with nothing open leaves the window up', (tester) async {
    await pump(tester, [item('a', TodoColumn.inbox)]);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Card a'), findsOneWidget);
    // Nothing animates at rest.
    expect(tester.binding.transientCallbackCount, 0);
  });
}
