// The Storage page: the chart's layout, and the page itself over a real scan
// of a small tree — run on the test's own isolate, since a worker isolate
// never answers inside a widget test's fake time.

import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonswing_host/moonswing_host.dart';
import 'package:moonswing_host/standalone.dart';

import 'package:moonmonitor/monitor/monitor_view.dart';
import 'package:moonmonitor/monitor/storage/storage_list.dart';
import 'package:moonmonitor/monitor/storage/storage_page.dart';
import 'package:moonmonitor/monitor/storage/storage_palette.dart';
import 'package:moonmonitor/monitor/storage/storage_summary.dart';
import 'package:moonmonitor/monitor/storage/sunburst.dart';
import 'package:moonmonitor/monitor/storage/sunburst_layout.dart';
import 'package:moonmonitor/storage/file_category.dart';
import 'package:moonmonitor/storage/scan_tree.dart';
import 'package:moonmonitor/storage/scan_workers.dart';
import 'package:moonmonitor/storage/storage_store.dart';
import 'package:moonmonitor/storage/volumes.dart';
import 'package:moonmonitor/system/disk_reader.dart';
import 'package:moonmonitor/system/models.dart';
import 'package:moonmonitor/system/proc_reader.dart';
import 'package:moonmonitor/system/process_sampler.dart';
import 'package:moonmonitor/system/system_stats_store.dart';

import 'monitor_harness.dart';
import 'storage_fixture.dart';

/// The standalone host, except that what leaves the app — a folder opened,
/// a path copied — is recorded instead of done.
class _RecordingHost extends StandaloneMoonswingHost {
  _RecordingHost();

  final List<String> opened = [];
  final List<String> copied = [];

  @override
  bool openUri(String uri) {
    opened.add(uri);
    return true;
  }

  @override
  Future<MoonswingCopyResult> copyText(String text) async {
    copied.add(text);
    return MoonswingCopyResult.copied;
  }
}

class _NoProcesses implements ProcessSampler {
  @override
  Future<List<ProcessRaw>> sample(Set<int> skipCmdlineFor) async => const [];
}

void main() {
  late StorageFixture fixture;
  late _RecordingHost host;

  setUp(() {
    fixture = StorageFixture();
    host = _RecordingHost();
  });
  tearDown(() => fixture.dispose());

  /// A volume the fixture's tree is "on", and one nearly full beside it.
  StorageVolumes volumes() => StorageVolumes(
    volumes: [
      StorageVolume(
        mountPoint: fixture.path,
        device: '8:1',
        source: '/dev/sda1',
        fsType: 'ext4',
        totalBytes: 100 * 1024 * 1024,
        freeBytes: 60 * 1024 * 1024,
        availableBytes: 55 * 1024 * 1024,
      ),
      const StorageVolume(
        mountPoint: '/run/media/ada/Backup',
        device: '8:17',
        source: '/dev/sdb1',
        fsType: 'exfat',
        totalBytes: 1000,
        freeBytes: 40,
        availableBytes: 40,
      ),
    ],
    mounts: [
      MountEntry(
        mountPoint: fixture.path,
        root: '/',
        device: '8:1',
        fsType: 'ext4',
        source: '/dev/sda1',
      ),
    ],
  );

  StorageStore storage({String? home}) {
    final store = StorageStore(
      home: home ?? '${fixture.path}/projects',
      readVolumes: () async => volumes(),
      workers: (_) => InlineScanWorkers(),
    );
    addTearDown(store.dispose);
    return store;
  }

  Future<void> pump(WidgetTester tester, Widget child, {Size? size}) async {
    await tester.pumpWidget(
      MoonswingHostScope(
        host: host,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: DefaultTextStyle(
            style: const TextStyle(fontSize: 14),
            child: Overlay.wrap(
              child: size == null
                  ? child
                  : Center(
                      child: SizedBox(
                        width: size.width,
                        height: size.height,
                        child: child,
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }

  /// Lets a scan run to its end and the page catch up with it.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  void useDesktopView(
    WidgetTester tester, [
    Size size = const Size(1100, 760),
  ]) {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
  }

  Finder row(String name) => find.descendant(
    of: find.byType(StorageEntryList),
    matching: find.text(name),
  );

  /// A part of the breadcrumb — the one horizontal scroller on the page.
  Finder crumb(String name) => find.descendant(
    of: find.byType(SingleChildScrollView),
    matching: find.text(name),
  );

  group('the chart\'s layout', () {
    test('fills the first ring with the folder, largest first', () async {
      final tree = (await scanToEnd(fixture.path)).tree;
      final layout = SunburstLayout.compute(tree, ScanTree.root);
      final ring = layout.rings.first;

      expect(layout.total, tree.bytesOf(ScanTree.root));
      // media (the film), then links, then projects.
      expect(
        [
          for (final arc in ring)
            if (arc.kind == SunburstArcKind.node) tree.nameOf(arc.node),
        ],
        ['media', 'links', 'projects'],
      );
      expect(ring.first.start, 0);
      expect(ring.first.slot, 0);
      expect(ring[1].slot, 1);
      // Each arc starts where the last ended, and together they are (nearly)
      // the whole turn: the root's own blocks are the only thing not drawn.
      for (var i = 1; i < ring.length; i++) {
        expect(ring[i].start, closeTo(ring[i - 1].end, 1e-9));
      }
      expect(ring.last.end, lessThanOrEqualTo(2 * math.pi + 1e-9));
      expect(ring.last.end, greaterThan(2 * math.pi * 0.95));
    });

    test('puts a folder\'s contents in the ring outside it, in its span and '
        'its colour', () async {
      final tree = (await scanToEnd(fixture.path)).tree;
      final layout = SunburstLayout.compute(tree, ScanTree.root);
      final media = layout.rings.first.first;
      final film = layout.rings[1].first;

      expect(tree.nameOf(film.node), 'film.mkv');
      expect(film.parent, media.node);
      expect(film.top, media.node);
      expect(film.slot, media.slot);
      expect(film.start, media.start);
      expect(film.end, lessThanOrEqualTo(media.end + 1e-9));
      // Found again by where it is.
      expect(layout.arcAt(2, film.start + film.sweep / 2), same(film));
      expect(layout.arcAt(1, media.start + 0.01), same(media));
      expect(layout.arcAt(9, 1), isNull);
    });

    test('lumps what is too thin to draw into one arc, so the ring stays '
        'full', () async {
      final tree = (await scanToEnd(fixture.path)).tree;
      // A floor so high that only the largest child clears it.
      final layout = SunburstLayout.compute(
        tree,
        ScanTree.root,
        minSweep: 2 * math.pi * 0.4,
      );
      final ring = layout.rings.first;
      expect(ring, hasLength(2));
      expect(ring.first.kind, SunburstArcKind.node);
      expect(ring.last.kind, SunburstArcKind.rest);
      expect(ring.last.slot, -1);
      expect(
        ring.first.bytes + ring.last.bytes,
        closeTo(tree.bytesOf(ScanTree.root), 8192),
      );
    });

    test('an empty folder has no arcs', () async {
      final tree = (await scanToEnd('${fixture.path}/projects/empty')).tree;
      final layout = SunburstLayout.compute(tree, ScanTree.root);
      expect(layout.rings.first, isEmpty);
    });

    test('a ring is found from a point, and the centre is not a ring', () {
      final geometry = SunburstGeometry(const Size(300, 300), 4);
      expect(geometry.locate(const Offset(150, 150)).$1, 0);
      // Straight up from the centre is the start of the turn…
      final (ring, angle) = geometry.locate(
        Offset(150, 150 - geometry.hole - 2),
      );
      expect(ring, 1);
      expect(angle, closeTo(0, 1e-9));
      // …and to the right is a quarter of the way round.
      expect(
        geometry.locate(Offset(150 + geometry.hole + 2, 150)).$2,
        closeTo(math.pi / 2, 1e-9),
      );
      expect(geometry.locate(const Offset(1, 1)).$1, -1);
      expect(geometry.bounds.last, closeTo(geometry.outer, 1e-9));
    });
  });

  group('the rows', () {
    test('are the folder\'s children in the chart\'s order and colours, with '
        'the small files as one', () async {
      final tree = (await scanToEnd(fixture.path)).tree;
      final media = nodeAt(tree, 'media');
      final entries = buildStorageEntries(tree, media, scanning: false);

      expect(entries.map((e) => e.name), [
        'film.mkv',
        'photo.JPG',
        '1 file under 64K',
      ]);
      expect(entries.first.kind, StorageEntryKind.file);
      expect(entries.first.slot, 0);
      expect(entries.last.kind, StorageEntryKind.smallFiles);
      expect(entries.last.slot, -1);
      expect(entries.last.opens, isFalse);
      final sum = entries.fold<double>(0, (a, e) => a + e.fraction);
      expect(sum, lessThanOrEqualTo(1 + 1e-9));
      expect(sum, greaterThan(0.95));

      final top = buildStorageEntries(tree, ScanTree.root, scanning: false);
      expect(top.first.name, 'media');
      expect(top.first.opens, isTrue);
      expect(top.first.files, 3);
    });

    test('a file\'s glyph is its kind\'s', () {
      expect(glyphForFileName('a.mkv'), MoonswingGlyph.fileVideo);
      expect(glyphForFileName('a.PDF'), MoonswingGlyph.filePdf);
      expect(glyphForFileName('a.txt'), MoonswingGlyph.fileText);
      expect(glyphForFileName('a.zip'), MoonswingGlyph.fileArchive);
      expect(glyphForFileName('a'), MoonswingGlyph.file);
    });
  });

  group('the bar of what the space is made of', () {
    test('is the scan\'s files by kind, in the fixed order', () async {
      final scan = await scanToEnd(fixture.path);
      final palette = StoragePalette.of(kTestStyle);
      final segments = buildStorageSegments(scan, null, palette);

      final labels = [for (final s in segments) s.label];
      final order = [for (final c in FileCategory.values) c.label];
      expect(labels, [
        for (final label in order)
          if (labels.contains(label)) label,
      ]);
      expect(labels, contains('Videos'));
      expect(labels, isNot(contains('Audio')));
      expect(
        segments.fold<double>(0, (a, s) => a + s.bytes),
        scan.tree.bytesOf(ScanTree.root),
      );
      // A kind keeps its colour whatever else was found.
      expect(
        segments.firstWhere((s) => s.label == 'Videos').color,
        palette.category(FileCategory.videos),
      );
    });

    test('adds what a whole-disk scan could not account for', () async {
      final scan = await scanToEnd(fixture.path);
      final palette = StoragePalette.of(kTestStyle);
      final all = volumes().volumes.first;
      // The volume says 40M is used; the scan found a little over 1M.
      final segments = buildStorageSegments(scan, all, palette);
      expect(segments.last.label, 'Not readable');
      expect(
        segments.last.bytes,
        closeTo(all.usedBytes - scan.tree.bytesOf(ScanTree.root), 1),
      );

      // Not for a scan of a folder on that disk: most of a disk is always
      // outside one folder.
      final inner = await scanToEnd('${fixture.path}/media');
      expect(
        buildStorageSegments(inner, all, palette).map((s) => s.label),
        isNot(contains('Not readable')),
      );
    });
  });

  group('the page', () {
    testWidgets('reads no disk until it is the page showing', (tester) async {
      useDesktopView(tester);
      final store = storage();
      await pump(tester, StoragePage(store: store, active: false));
      await settle(tester);
      expect(store.phase, StoragePhase.idle);
      expect(store.volumesLoaded, isFalse);

      await pump(tester, StoragePage(store: store, active: true));
      await settle(tester);
      expect(store.phase, StoragePhase.done);
      expect(store.scannedPath, '${fixture.path}/projects');
      expect(store.volumesLoaded, isTrue);
    });

    testWidgets('shows the home folder scanned: its size, its folders, the '
        'volumes', (tester) async {
      useDesktopView(tester);
      final store = storage(home: fixture.path);
      await pump(tester, StoragePage(store: store, active: true));
      await settle(tester);

      expect(tester.takeException(), isNull);
      expect(find.text('Home folder'), findsOneWidget);
      expect(find.textContaining('scanned in'), findsOneWidget);
      expect(row('media'), findsOneWidget);
      expect(row('links'), findsOneWidget);
      expect(row('projects'), findsOneWidget);
      // The chart is there, and so are the kinds found.
      expect(find.byType(Sunburst), findsOneWidget);
      expect(find.text('Videos'), findsOneWidget);
      // A disk nearly full says so in words.
      expect(find.text('Backup'), findsOneWidget);
      expect(find.textContaining('Almost full'), findsOneWidget);
    });

    testWidgets('a folder row opens the folder; the breadcrumb and the '
        'chart\'s centre go back up', (tester) async {
      useDesktopView(tester);
      final store = storage(home: fixture.path);
      await pump(tester, StoragePage(store: store, active: true));
      await settle(tester);

      await tester.tap(row('projects'));
      await settle(tester);
      expect(row('app'), findsOneWidget);
      expect(row('empty'), findsOneWidget);
      expect(row('media'), findsNothing);

      await tester.tap(row('app'));
      await settle(tester);
      expect(row('build.zip'), findsOneWidget);

      // The centre of the chart is the folder above.
      await tester.tap(find.byType(Sunburst));
      await settle(tester);
      expect(row('app'), findsOneWidget);

      // The breadcrumb's first part is the top.
      await tester.tap(crumb('Home'));
      await settle(tester);
      expect(row('media'), findsOneWidget);
    });

    testWidgets('the mouse\'s back and forward buttons retrace the folders '
        'and lenses shown, only while it is the page showing', (tester) async {
      useDesktopView(tester);
      final store = storage(home: fixture.path);
      Future<void> button(int button) async {
        final gesture = await tester.startGesture(
          const Offset(400, 300),
          kind: PointerDeviceKind.mouse,
          buttons: button,
        );
        await gesture.up();
        await settle(tester);
      }

      await pump(tester, StoragePage(store: store, active: true));
      await settle(tester);

      await tester.tap(find.text('Largest files'));
      await settle(tester);
      await tester.tap(find.text('build.zip'));
      await settle(tester);
      expect(crumb('app'), findsOneWidget);
      await tester.tap(crumb('Home'));
      await settle(tester);
      expect(row('media'), findsOneWidget);

      await button(kBackMouseButton);
      expect(row('build.zip'), findsOneWidget);
      await button(kBackMouseButton);
      expect(find.text('film.mkv'), findsOneWidget);
      expect(crumb('app'), findsNothing);
      await button(kForwardMouseButton);
      expect(row('build.zip'), findsOneWidget);

      // Kept built behind another page, it is not what the buttons move.
      await pump(tester, StoragePage(store: store, active: false));
      await button(kBackMouseButton);
      expect(row('build.zip'), findsOneWidget);
    });

    testWidgets('an arc under the pointer is named at the centre and lit in '
        'the list; clicked, it opens', (tester) async {
      useDesktopView(tester);
      final store = storage(home: fixture.path);
      await pump(tester, StoragePage(store: store, active: true));
      await settle(tester);

      final chart = tester.getRect(find.byType(Sunburst));
      final geometry = SunburstGeometry(chart.size, kSunburstDepth);
      // Just inside the first ring, a little past twelve o'clock: the
      // largest folder's arc.
      final radius = geometry.hole + 6;
      final onMedia = chart.center + Offset(radius * 0.2, -radius * 0.98);

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(onMedia);
      await tester.pump();

      expect(
        find.descendant(
          of: find.byType(Sunburst),
          matching: find.text('media'),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('of this folder'), findsOneWidget);

      await tester.tapAt(onMedia);
      await settle(tester);
      expect(row('film.mkv'), findsOneWidget);
    });

    testWidgets('a row under the pointer offers to show it and to copy its '
        'path', (tester) async {
      useDesktopView(tester);
      final store = storage(home: fixture.path);
      await pump(tester, StoragePage(store: store, active: true));
      await settle(tester);

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(row('media')));
      await tester.pump();

      await tester.tap(find.byType(MoonswingIconButton).first);
      await tester.pump();
      expect(host.opened, [Uri.file('${fixture.path}/media').toString()]);

      await tester.tap(find.byType(MoonswingIconButton).last);
      await tester.pump();
      expect(host.copied, ['${fixture.path}/media']);
      // Neither opened the folder in the page.
      expect(row('media'), findsOneWidget);
    });

    testWidgets('lists the largest files, and one clicked shows its folder', (
      tester,
    ) async {
      useDesktopView(tester);
      final store = storage(home: fixture.path);
      await pump(tester, StoragePage(store: store, active: true));
      await settle(tester);

      await tester.tap(find.text('Largest files'));
      await settle(tester);
      expect(find.text('film.mkv'), findsOneWidget);
      expect(find.text('build.zip'), findsOneWidget);
      // Largest first.
      expect(
        tester.getTopLeft(find.text('film.mkv')).dy,
        lessThan(tester.getTopLeft(find.text('build.zip')).dy),
      );

      await tester.tap(find.text('build.zip'));
      await settle(tester);
      // Back under Folders, in projects/app.
      expect(row('build.zip'), findsOneWidget);
      expect(crumb('app'), findsOneWidget);
    });

    testWidgets('a volume\'s tile scans that volume', (tester) async {
      useDesktopView(tester);
      final store = storage();
      await pump(tester, StoragePage(store: store, active: true));
      await settle(tester);
      expect(store.scannedPath, '${fixture.path}/projects');

      // The fixture's root is the first volume, labelled by its last part.
      await tester.tap(find.text(fixture.path.split('/').last));
      await settle(tester);
      expect(store.scannedPath, fixture.path);
      expect(store.phase, StoragePhase.done);
      expect(row('media'), findsOneWidget);
    });

    testWidgets('a scan that cannot run says why, and offers another go', (
      tester,
    ) async {
      useDesktopView(tester);
      final store = storage(home: '${fixture.path}/gone');
      await pump(tester, StoragePage(store: store, active: true));
      await settle(tester);

      expect(store.phase, StoragePhase.failed);
      expect(find.text('This folder could not be read.'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      expect(find.byType(Sunburst), findsNothing);

      // The folder turns up: trying again finds it.
      Directory('${fixture.path}/gone').createSync();
      await tester.tap(find.text('Try again'));
      await settle(tester);
      expect(store.phase, StoragePhase.done);
    });

    testWidgets('a rescan starts over, and nothing ticks once it is done', (
      tester,
    ) async {
      useDesktopView(tester);
      final store = storage(home: fixture.path);
      await pump(tester, StoragePage(store: store, active: true));
      await settle(tester);
      final first = store.scan;

      File(
        '${fixture.path}/media/new.iso',
      ).writeAsBytesSync(List.filled(128 * 1024, 7), flush: true);
      await tester.tap(find.text('Rescan'));
      await settle(tester);
      expect(store.scan, isNot(same(first)));
      expect(store.phase, StoragePhase.done);

      await tester.tap(row('media'));
      // Past the rings growing in.
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(row('new.iso'), findsOneWidget);
      // A finished scan drawn at rest: no ticker, no timer.
      expect(tester.binding.transientCallbackCount, 0);
    });

    testWidgets('lays out at both extremes of the monitor\'s page', (
      tester,
    ) async {
      final store = storage(home: fixture.path);
      for (final size in kOverviewPageExtremes) {
        useDesktopView(tester, size);
        await pump(tester, StoragePage(store: store, active: true), size: size);
        await settle(tester);
        expect(
          tester.takeException(),
          isNull,
          reason: 'the storage page overflowed at $size',
        );
        expect(find.text('Home folder'), findsOneWidget);

        // And with the list in view, at the bottom of a short page.
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
        await settle(tester);
        expect(tester.takeException(), isNull);
        expect(row('media'), findsOneWidget);
      }
    });
  });

  group('the monitor', () {
    testWidgets('has Storage as a page, which scans when it is opened', (
      tester,
    ) async {
      useDesktopView(tester);
      final proc = Directory('${fixture.path}/proc')..createSync();
      File('${proc.path}/stat').writeAsStringSync(
        'cpu  0 0 0 0 0 0 0 0 0 0\ncpu0 0 0 0 0 0 0 0 0 0 0\n',
      );
      File('${proc.path}/meminfo').writeAsStringSync('MemTotal: 1000 kB\n');
      File('${proc.path}/uptime').writeAsStringSync('100.0 90.0\n');
      final stats = SystemStatsStore.forTesting(
        reader: ProcReader(procRoot: proc.path, sysRoot: proc.path),
        sampler: _NoProcesses(),
        disks: DiskReader(runner: (_, _) async => ProcessResult(0, 0, '', '')),
      );
      addTearDown(stats.dispose);
      final store = storage();

      await pump(
        tester,
        MonitorView(active: true, store: stats, storage: store),
      );
      await tester.pump();
      // On the Overview: built, and nothing scanned.
      expect(store.phase, StoragePhase.idle);

      await tester.tap(
        find.descendant(
          of: find.byType(MoonswingSidebar<MonitorPage>),
          matching: find.text('Storage'),
        ),
      );
      await settle(tester);
      expect(store.phase, StoragePhase.done);
      expect(row('app'), findsOneWidget);

      // Let the monitor's own leases go before the test ends.
      await pump(
        tester,
        MonitorView(active: false, store: stats, storage: store),
      );
    });
  });
}
