import 'dart:async';

import 'package:flutter/rendering.dart' show RenderCustomPaint;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miracle/miracle.dart' hide Rect, Size;
import 'package:moonswing_core/shared_scopes.dart';
import 'package:moonswing_core/theme/surface_material.dart';
import 'package:moonswing_core/theme/theme_config.dart';

import 'package:moonswing/window_decor/frost.dart';
import 'package:moonswing/window_decor/window_boxes.dart';
import 'package:moonswing/window_decor/window_decor_overlay.dart';
import 'package:moonswing/window_decor/window_geometry_store.dart';

/// What a theme draws on other programs' windows: where miracle's tree says
/// they are, how the store keeps that current, and the ice itself.
///
/// Everything here runs against a hand-built `GET_TREE` reply and a clock the
/// test owns. What it cannot reach is the surface the ice is drawn on — a
/// full-screen layer-shell window with an empty input region — which needs a
/// live compositor.
Map<String, dynamic> _rect(int x, int y, int w, int h) => {
  'x': x,
  'y': y,
  'width': w,
  'height': h,
};

Map<String, dynamic> _window(
  int id,
  Map<String, dynamic> rect, {
  Map<String, dynamic>? windowRect,
  bool visible = true,
  bool floating = false,
  bool focused = false,
  int fullscreen = 0,
}) => {
  'type': floating ? 'floating_con' : 'con',
  'id': id,
  'name': 'window $id',
  'rect': rect,
  'window_rect': ?windowRect,
  'visible': visible,
  'focused': focused,
  'fullscreen_mode': fullscreen,
  // As miracle sends it: its own address for a tiled leaf, 0 for a
  // floating one.
  'window': floating ? 0 : id,
  'app_id': 'org.example.app',
  'nodes': <dynamic>[],
  'floating_nodes': <dynamic>[],
};

Map<String, dynamic> _split(int id, List<Map<String, dynamic>> children) => {
  'type': 'con',
  'id': id,
  'name': 'split',
  'rect': _rect(0, 0, 1920, 1080),
  'window': null,
  'nodes': children,
  'floating_nodes': <dynamic>[],
};

Map<String, dynamic> _workspace(
  int id,
  String output, {
  bool visible = true,
  List<Map<String, dynamic>> nodes = const [],
  List<Map<String, dynamic>> floating = const [],
}) => {
  'type': 'workspace',
  'id': id,
  'name': '$id',
  'num': id,
  'output': output,
  'visible': visible,
  'focused': visible,
  'rect': _rect(0, 0, 1920, 1080),
  'nodes': nodes,
  'floating_nodes': floating,
};

Map<String, dynamic> _output(
  String name,
  Map<String, dynamic> rect,
  List<Map<String, dynamic>> workspaces,
) => {
  'type': 'output',
  'id': name.hashCode,
  'name': name,
  'rect': rect,
  'active': true,
  'nodes': workspaces,
};

BaseNode _tree(List<Map<String, dynamic>> outputs) => BaseNode.fromJson({
  'type': 'root',
  'id': 1,
  'name': 'root',
  'rect': _rect(0, 0, 3840, 1080),
  'nodes': outputs,
});

/// One output, one showing workspace.
BaseNode _desk({
  List<Map<String, dynamic>> tiled = const [],
  List<Map<String, dynamic>> floating = const [],
}) => _tree([
  _output('DP-1', _rect(0, 0, 1920, 1080), [
    _workspace(1, 'DP-1', nodes: tiled, floating: floating),
  ]),
]);

WindowEvent _event(String change, int id) => WindowEvent.fromJson({
  'change': change,
  'container': _window(id, _rect(0, 0, 100, 100)),
});

/// A compositor the test answers for.
class _FakeSource implements WindowTreeSource {
  _FakeSource(this.tree);

  BaseNode tree;
  int reads = 0;
  Object? failure;
  final StreamController<Event> _events = StreamController.broadcast(
    sync: true,
  );

  void emit(Event event) => _events.add(event);

  @override
  Future<BaseNode> readTree() async {
    reads++;
    if (failure case final failure?) throw failure;
    return tree;
  }

  @override
  StreamSubscription<Event> listen(
    void Function(Event event) onEvent, {
    Function? onError,
  }) => _events.stream.listen(onEvent, onError: onError);
}

const _box = WindowBox(
  id: 1,
  rect: Rect.fromLTWH(0, 0, 800, 600),
  output: 'DP-1',
);

WindowBox _at(Rect rect, {int id = 1, bool visible = true, int moves = 0}) =>
    WindowBox(
      id: id,
      rect: rect,
      output: 'DP-1',
      visible: visible,
      moves: moves,
    );

void main() {
  group('the tree, read', () {
    test('a tiled window is its window_rect inside its slot', () {
      final scene = readWindowScene(
        _desk(
          tiled: [
            _window(
              7,
              _rect(100, 40, 900, 1000),
              windowRect: _rect(8, 8, 884, 984),
            ),
          ],
        ),
      );
      expect(scene.windows.single.rect, const Rect.fromLTWH(108, 48, 884, 984));
      expect(scene.windows.single.floating, isFalse);
      expect(scene.outputs, {'DP-1': const Rect.fromLTWH(0, 0, 1920, 1080)});
    });

    test('a floating window\'s window_rect is already absolute', () {
      final scene = readWindowScene(
        _desk(
          floating: [
            _window(
              7,
              _rect(400, 300, 640, 480),
              windowRect: _rect(402, 302, 636, 476),
              floating: true,
            ),
          ],
        ),
      );
      expect(
        scene.windows.single.rect,
        const Rect.fromLTWH(402, 302, 636, 476),
      );
      expect(scene.windows.single.floating, isTrue);
      expect(scene.hasVisibleFloating, isTrue);
    });

    test('a window with no window_rect is its slot', () {
      final scene = readWindowScene(
        _desk(tiled: [_window(7, _rect(100, 40, 900, 1000))]),
      );
      expect(
        scene.windows.single.rect,
        const Rect.fromLTWH(100, 40, 900, 1000),
      );
    });

    test('windows are found through splits, and a split is not one', () {
      final scene = readWindowScene(
        _desk(
          tiled: [
            _split(50, [
              _window(1, _rect(0, 0, 960, 1080)),
              _split(51, [
                _window(2, _rect(960, 0, 960, 540)),
                _window(3, _rect(960, 540, 960, 540)),
              ]),
            ]),
          ],
        ),
      );
      expect([for (final w in scene.windows) w.id], [1, 2, 3]);
    });

    test('floating windows are over the tiled ones, the focused one last', () {
      final scene = readWindowScene(
        _desk(
          tiled: [_window(1, _rect(0, 0, 1920, 1080))],
          floating: [
            _window(2, _rect(10, 10, 300, 300), floating: true, focused: true),
            _window(3, _rect(50, 50, 300, 300), floating: true),
          ],
        ),
      );
      expect([for (final w in scene.windows) w.id], [1, 3, 2]);
    });

    test('a hidden workspace\'s windows are listed, and not in view', () {
      final scene = readWindowScene(
        _tree([
          _output('DP-1', _rect(0, 0, 1920, 1080), [
            _workspace(1, 'DP-1', nodes: [_window(1, _rect(0, 0, 1920, 1080))]),
            _workspace(
              2,
              'DP-1',
              visible: false,
              nodes: [_window(2, _rect(0, 0, 1920, 1080))],
              floating: [
                // Miracle reports a floating window visible wherever it is.
                _window(3, _rect(10, 10, 300, 300), floating: true),
              ],
            ),
          ]),
        ]),
      );
      expect(
        {for (final w in scene.windows) w.id: w.visible},
        {1: true, 2: false, 3: false},
      );
      expect(scene.hasVisibleFloating, isFalse);
    });

    test('a tab that is not showing is not in view', () {
      final scene = readWindowScene(
        _desk(
          tiled: [
            _split(50, [
              _window(1, _rect(0, 0, 1920, 1080)),
              _window(2, _rect(0, 0, 1920, 1080), visible: false),
            ]),
          ],
        ),
      );
      expect(
        {for (final w in scene.windows) w.id: w.visible},
        {1: true, 2: false},
      );
    });

    test('a fullscreen window leaves nothing on its workspace in view', () {
      final scene = readWindowScene(
        _desk(
          tiled: [
            _window(1, _rect(0, 0, 1920, 1080), fullscreen: 1),
            _window(2, _rect(960, 0, 960, 1080)),
          ],
          floating: [_window(3, _rect(10, 10, 300, 300), floating: true)],
        ),
      );
      expect(scene.windows.any((w) => w.visible), isFalse);
    });

    test('the windows of an output are in that output\'s coordinates', () {
      final scene = readWindowScene(
        _tree([
          _output('DP-1', _rect(0, 0, 1920, 1080), [
            _workspace(
              1,
              'DP-1',
              nodes: [_window(1, _rect(0, 32, 1920, 1048))],
            ),
          ]),
          _output('HDMI-1', _rect(1920, 200, 1280, 1024), [
            _workspace(
              2,
              'HDMI-1',
              nodes: [_window(2, _rect(1920, 232, 1280, 992))],
            ),
          ]),
        ]),
      );
      expect(
        scene.on('HDMI-1').single.rect,
        const Rect.fromLTWH(0, 32, 1280, 992),
      );
      expect(scene.on('DP-1').single.id, 1);
      // Two outputs and no name to go on: nothing, rather than a guess.
      expect(scene.on(''), isEmpty);
      expect(scene.on('eDP-1'), isEmpty);
    });

    test('a scene with one output is that output, named or not', () {
      final scene = readWindowScene(
        _desk(tiled: [_window(1, _rect(0, 32, 1920, 1048))]),
      );
      expect(scene.on('').single.id, 1);
      expect(scene.on(null).single.id, 1);
    });

    test('only the windows over a window cover it', () {
      final covers = coveringRects([
        _at(const Rect.fromLTWH(0, 0, 900, 1000)),
        _at(const Rect.fromLTWH(900, 0, 900, 1000), id: 2),
        _at(const Rect.fromLTWH(800, 300, 300, 300), id: 3),
        _at(const Rect.fromLTWH(850, 350, 300, 300), id: 4, visible: false),
      ]);
      expect(covers[0], [const Rect.fromLTWH(800, 300, 300, 300)]);
      expect(covers[1], [const Rect.fromLTWH(800, 300, 300, 300)]);
      // The one over it is not in view, so nothing is.
      expect(covers[2], isEmpty);
    });
  });

  group('the store', () {
    testWidgets('asks the compositor nothing until something holds a lease', (
      tester,
    ) async {
      final source = _FakeSource(
        _desk(tiled: [_window(1, _rect(0, 0, 1920, 1080))]),
      );
      final store = WindowGeometryStore.forTesting()..attachSource(source);
      await tester.pump(const Duration(seconds: 5));
      expect(source.reads, 0);
      expect(store.scene.windows, isEmpty);

      store.acquire();
      await tester.pump();
      expect(source.reads, 1);
      expect(store.scene.windows.single.id, 1);

      store.release();
      source.emit(_event('move', 1));
      await tester.pump(const Duration(seconds: 5));
      expect(source.reads, 1);
      expect(store.scene.windows, isEmpty);
      store.dispose();
    });

    testWidgets('tiled windows are followed by events alone', (tester) async {
      final source = _FakeSource(
        _desk(tiled: [_window(1, _rect(0, 0, 1920, 1080))]),
      );
      final store = WindowGeometryStore.forTesting()
        ..attachSource(source)
        ..acquire();
      var notified = 0;
      store.addListener(() => notified++);
      await tester.pump();
      expect(notified, 1);
      expect(store.polling, isFalse);

      // Nothing is timed: an hour of nothing is no reads at all.
      await tester.pump(const Duration(hours: 1));
      expect(source.reads, 1);

      source.tree = _desk(
        tiled: [
          _window(1, _rect(0, 0, 960, 1080)),
          _window(2, _rect(960, 0, 960, 1080)),
        ],
      );
      source.emit(_event('new', 2));
      await tester.pump();
      expect(source.reads, 2);
      expect(notified, 2);
      expect(store.scene.windows.length, 2);
      store.dispose();
    });

    testWidgets('a move the rectangle does not show is still a move', (
      tester,
    ) async {
      final source = _FakeSource(
        _desk(tiled: [_window(1, _rect(0, 0, 1920, 1080))]),
      );
      final store = WindowGeometryStore.forTesting()
        ..attachSource(source)
        ..acquire();
      await tester.pump();
      var notified = 0;
      store.addListener(() => notified++);

      // Dragged out of its slot and dropped back into it.
      source.emit(_event('move', 1));
      await tester.pump();
      expect(store.scene.windows.single.moves, 1);
      expect(notified, 1);

      // A mark is none of this store's business, and a focus that changes
      // nothing it draws is read and not announced.
      source.emit(_event('mark', 1));
      await tester.pump();
      expect(source.reads, 2);
      source.emit(_event('focus', 1));
      await tester.pump();
      expect(source.reads, 3);
      expect(notified, 1);
      store.dispose();
    });

    testWidgets('a floating window in view is polled, and only then', (
      tester,
    ) async {
      final floating = _desk(
        floating: [_window(9, _rect(100, 100, 400, 300), floating: true)],
      );
      final source = _FakeSource(floating);
      final store =
          WindowGeometryStore.forTesting(now: tester.binding.clock.now)
            ..attachSource(source)
            ..acquire();
      var notified = 0;
      store.addListener(() => notified++);
      await tester.pump();
      expect(store.polling, isTrue);

      // Past the chase that follows the first read: a few times a second,
      // and a tree that says the same thing announces nothing.
      await tester.pump(const Duration(seconds: 3));
      final settled = source.reads;
      await tester.pump(const Duration(seconds: 2));
      expect(source.reads - settled, inInclusiveRange(7, 9));
      expect(notified, 1);

      // A drag: no event until it ends, and the poll finds it anyway.
      source.tree = _desk(
        floating: [_window(9, _rect(180, 140, 400, 300), floating: true)],
      );
      await tester.pump(kWindowPollIdle);
      expect(store.scene.windows.single.rect.left, 180);
      expect(notified, 2);

      // And follows it closely for a moment afterwards.
      final before = source.reads;
      await tester.pump(const Duration(milliseconds: 500));
      expect(source.reads - before, greaterThanOrEqualTo(8));

      // The window is tiled again: nothing left to poll for.
      source.tree = _desk(tiled: [_window(9, _rect(0, 0, 1920, 1080))]);
      source.emit(_event('floating', 9));
      await tester.pump();
      expect(store.polling, isFalse);
      final after = source.reads;
      await tester.pump(const Duration(minutes: 1));
      expect(source.reads, after);
      store.dispose();
    });

    testWidgets('a read that fails keeps the last windows and says why', (
      tester,
    ) async {
      final source = _FakeSource(
        _desk(tiled: [_window(1, _rect(0, 0, 1920, 1080))]),
      );
      final store = WindowGeometryStore.forTesting()
        ..attachSource(source)
        ..acquire();
      await tester.pump();

      source.failure = StateError('no reply');
      source.emit(_event('move', 1));
      await tester.pump();
      expect(store.error, contains('no reply'));
      expect(store.scene.windows.single.id, 1);

      source.failure = null;
      source.emit(_event('focus', 1));
      await tester.pump();
      expect(store.error, isNull);
      store.dispose();
    });

    testWidgets('losing the compositor empties the scene', (tester) async {
      final source = _FakeSource(
        _desk(
          floating: [_window(9, _rect(100, 100, 400, 300), floating: true)],
        ),
      );
      final store = WindowGeometryStore.forTesting()
        ..attachSource(source)
        ..acquire();
      await tester.pump();
      expect(store.scene.windows, isNotEmpty);

      store.attachSource(null);
      expect(store.scene, WindowScene.empty);
      expect(store.polling, isFalse);
      final reads = source.reads;
      await tester.pump(const Duration(seconds: 5));
      expect(source.reads, reads);
      store.dispose();
    });
  });

  group('the ice', () {
    test('a plan is the same twice and different between windows', () {
      const size = Size(800, 600);
      final a = planFrost(size, reach: 56, seed: 1);
      final b = planFrost(size, reach: 56, seed: 1);
      final c = planFrost(size, reach: 56, seed: 2);
      expect(a.spines.length, b.spines.length);
      expect(a.edges.first.teeth.first.depth, b.edges.first.teeth.first.depth);
      expect(
        a.edges.first.teeth.first.depth,
        isNot(c.edges.first.teeth.first.depth),
      );
      expect(a.edges.length, 4);
    });

    test('a window too small to frost is left alone', () {
      expect(
        planFrost(const Size(40, 300), reach: 56, seed: 1).isEmpty,
        isTrue,
      );
      expect(
        planFrost(const Size(800, 600), reach: 0, seed: 1).isEmpty,
        isTrue,
      );
    });

    test('ice stays inside its window and its reach', () {
      for (final size in const [
        Size(800, 600),
        Size(1920, 1048),
        Size(120, 90),
      ]) {
        final plan = planFrost(size, reach: 56, seed: 3);
        final paths = frostPaths(plan, 1);
        final bounds = Offset.zero & size;
        for (final (_, crust) in paths.crusts) {
          final box = crust.getBounds();
          expect(bounds.inflate(0.5).contains(box.topLeft), isTrue);
          expect(bounds.inflate(0.5).contains(box.bottomRight), isTrue);
        }
        // The crust is a border: however big the window, its middle is clear.
        final clear = bounds.deflate(plan.cap * 1.7);
        if (!clear.isEmpty) {
          for (final (_, crust) in paths.crusts) {
            expect(crust.contains(clear.center), isFalse);
          }
        }
        expect(plan.cap, lessThanOrEqualTo(size.shortestSide * 0.42));
      }
    });

    test('it grows while the window is still, and stops when grown', () {
      final field = FrostField(reach: 56, growth: 40)..update(const [_box], 0);
      expect(field.growthOf(1, 0), 0);
      var last = 0.0;
      for (var t = 1.0; t <= 40; t += 1) {
        final now = field.growthOf(1, t);
        expect(now, greaterThanOrEqualTo(last));
        last = now;
      }
      expect(field.growthOf(1, 20), inExclusiveRange(0.5, 1));
      expect(field.growthOf(1, 40), 1);
      expect(field.growthOf(1, 4000), 1);

      // A step at a time, and then no more steps to wait for.
      expect(field.nextStageAt(0), closeTo(40 / kFrostStages, 1e-9));
      expect(field.nextStageAt(39.99), closeTo(40, 1e-6));
      expect(field.nextStageAt(40), isNull);
      expect(field.animating(40), isFalse);
    });

    test('the same tree again changes nothing', () {
      final field = FrostField(reach: 56, growth: 40)..update(const [_box], 0);
      field.update(const [_box], 30);
      expect(field.growthOf(1, 30), greaterThan(0.5));
      expect(field.shardCount, 0);
    });

    test('a move shatters it, and it starts again from nothing', () {
      final field = FrostField(reach: 56, growth: 40)..update(const [_box], 0);
      field.update([_at(const Rect.fromLTWH(60, 0, 800, 600))], 30);
      expect(field.shardCount, greaterThan(20));
      expect(field.shardCount, lessThanOrEqualTo(kShardsPerWindow));
      expect(field.flying(30.1), isTrue);
      expect(field.growthOf(1, 30), 0);
      expect(field.growthOf(1, 50), inExclusiveRange(0.5, 1));
      expect(field.growthOf(1, 70), 1);

      // The shards are gone in under a second, and then nothing flies.
      expect(field.flying(30 + kShardLife + 0.1), isFalse);
      field.prune(31);
      expect(field.shardCount, 0);
    });

    test('a resize, and a move the compositor only reports, shatter too', () {
      final resized = FrostField(reach: 56, growth: 40)
        ..update(const [_box], 0)
        ..update([_at(const Rect.fromLTWH(0, 0, 700, 600))], 30);
      expect(resized.shardCount, greaterThan(0));
      expect(resized.growthOf(1, 30), 0);

      final reported = FrostField(reach: 56, growth: 40)
        ..update(const [_box], 0)
        ..update([_at(_box.rect, moves: 1)], 30);
      expect(reported.shardCount, greaterThan(0));
      expect(reported.growthOf(1, 30), 0);
    });

    test(
      'a window that moves again before any ice has grown breaks nothing',
      () {
        final field = FrostField(reach: 56, growth: 40)
          ..update(const [_box], 0);
        for (var i = 1; i <= 20; i++) {
          field.update([_at(Rect.fromLTWH(i * 12.0, 0, 800, 600))], i * 0.05);
        }
        expect(field.shardCount, 0);
      },
    );

    test('a window out of view keeps frosting, and breaks nothing unseen', () {
      final field = FrostField(reach: 56, growth: 40)..update(const [_box], 0);
      field.update([_at(_box.rect, visible: false)], 5);
      // Nothing in view is growing, so there is nothing to wake for.
      expect(field.nextStageAt(5), isNull);
      expect(field.growthOf(1, 40), 1);

      // Back in view fully frosted, held back for a moment and faded in.
      field.update(const [_box], 60);
      expect(field.growthOf(1, 60), 1);
      expect(field.revealing(60.1), isTrue);
      expect(
        field.revealing(60 + kFrostRevealDelay + kFrostRevealFade),
        isFalse,
      );
      expect(field.shardCount, 0);

      // Moved while nobody could see it: it starts again, quietly.
      field
        ..update([_at(_box.rect, visible: false)], 70)
        ..update([
          _at(const Rect.fromLTWH(9, 9, 800, 600), visible: false),
        ], 71);
      expect(field.shardCount, 0);
      expect(field.growthOf(1, 71), 0);
    });

    test('a closed window\'s ice breaks; a lost compositor\'s does not', () {
      final closed = FrostField(reach: 56, growth: 40)
        ..update(const [_box], 0)
        ..update(const [], 30);
      expect(closed.windowCount, 0);
      expect(closed.shardCount, greaterThan(0));

      final lost = FrostField(reach: 56, growth: 40)
        ..update(const [_box], 0)
        ..clear();
      expect(lost.windowCount, 0);
      expect(lost.shardCount, 0);
    });

    test('there are never more shards than the cap', () {
      final field = FrostField(reach: 80, growth: 10);
      final boxes = [
        for (var i = 0; i < 8; i++)
          _at(Rect.fromLTWH(i * 200.0, 0, 1900, 1000), id: i + 1),
      ];
      field.update(boxes, 0);
      field.update([
        for (final box in boxes)
          _at(box.rect.shift(const Offset(5, 5)), id: box.id),
      ], 10);
      expect(field.shardCount, kFrostMaxShards);
    });

    test('a shard falls, and fades late', () {
      const shard = FrostShard(
        from: Offset(100, 100),
        velocity: Offset(40, -60),
        born: 2,
        life: 0.8,
        size: 6,
        turn: 0,
        spin: 3,
        bright: false,
      );
      expect(shard.at(2), const Offset(100, 100));
      expect(shard.at(2.6).dy, greaterThan(100));
      expect(shard.at(2.6).dx, closeTo(124, 1e-9));
      expect(shard.alpha(2.2), greaterThan(0.9));
      expect(shard.alpha(2.8), closeTo(0, 1e-9));
      expect(shard.alive(2.79), isTrue);
      expect(shard.alive(2.81), isFalse);
    });
  });

  group('the overlay', () {
    final icy = ThemeConfig.fromMap(const {
      'window_decor': 'ice',
      'window_decor_growth': 20,
    });

    Future<(WindowGeometryStore, _FakeSource)> pump(
      WidgetTester tester, {
      required BaseNode tree,
      ThemeConfig? theme,
    }) async {
      final source = _FakeSource(tree);
      final store = WindowGeometryStore.forTesting(
        now: tester.binding.clock.now,
      )..attachSource(source);
      addTearDown(store.dispose);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: ThemeScope(
            theme: theme ?? icy,
            child: SizedBox(
              width: 800,
              height: 600,
              child: WindowDecorOverlay(
                connector: 'DP-1',
                store: store,
                now: tester.binding.clock.now,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      return (store, source);
    }

    FrostField? fieldOf(WidgetTester tester) => WindowDecorOverlay.debugField(
      tester.state(find.byType(WindowDecorOverlay)),
    );

    testWidgets('grows by timer, then rests with nothing running', (
      tester,
    ) async {
      await pump(
        tester,
        tree: _desk(tiled: [_window(1, _rect(0, 32, 800, 568))]),
      );
      final field = fieldOf(tester)!;
      expect(field.windowCount, 1);

      // Growing: a timer to the next step, and no ticker.
      await tester.pump(const Duration(seconds: 5));
      expect(tester.binding.transientCallbackCount, 0);
      expect(field.growthOf(1, 5), greaterThan(0));

      // Grown: nothing left that could wake the shell.
      await tester.pump(const Duration(seconds: 20));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.binding.transientCallbackCount, 0);
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(field.growthOf(1, 30), 1);
      // The test binding fails a test that ends with a timer pending, which
      // is the other half of "nothing running".
    });

    testWidgets('a move plays shards for under a second, then starts over', (
      tester,
    ) async {
      final (_, source) = await pump(
        tester,
        tree: _desk(tiled: [_window(1, _rect(0, 32, 800, 568))]),
      );
      final field = fieldOf(tester)!;
      await tester.pump(const Duration(seconds: 25));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.binding.transientCallbackCount, 0);

      source.tree = _desk(
        tiled: [
          _window(1, _rect(0, 32, 400, 568)),
          _window(2, _rect(400, 32, 400, 568)),
        ],
      );
      source.emit(_event('move', 1));
      await tester.pump();
      expect(field.shardCount, greaterThan(0));
      expect(tester.binding.transientCallbackCount, 1);

      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.binding.transientCallbackCount, 1);

      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.binding.transientCallbackCount, 0);

      // And both windows frost over again from nothing.
      await tester.pump(const Duration(seconds: 21));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.binding.transientCallbackCount, 0);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('takes no hits', (tester) async {
      await pump(
        tester,
        tree: _desk(tiled: [_window(1, _rect(0, 32, 800, 568))]),
      );
      await tester.pump(const Duration(seconds: 25));
      await tester.pump(const Duration(seconds: 1));
      final result = tester.hitTestOnBinding(const Offset(4, 36));
      expect(
        result.path.map((entry) => entry.target).whereType<RenderCustomPaint>(),
        isEmpty,
      );
    });

    testWidgets('a theme that draws on no windows holds no lease', (
      tester,
    ) async {
      final (store, source) = await pump(
        tester,
        tree: _desk(tiled: [_window(1, _rect(0, 32, 800, 568))]),
        theme: const ThemeConfig(),
      );
      expect(const ThemeConfig().windowDecor, WindowDecor.none);
      expect(fieldOf(tester), isNull);
      expect(find.byType(CustomPaint), findsNothing);
      expect(store.scene.windows, isEmpty);
      expect(source.reads, 0);
    });
  });
}
