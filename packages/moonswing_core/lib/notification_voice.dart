// The notification chime's catalogue and arithmetic: the shipped voices, the
// renderer, how a `sound` value resolves, and `NotificationSoundConfig`. Pure,
// so Settings can offer and describe the voices without the daemon; the store
// that plays one as a notification arrives is `notification_sound.dart`.

import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'package:moonswing_core/shell_sound.dart';
/// `expandHome` was declared here before `lib/shell_sound.dart` existed, and a
/// caller that reaches for it through this file is not wrong about where the
/// shell's sound rules live.
export 'package:moonswing_core/shell_sound.dart' show expandHome;

/// The `sound` value a fresh config has.
const String kDefaultNotificationSound = 'chime';

/// The spellings that mean "play nothing". Shared with every other sound the
/// shell plays — see [kShellSoundOff].
const Set<String> kNotificationSoundOff = kShellSoundOff;

/// How loud a chime is when the config says nothing.
const double kDefaultNotificationSoundVolume = 0.7;

/// The sample rate every shipped sound is rendered at.
const int kNotificationSoundSampleRate = kShellSoundSampleRate;

/// The shortest gap between two chimes.
///
/// An application that posts a dozen notifications in a burst — a mail client
/// catching up after a suspend is the reported case — would otherwise play a
/// dozen overlapping copies of the same sound, which is a noise rather than a
/// chime. The first one plays and the rest of the burst is swallowed; the count
/// on the bell is what says how many there were.
const Duration kNotificationSoundInterval = Duration(milliseconds: 400);

// ---------------------------------------------------------------------------
// The shipped sounds
// ---------------------------------------------------------------------------

/// One partial of a struck tone: where it sits above the fundamental, how loud
/// it starts, and how much faster than the fundamental it dies away.
///
/// A struck bar or bell is not harmonic — its partials sit at inharmonic ratios
/// and the high ones fade first, which is the whole difference between a chime
/// and a beep. [decay] below 1 is what does that fading.
@immutable
class NotificationPartial {
  const NotificationPartial(this.ratio, this.gain, this.decay);

  /// Frequency multiplier on the strike's fundamental.
  final double ratio;

  /// Amplitude relative to the fundamental's.
  final double gain;

  /// Multiplier on the strike's decay time.
  final double decay;
}

/// One struck tone in a voice: when it is hit, what note, and how long it rings.
@immutable
class NotificationStrike {
  const NotificationStrike({
    required this.at,
    required this.frequency,
    required this.decay,
    this.gain = 1.0,
  });

  /// Seconds from the start of the sound.
  final double at;

  /// The fundamental, in hertz.
  final double frequency;

  /// Seconds for the fundamental to fall to silence.
  final double decay;

  /// Amplitude relative to the loudest strike in the voice.
  final double gain;
}

/// One shipped sound, as the numbers it is rendered from.
@immutable
class NotificationVoice {
  const NotificationVoice({
    required this.slug,
    required this.label,
    required this.description,
    required this.strikes,
    required this.partials,
  });

  /// What `sound` is set to in `config.toml`.
  final String slug;

  /// What the settings row calls it.
  final String label;

  /// One line on what it sounds like, for the settings row's hint.
  final String description;

  final List<NotificationStrike> strikes;
  final List<NotificationPartial> partials;

  /// How long the rendered file runs for, plus the tail
  /// [renderNotificationWav] fades out over.
  double get duration {
    var end = 0.0;
    for (final strike in strikes) {
      for (final partial in partials) {
        final ring = strike.at + strike.decay * partial.decay;
        if (ring > end) end = ring;
      }
    }
    return end;
  }
}

/// A bell's partials: inharmonic, and the higher the shorter.
const List<NotificationPartial> _bellPartials = [
  NotificationPartial(1.0, 1.0, 1.0),
  NotificationPartial(2.0, 0.34, 0.62),
  NotificationPartial(2.99, 0.18, 0.44),
  NotificationPartial(4.21, 0.09, 0.3),
];

/// A glass rod's: two partials, the second almost inaudible, which is what
/// makes it read as a clean tone rather than as a bell.
const List<NotificationPartial> _glassPartials = [
  NotificationPartial(1.0, 1.0, 1.0),
  NotificationPartial(2.0, 0.14, 0.5),
  NotificationPartial(5.43, 0.05, 0.18),
];

/// The sounds the shell ships, in the order the settings row lists them.
///
/// Five voices rather than one because "a notification arrived" is the shell's
/// most repeated sentence and the user is the only one who knows how loud a
/// room they are in: [_chime] is the default, [_ping] is for somebody who wants
/// to be told without being addressed, and [_bell] is for somebody who does not
/// want to miss it.
const List<NotificationVoice> kNotificationVoices = [
  _chime,
  _ping,
  _glass,
  _bell,
  _knock,
];

/// The default: a rising two-note figure, A5 up to D6. Two notes rather than one
/// because a single tone at this length is a beep, and the interval is what a
/// user hears as a phrase rather than as an alert.
const NotificationVoice _chime = NotificationVoice(
  slug: 'chime',
  label: 'Chime',
  description: 'A rising two-note figure. The default.',
  partials: _bellPartials,
  strikes: [
    NotificationStrike(at: 0.0, frequency: 880.0, decay: 0.75),
    NotificationStrike(at: 0.11, frequency: 1174.66, decay: 0.95, gain: 0.9),
  ],
);

/// One short, high tone. The quietest thing in the set that is still a sound.
const NotificationVoice _ping = NotificationVoice(
  slug: 'ping',
  label: 'Ping',
  description: 'One short, high tone.',
  partials: _glassPartials,
  strikes: [
    NotificationStrike(at: 0.0, frequency: 1567.98, decay: 0.34),
  ],
);

/// Three notes up a major triad — C6, E6, G6 — struck close together, so they
/// read as one gesture rather than as three arrivals.
const NotificationVoice _glass = NotificationVoice(
  slug: 'glass',
  label: 'Glass',
  description: 'Three bright notes up a chord.',
  partials: _glassPartials,
  strikes: [
    NotificationStrike(at: 0.0, frequency: 1046.5, decay: 0.5),
    NotificationStrike(at: 0.07, frequency: 1318.51, decay: 0.55, gain: 0.92),
    NotificationStrike(at: 0.14, frequency: 1567.98, decay: 0.7, gain: 0.84),
  ],
);

/// A single low strike left to ring. The one voice in the set that is hard to
/// miss, which is the point of it.
const NotificationVoice _bell = NotificationVoice(
  slug: 'bell',
  label: 'Bell',
  description: 'One low strike, left to ring.',
  partials: _bellPartials,
  strikes: [
    NotificationStrike(at: 0.0, frequency: 587.33, decay: 1.6),
  ],
);

/// Two dull taps. No pitch anybody would name, so it carries across a room
/// without sounding like a musical instrument going off beside the user.
const NotificationVoice _knock = NotificationVoice(
  slug: 'knock',
  label: 'Knock',
  description: 'Two dull taps, with no tune to them.',
  partials: [
    NotificationPartial(1.0, 1.0, 1.0),
    NotificationPartial(1.61, 0.7, 0.55),
    NotificationPartial(2.73, 0.4, 0.3),
    NotificationPartial(3.94, 0.22, 0.16),
  ],
  strikes: [
    NotificationStrike(at: 0.0, frequency: 174.61, decay: 0.2),
    NotificationStrike(at: 0.13, frequency: 164.81, decay: 0.26, gain: 0.85),
  ],
);

/// The placeholder the settings row shows, built from the catalogue so a voice
/// added above cannot go unmentioned in the one place a user would look.
final String kNotificationSoundHint =
    '${kNotificationVoices.map((v) => v.slug).join(', ')}, none, or a path';

/// The shipped voice called [slug], or null.
NotificationVoice? notificationVoice(String slug) {
  final wanted = slug.trim().toLowerCase();
  for (final voice in kNotificationVoices) {
    if (voice.slug == wanted) return voice;
  }
  return null;
}

// ---------------------------------------------------------------------------
// Rendering
// ---------------------------------------------------------------------------

/// How long the attack ramp is. See [kShellSoundAttackSeconds] for why there is
/// one at all.
const double _kAttackSeconds = kShellSoundAttackSeconds;

/// How many frames [renderNotificationWav] will produce for [voice].
int _frames(NotificationVoice voice, int sampleRate) => math.max(
    1, ((voice.duration + kShellSoundReleaseSeconds) * sampleRate).ceil());

/// How many bytes [renderNotificationWav] will produce for [voice].
///
/// Arithmetic rather than a render, which is the whole point of it:
/// [materialiseVoice] compares this against what is on disk, and a check that
/// had to render the file first would spend the synthesis it exists to skip on
/// every chime for the life of the install.
int notificationWavByteLength(
  NotificationVoice voice, {
  int sampleRate = kNotificationSoundSampleRate,
}) =>
    wavByteLength(_frames(voice, sampleRate));

/// Renders [voice] as a 16-bit mono RIFF WAV.
///
/// Pure: the same voice renders the same bytes on any machine, which is what
/// lets `test/notification_sound_test.dart` pin the header and the envelope
/// without a sound card.
Uint8List renderNotificationWav(
  NotificationVoice voice, {
  int sampleRate = kNotificationSoundSampleRate,
}) {
  final frames = _frames(voice, sampleRate);
  final samples = Float64List(frames);

  for (var i = 0; i < frames; i++) {
    final t = i / sampleRate;
    var value = 0.0;
    for (final strike in voice.strikes) {
      final since = t - strike.at;
      if (since < 0) continue;
      // The attack is shared by every partial of one strike, so a strike is one
      // event rather than four that happen to start together.
      final attack =
          since < _kAttackSeconds ? since / _kAttackSeconds : 1.0;
      for (final partial in voice.partials) {
        final life = strike.decay * partial.decay;
        if (since > life) continue;
        // Exponential, and reaching -60dB exactly at `life`: a linear ramp on a
        // ringing tone reads as somebody turning a knob down.
        final envelope = math.exp(-6.907755 * since / life);
        value += math.sin(2 * math.pi * strike.frequency * partial.ratio * t) *
            partial.gain *
            envelope *
            attack *
            strike.gain;
      }
    }
    samples[i] = value;
  }

  return encodeWav16(samples, sampleRate: sampleRate);
}

// ---------------------------------------------------------------------------
// Resolving what the config asked for
// ---------------------------------------------------------------------------

/// Where a `sound` value points.
///
/// Four outcomes, and the fourth is why this is a class rather than a nullable
/// path: a name that resolves to nothing is not silence. The user asked for a
/// sound and did not get one, and [missing] is what the panel says so with.
@immutable
class NotificationSoundChoice {
  const NotificationSoundChoice.silent()
      : voice = null,
        path = null,
        missing = null;

  const NotificationSoundChoice.shipped(NotificationVoice this.voice)
      : path = null,
        missing = null;

  const NotificationSoundChoice.file(String this.path)
      : voice = null,
        missing = null;

  const NotificationSoundChoice.missing(String this.missing)
      : voice = null,
        path = null;

  /// The shipped voice to render, when the config named one.
  final NotificationVoice? voice;

  /// A file on disk that exists.
  final String? path;

  /// What was asked for, when nothing on disk matched it.
  final String? missing;

  /// Whether this choice plays nothing *on purpose*.
  bool get isSilent => voice == null && path == null && missing == null;

  /// What the settings and panel rows call it.
  String get label => voice?.label ?? path ?? missing ?? 'None';
}

/// Resolves the `sound` key's [spelling] against the filesystem.
///
/// The order is the order of decreasing certainty about what the user meant: an
/// off switch, then a shipped voice, then a path they spelled out, then a bare
/// name looked for in the sound themes — so a user who installs a theme
/// containing a `chime` cannot have the shipped one taken away from them by it.
/// The last two of those are [resolveSoundFile], because they are the same two
/// for every sound the shell plays; [exists] is injected through it for the
/// reason `NotificationStore.daemonStarter` is.
NotificationSoundChoice resolveNotificationSound(
  String spelling, {
  required List<String> soundRoots,
  required bool Function(String path) exists,
  String? home,
}) {
  final wanted = spelling.trim();
  if (isSoundOff(wanted)) return const NotificationSoundChoice.silent();

  final shipped = notificationVoice(wanted);
  if (shipped != null) return NotificationSoundChoice.shipped(shipped);

  final file = resolveSoundFile(
    wanted,
    soundRoots: soundRoots,
    exists: exists,
    home: home,
  );
  return file == null
      ? NotificationSoundChoice.missing(wanted)
      : NotificationSoundChoice.file(file);
}

/// Where a bare sound name is looked for, in search order. [shellSoundRoots]
/// under the chime's own name, which is what `config.toml`'s reader documents.
List<String> notificationSoundRoots({Map<String, String>? environment}) =>
    shellSoundRoots(environment: environment);

/// Where the shipped sounds are written so something can open them.
String notificationSoundCacheDirectory({Map<String, String>? environment}) =>
    shellSoundCacheDirectory(environment: environment);

// ---------------------------------------------------------------------------
// The config the module pushes down
// ---------------------------------------------------------------------------

/// What `[modules.notifications]` says about the chime.
@immutable
class NotificationSoundConfig {
  const NotificationSoundConfig({
    this.sound = kDefaultNotificationSound,
    this.volume = kDefaultNotificationSoundVolume,
  });

  /// A shipped voice's slug, a path, a sound-theme name, or one of
  /// [kNotificationSoundOff].
  final String sound;

  /// 0 to 1.
  final double volume;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NotificationSoundConfig &&
          other.sound == sound &&
          other.volume == volume;

  @override
  int get hashCode => Object.hash(sound, volume);
}

// ---------------------------------------------------------------------------
// The player
// ---------------------------------------------------------------------------

/// Plays the chime when a notification arrives.
///
/// Leased, like every other shared worker in the shell and for the same reason:
/// one FlutterView per panel per monitor means a store owned by a widget is
/// owned N times, and two bars would be two chimes played a frame apart. The
/// lease is held by the **notifications module**, so the chime exists exactly
/// when the bell does — a user with no `notifications` module in any panel has
/// asked for no notification furniture at all, and `[modules.notifications]` is
/// where the key that configures this lives.
///
/// Nothing here is created until a lease is taken and the player is disposed
/// with the last release, so a shell with the module switched off never opens
/// mpv.
