// `Quickshell.Services.SystemTray` and `Quickshell.Services.Notifications`,
// answered from the tray host and the notification daemon the shell already
// is. A Quickshell configuration *is* both daemons; here a document is a
// view of the shell's, so the list it draws is the one the shell's own
// modules draw.

import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart' show BuildContext;
import 'package:moonqml/moonqml.dart';
import 'package:moonswing/modules/system_tray.dart' show openTrayItemMenu;
import 'package:moonswing/notification_service.dart';
import 'package:moonswing/popup.dart' show PopupHost;
import 'package:moonswing/qml/qml_service_kit.dart';
import 'package:moonswing/status_notifier_service.dart';

/// Opens something from the module the pointer is on: a document has no
/// place on screen of its own to hang a menu from.
typedef QmlPresent = void Function(
    void Function(PopupHost host, BuildContext context) open);

/// A tray item's pixels as a picture the engine can draw. SNI pixmaps are
/// ARGB in network byte order; the engine wants RGBA.
Future<LoadedImage?> _decodePixmap(TrayIconPixmap pixmap) {
  final src = pixmap.bytes;
  final count = pixmap.width * pixmap.height;
  if (count <= 0 || src.length < count * 4) return Future.value(null);
  final rgba = Uint8List(count * 4);
  for (var i = 0; i < count; i++) {
    final o = i * 4;
    rgba[o] = src[o + 1];
    rgba[o + 1] = src[o + 2];
    rgba[o + 2] = src[o + 3];
    rgba[o + 3] = src[o];
  }
  final done = Completer<LoadedImage?>();
  ui.decodeImageFromPixels(rgba, pixmap.width, pixmap.height,
      ui.PixelFormat.rgba8888, (image) => done.complete(LoadedImage.raster(image)));
  return done.future;
}

class QmlTrayItem extends QmlObject {
  QmlTrayItem(super.engine, this.busName, this._present) {
    for (final name in const [
      'id', 'title', 'tooltipTitle', 'tooltipDescription', 'icon', //
    ]) {
      define(name, '', kind: PropKind.string, readOnly: true);
    }
    define('status', 1, kind: PropKind.integer, readOnly: true);
    define('category', 0, kind: PropKind.integer, readOnly: true);
    define('hasMenu', false, kind: PropKind.boolean, readOnly: true);
    define('onlyMenu', false, kind: PropKind.boolean, readOnly: true);
    define('menu', null, kind: PropKind.object, readOnly: true);
    signal('ready');
    method('activate', (_) {
      final item = _item;
      if (item != null) unawaited(activateTrayItem(item));
      return undefined;
    });
    method('secondaryActivate', (_) {
      final item = _item;
      if (item != null) unawaited(secondaryActivateTrayItem(item));
      return undefined;
    });
    method('scroll', (args) {
      final item = _item;
      if (item != null) {
        unawaited(scrollTrayItem(item, toInt(args.isEmpty ? 0 : args[0]),
            horizontal: args.length > 1 && toBool(args[1])));
      }
      return undefined;
    });
    // (parentWindow, x, y): the menu opens from the module the pointer is
    // on, which is where the item was drawn.
    method('display', (_) {
      final item = _item;
      if (item != null) {
        _present((host, context) =>
            unawaited(openTrayItemMenu(host, context, item, ownerKey: busName)));
      }
      return undefined;
    });
  }

  final String busName;
  final QmlPresent _present;
  TrayItem? _item;
  TrayIconPixmap? _pixmap;

  void read(TrayItem item) {
    _item = item;
    void set(String name, Object? value) => props[name]!.store(value);
    set('id', item.id);
    set('title', item.title);
    set('tooltipTitle', item.tooltip.isEmpty ? item.title : item.tooltip);
    set('status', switch (item.status) {
      'Passive' => 0,
      'NeedsAttention' => 2,
      _ => 1,
    });
    set('hasMenu', item.menuPath != null);
    set('onlyMenu', item.itemIsMenu);
    set('icon', _iconOf(item));
  }

  String _iconOf(TrayItem item) {
    final name = item.iconName;
    if (name.isNotEmpty) {
      return name.startsWith('/') ? name : 'image://icon/$name';
    }
    final pixmap = item.iconPixmap;
    if (pixmap == null) return '';
    final url = 'image://moonswing-tray/$busName/${identityHashCode(pixmap)}';
    if (!identical(pixmap, _pixmap)) {
      _pixmap = pixmap;
      ImageStore.of(engine).put(url, _decodePixmap(pixmap));
    }
    return url;
  }
}

class QmlSystemTray extends QmlObject {
  QmlSystemTray(super.engine, this.store, this._present) {
    items = QmlObjectModel(engine);
    adopt(items);
    define('items', items, kind: PropKind.object, readOnly: true);
    store.addListener(_read);
    _read();
  }

  final TrayStore store;
  final QmlPresent _present;
  late final QmlObjectModel items;
  final KeyedObjects<String, QmlTrayItem> _items = KeyedObjects();

  void _read() {
    engine.batch(() {
      final list = store.items;
      final objects = _items.reconcile(list.map((i) => i.busName),
          (busName) => QmlTrayItem(engine, busName, _present));
      for (var i = 0; i < list.length; i++) {
        objects[i].read(list[i]);
      }
      items.setAll(List<Object?>.of(objects));
    });
  }

  @override
  void onDestroy() {
    store.removeListener(_read);
    _items.clear();
  }
}

// ---------------------------------------------------------------------------
// Notifications
// ---------------------------------------------------------------------------

class QmlNotification extends QmlObject with HostSynced {
  QmlNotification(super.engine, this.store, this.notificationId) {
    define('id', notificationId, kind: PropKind.integer, readOnly: true);
    for (final name in const [
      'appName', 'summary', 'body', 'appIcon', 'image', 'desktopEntry', //
    ]) {
      define(name, '', kind: PropKind.string, readOnly: true);
    }
    define('urgency', 1, kind: PropKind.integer, readOnly: true);
    define('expireTimeout', 0.0, kind: PropKind.real, readOnly: true);
    define('actions', <Object?>[], kind: PropKind.list, readOnly: true);
    define('hints', <String, Object?>{}, readOnly: true);
    define('hasActionIcons', false, kind: PropKind.boolean, readOnly: true);
    define('hasInlineReply', false, kind: PropKind.boolean, readOnly: true);
    define('resident', false, kind: PropKind.boolean, readOnly: true);
    define('transient', false, kind: PropKind.boolean, readOnly: true);
    define('lastGeneration', false, kind: PropKind.boolean, readOnly: true);
    // The shell keeps every notification until it is dismissed, so one is
    // tracked from the start; a document that stops tracking it dismisses it.
    writable('tracked', true, kind: PropKind.boolean, written: (v) {
      if (!toBool(v)) store.dismiss(notificationId);
    });
    closed = signal('closed', const ['reason']);
    method('dismiss', (_) {
      store.dismiss(notificationId);
      return undefined;
    });
    method('expire', (_) {
      store.dismiss(notificationId);
      return undefined;
    });
  }

  final NotificationStore store;
  final int notificationId;
  late final QmlSignal closed;
  String _actionsKey = '';

  void read(NotificationItem item) {
    sync(() {
      void set(String name, Object? value) => props[name]!.store(value);
      set('appName', item.appName);
      set('summary', item.summary);
      set('body', item.body);
      set('desktopEntry', item.desktopEntry);
      set('expireTimeout', item.expireTimeout / 1000);
      final key = item.actions.join('\x00');
      if (key != _actionsKey) {
        _actionsKey = key;
        set('actions', <Object?>[
          for (var i = 0; i + 1 < item.actions.length; i += 2)
            _action(item.actions[i], item.actions[i + 1]),
        ]);
      }
    });
  }

  QmlObject _action(String identifier, String text) {
    final action = QmlObject(engine)
      ..define('identifier', identifier, kind: PropKind.string, readOnly: true)
      ..define('text', text, kind: PropKind.string, readOnly: true);
    action.method('invoke', (_) {
      store.invokeAction(notificationId, identifier);
      return undefined;
    });
    adopt(action);
    return action;
  }
}

/// `NotificationServer`: the notifications the shell is holding, and a
/// signal for each that arrives.
class QmlNotificationServer extends QmlObject {
  QmlNotificationServer(super.engine, this.store) {
    tracked = QmlObjectModel(engine);
    adopt(tracked);
    define('trackedNotifications', tracked, kind: PropKind.object, readOnly: true);
    // What a Quickshell server says it can do. The daemon is the shell's,
    // and what it can do is not a document's to decide.
    for (final name in const [
      'actionsSupported', 'actionIconsSupported', 'bodySupported', //
      'bodyMarkupSupported', 'bodyHyperlinksSupported', 'bodyImagesSupported',
      'imageSupported', 'inlineReplySupported', 'persistenceSupported',
      'keepOnReload',
    ]) {
      define(name, false, kind: PropKind.boolean);
    }
    define('extraHints', <Object?>[], kind: PropKind.list);
    arrived = signal('notification', const ['notification']);
    store.addListener(_read);
  }

  final NotificationStore store;
  late final QmlObjectModel tracked;
  late final QmlSignal arrived;
  final KeyedObjects<int, QmlNotification> _notifications = KeyedObjects();
  Set<int> _known = {};

  @override
  void componentComplete() {
    super.componentComplete();
    // What was already there is tracked, and announced to nobody.
    _read(announce: false);
  }

  void _read({bool announce = true}) {
    if (isDestroyed) return;
    engine.batch(() {
      // Oldest first, as a Quickshell server lists them.
      final list = store.items.reversed.toList();
      final before = _known;
      final gone = [
        for (final n in _notifications.all)
          if (!list.any((i) => i.id == n.notificationId)) n,
      ];
      for (final n in gone) {
        n.closed.emit([2]);
      }
      final objects = _notifications.reconcile(
          list.map((i) => i.id), (id) => QmlNotification(engine, store, id));
      for (var i = 0; i < list.length; i++) {
        objects[i].read(list[i]);
      }
      tracked.setAll(List<Object?>.of(objects));
      _known = {for (final i in list) i.id};
      if (!announce) return;
      for (final n in objects) {
        if (!before.contains(n.notificationId)) arrived.emit([n]);
      }
    });
  }

  @override
  void onDestroy() {
    store.removeListener(_read);
    _notifications.clear();
  }
}

void registerTrayAndNotifications(
  QmlEngine engine, {
  required TrayStore Function() tray,
  required NotificationStore Function() notifications,
  required QmlPresent present,
}) {
  engine.registerTypes('Quickshell.Services.SystemTray', [
    QmlTypeInfo('SystemTray',
        singleton: (e) => QmlSystemTray(e, tray(), present)),
    QmlTypeInfo('SystemTrayItem'),
    QmlTypeInfo('Status',
        enums: const {'Passive': 0, 'Active': 1, 'NeedsAttention': 2}),
    QmlTypeInfo('Category', enums: const {
      'ApplicationStatus': 0, 'Communications': 1, 'SystemServices': 2, //
      'Hardware': 3,
    }),
  ]);
  engine.registerTypes('Quickshell.Services.Notifications', [
    QmlTypeInfo('NotificationServer',
        create: (e) => QmlNotificationServer(e, notifications()),
        isInstance: (v) => v is QmlNotificationServer),
    QmlTypeInfo('Notification', isInstance: (v) => v is QmlNotification),
    QmlTypeInfo('NotificationUrgency',
        enums: const {'Low': 0, 'Normal': 1, 'Critical': 2}),
    QmlTypeInfo('NotificationCloseReason',
        enums: const {'Expired': 1, 'Dismissed': 2, 'CloseRequested': 3}),
  ]);
}
