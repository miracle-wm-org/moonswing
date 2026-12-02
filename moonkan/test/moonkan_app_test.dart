// The standalone app: the board drawn with the app's own controls, from the
// shell's theme file.

import 'dart:io';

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
import 'package:moonswing_host/standalone.dart';
import 'package:moonkan/todo/todo_model.dart';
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

  testWidgets('a GitHub link is its title, as it is in the overview', (
    tester,
  ) async {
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

  testWidgets('Escape with nothing open leaves the window up', (tester) async {
    await pump(tester, [item('a', TodoColumn.inbox)]);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Card a'), findsOneWidget);
    // Nothing animates at rest.
    expect(tester.binding.transientCallbackCount, 0);
  });
}
