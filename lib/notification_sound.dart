/// The notification chime: the sounds the shell ships, where a configured one
/// resolves to, and the leased player that plays it.
///
/// Three things here that a change has to keep true.
///
/// - **The shipped sounds are synthesised, not shipped as files.** Nothing in
///   the shell resolves a path relative to the bundle — the same rule that makes
///   `theme/builtin_themes.dart` a map of strings and Tux an SVG constant — so a
///   chime that lived in an `assets:` section would play under `flutter run` and
///   nowhere else. [renderNotificationWav] builds the waveform from
///   [NotificationVoice], which is a handful of numbers, and the result is
///   written into the user's cache directory the first time it is wanted. It is
///   also what makes the set open source in the only sense that matters here:
///   there is no sample from anywhere, only arithmetic anybody can read.
///   `lib/shell_sound.dart` is where that rule, the RIFF writer, the sound-theme
///   search and the player now live, because `lib/capture/capture_sound.dart`
///   needed every one of them for the shutter. What stayed here is what is
///   specific to a chime: the catalogue, the partial series a struck bell has,
///   and the arrival this plays on.
/// - **Silence is about interruption, so the chime is the first thing it takes.**
///   [NotificationStore.silenced] stops the chime exactly as it stops the bell's
///   shake and the floating card, and for the same reason — nothing is lost, the
///   notification is still collected and the overlay still lists it.
/// - **A failure is a visible state.** A sound file that has been moved, or an
///   mpv that will not open it, leaves [NotificationSoundStore.error] set and
///   the overlay's sound row renders it. A chime that silently stopped working is
///   indistinguishable from a quiet day.
///
/// Flutter-free apart from [ChangeNotifier] and, through [ShellSoundPlayer],
/// the media_kit player `lib/background.dart` plays video wallpapers through —
/// so the chime costs the shell no new dependency and no new staged library in
/// the snap.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:moonswing/notification_service.dart';
import 'package:moonswing_core/shell_sound.dart';
import 'package:moonswing_core/notification_voice.dart';
export 'package:moonswing_core/notification_voice.dart';

class NotificationSoundStore extends ChangeNotifier {
  static final NotificationSoundStore instance = NotificationSoundStore._();
  NotificationSoundStore._();

  @visibleForTesting
  factory NotificationSoundStore.forTesting() => NotificationSoundStore._();

  NotificationStore get _notifications => NotificationStore.instance;

  NotificationSoundConfig _config = const NotificationSoundConfig();
  NotificationSoundConfig get config => _config;

  /// The resolved choice, and the spelling it was resolved from — so a config
  /// sweep that did not move this key costs no filesystem walk.
  NotificationSoundChoice? _choice;
  String? _resolvedFrom;

  String? _error;

  /// Why the last attempt to play made no sound, or null.
  ///
  /// Rendered by the overlay's sound row: a chime that has quietly stopped working
  /// looks exactly like a machine nobody is sending notifications to.
  String? get error => _error;

  DateTime? _lastPlayed;

  int _leases = 0;
  int _prevUnread = 0;

  /// [NotificationStore.chimelessArrivals] as it stood at the last change, so
  /// this store reads it as a delta rather than as a total.
  int _prevChimeless = 0;
  bool _listening = false;

  /// The clock [kNotificationSoundInterval] is measured against. Injected so
  /// the rate limit is a unit test rather than a wall-clock wait.
  @visibleForTesting
  DateTime Function() now = DateTime.now;

  /// What actually makes a sound. Injected for the reason
  /// `NotificationStore.daemonStarter` is: the real one opens libmpv, which no
  /// test may depend on being installed.
  @visibleForTesting
  Future<void> Function(String path, double volume) play = _playWithMediaKit;

  /// Materialises a shipped voice and answers with the file's path. Injected so
  /// a test never writes into the user's cache directory.
  @visibleForTesting
  String Function(NotificationVoice voice) materialise = materialiseVoice;

  /// Resolves a spelling. Injected so a test can answer without a filesystem.
  @visibleForTesting
  NotificationSoundChoice Function(String spelling) resolve = _resolve;

  static NotificationSoundChoice _resolve(String spelling) =>
      resolveNotificationSound(
        spelling,
        soundRoots: notificationSoundRoots(),
        exists: (path) => File(path).existsSync(),
      );

  // --- leasing -------------------------------------------------------------

  void acquire() {
    _leases++;
    if (_listening) return;
    _listening = true;
    // Seeded rather than started at zero: a module rebuilt while notifications
    // are already waiting must not chime for the backlog it arrived to find.
    _prevUnread = _notifications.unreadCount;
    _prevChimeless = _notifications.chimelessArrivals;
    _notifications.addListener(_onNotificationsChanged);
  }

  void release() {
    if (_leases > 0) _leases--;
    if (_leases > 0) return;
    if (!_listening) return;
    _listening = false;
    _notifications.removeListener(_onNotificationsChanged);
    _closePlayer();
  }

  @visibleForTesting
  int get leaseCount => _leases;

  /// Whether anything is actually holding the chime open.
  ///
  /// False means no `notifications` module is in any panel, so nothing is
  /// listening for an arrival and no configured sound will play. A real state
  /// rather than an implementation detail: it is the difference between a
  /// chime that is switched off and one that is broken, and the overlay's sound
  /// row says which.
  bool get armed => _listening;

  // --- config --------------------------------------------------------------

  /// Takes the module's options. A no-op when nothing moved, which matters:
  /// `Module.loadAll` runs on every keystroke anywhere in the settings UI.
  ///
  /// The state moves synchronously and the notification does not — see
  /// [_notifyLater]. Both of this store's call sites are inside a build.
  void configure(NotificationSoundConfig config) {
    if (_config == config) return;
    final soundChanged = _config.sound != config.sound;
    _config = config;
    if (soundChanged) {
      _choice = null;
      _resolvedFrom = null;
      // The old reason belonged to the old spelling. Keeping it would leave a
      // corrected path showing the error it was typed to fix.
      _error = null;
    }
    _notifyLater();
  }

  /// What the configured spelling points at, resolved at most once per spelling.
  NotificationSoundChoice get choice {
    if (_choice != null && _resolvedFrom == _config.sound) return _choice!;
    _resolvedFrom = _config.sound;
    return _choice = resolve(_config.sound);
  }

  // --- playing -------------------------------------------------------------

  void _onNotificationsChanged() {
    final unread = _notifications.unreadCount;
    final chimeless = _notifications.chimelessArrivals;
    final arrivals = unread - _prevUnread;
    final chimelessArrivals = chimeless - _prevChimeless;
    _prevUnread = unread;
    _prevChimeless = chimeless;
    if (arrivals <= 0) return;
    // Everything that arrived was something the shell has already made a noise
    // about — a finished timer rings its own alarm — so the chime would be the
    // second sound for one event. See [NotificationStore.chimelessArrivals].
    if (chimelessArrivals >= arrivals) return;
    // Silence is about interruption, and a sound is the most interrupting thing
    // the shell does. The notification is still collected and still counted.
    if (_notifications.silenced) return;
    playNow();
  }

  /// Plays the configured sound, subject to [kNotificationSoundInterval].
  ///
  /// Public because the overlay's sound row previews with it, which is also the
  /// one way a user can tell a misconfigured path from a quiet machine.
  void playNow({bool force = false}) {
    final at = now();
    if (!force) {
      final last = _lastPlayed;
      if (last != null && at.difference(last) < kNotificationSoundInterval) {
        return;
      }
    }

    final target = choice;
    if (target.isSilent) return;
    if (target.missing != null) {
      _setError('No sound file called “${target.missing}” was found. '
          'Name one of the shipped sounds, or give a full path to a file.');
      return;
    }

    _lastPlayed = at;
    final String path;
    try {
      path = target.path ?? _cachedVoicePath(target.voice!);
    } catch (error) {
      _setError('The chime could not be written to the cache directory: '
          '$error');
      return;
    }

    // Fire and forget, and the failure is caught rather than awaited: a chime
    // that takes a moment to open must not hold up the frame the notification
    // itself is being drawn on.
    play(path, _config.volume.clamp(0.0, 1.0)).then(
      (_) => _setError(null),
      onError: (Object error) => _setError('The chime could not be played: '
          '$error'),
    );
  }

  /// The shipped voice's file, worked out at most once per process.
  ///
  /// [materialiseVoice] already skips the synthesis when the file is there, but
  /// it still stats the cache directory; this is the chime's hot path and the
  /// answer cannot change under a running shell.
  final Map<String, String> _voicePaths = {};

  String _cachedVoicePath(NotificationVoice voice) =>
      _voicePaths[voice.slug] ??= materialise(voice);

  void _setError(String? reason) {
    if (_error == reason) return;
    _error = reason;
    _notifyLater();
  }

  /// Notifies once the frame in flight is over.
  ///
  /// Every writer here can be reached from inside a build: [configure] is
  /// called from the notifications module's `initState` and `didUpdateWidget`,
  /// which both run during one, and the overlay's sound row listens to this store
  /// from a *different* FlutterView — so a synchronous `notifyListeners` would
  /// be a `markNeedsBuild` on an element already being built, which is an
  /// assertion rather than a stale frame. The same rule the leases state as
  /// "`acquire()` must not notify synchronously".
  ///
  /// A microtask rather than a post-frame callback, because this file is
  /// deliberately free of the widget layer.
  void _notifyLater() {
    if (_notifyQueued) return;
    _notifyQueued = true;
    scheduleMicrotask(() {
      _notifyQueued = false;
      if (_disposed) return;
      notifyListeners();
    });
  }

  bool _notifyQueued = false;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// Puts the store back to what a fresh process has. For tests, which share
  /// this singleton across cases.
  @visibleForTesting
  void resetForTesting() {
    _leases = 0;
    if (_listening) {
      _listening = false;
      _notifications.removeListener(_onNotificationsChanged);
    }
    _config = const NotificationSoundConfig();
    _choice = null;
    _resolvedFrom = null;
    _error = null;
    _lastPlayed = null;
    _prevUnread = 0;
    _prevChimeless = 0;
    _voicePaths.clear();
    _notifyQueued = false;
    now = DateTime.now;
    play = _playWithMediaKit;
    materialise = materialiseVoice;
    resolve = _resolve;
  }
}

/// Renders [voice] into the cache directory if it is not already there, and
/// answers with its path.
///
/// Re-rendered when the file's length does not match what this build produces,
/// so a voice whose numbers were tuned in a later release reaches an install
/// that has already run — the same rule `ThemeStore` re-seeds shipped palettes
/// under.
String materialiseVoice(
  NotificationVoice voice, {
  Map<String, String>? environment,
}) =>
    materialiseSound(
      '${voice.slug}.wav',
      expectedLength: notificationWavByteLength(voice),
      bytes: () => renderNotificationWav(voice),
      environment: environment,
    );

/// The one media_kit player the chime uses.
///
/// One for the process, kept between chimes: opening a player costs an mpv
/// initialisation, and a store that built one per notification would spend it
/// every time. It is closed with the last lease. The shutter keeps its own —
/// see [ShellSoundPlayer] for why the two are not one.
final ShellSoundPlayer _player = ShellSoundPlayer();

Future<void> _playWithMediaKit(String path, double volume) =>
    _player.play(path, volume);

void _closePlayer() => _player.close();
