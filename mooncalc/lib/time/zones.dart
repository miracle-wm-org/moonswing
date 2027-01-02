// The time zones the Time page reads and writes wall clocks in: this
// machine's own, UTC, and the IANA database's places.
//
// The one file here that imports `package:timezone`, and it holds the whole
// database rather than the canonical zones alone: tzdata has merged Amsterdam
// into Brussels and Oslo into Berlin, and the names people look for are the
// ones it merged away.

import 'package:timezone/data/latest_all.dart' show initializeTimeZones;
import 'package:timezone/timezone.dart' as tz;

bool _initialized = false;

void _ensureInitialized() {
  if (_initialized) return;
  initializeTimeZones();
  _initialized = true;
}

/// The regions whose zones are places. What is left out is the database's
/// aliases (`US/Pacific`, `EST5EDT`) and `Etc/`, whose `GMT+5` is five hours
/// *behind*.
const Set<String> _regions = {
  'Africa',
  'America',
  'Antarctica',
  'Arctic',
  'Asia',
  'Atlantic',
  'Australia',
  'Europe',
  'Indian',
  'Pacific',
};

/// How far a zone stands from UTC at some instant, and what it is called then.
typedef ZoneOffset = ({Duration offset, String abbreviation});

/// A zone to read or write a wall clock in.
sealed class TimeZone {
  const TimeZone();

  /// What the picker calls it.
  String get label;

  ZoneOffset at(DateTime instant);

  /// The instant at which this zone's clock shows [wallClock]'s fields. One
  /// that daylight saving skips is moved past the gap, and one it repeats is
  /// one of the two.
  DateTime instantOf(DateTime wallClock);
}

final class LocalZone extends TimeZone {
  const LocalZone();

  @override
  String get label => 'Local time';

  @override
  ZoneOffset at(DateTime instant) {
    final local = instant.toLocal();
    return (offset: local.timeZoneOffset, abbreviation: local.timeZoneName);
  }

  @override
  DateTime instantOf(DateTime wallClock) => DateTime(
    wallClock.year,
    wallClock.month,
    wallClock.day,
    wallClock.hour,
    wallClock.minute,
    wallClock.second,
  ).toUtc();
}

final class UtcZone extends TimeZone {
  const UtcZone();

  @override
  String get label => 'UTC';

  @override
  ZoneOffset at(DateTime instant) =>
      (offset: Duration.zero, abbreviation: 'UTC');

  @override
  DateTime instantOf(DateTime wallClock) => wallClock;
}

final class NamedZone extends TimeZone {
  const NamedZone._(this.name, this._location);

  /// The IANA name, `America/New_York`.
  final String name;
  final tz.Location _location;

  /// `New York — America`: the city first, since it is what is looked for.
  @override
  String get label {
    final parts = name.replaceAll('_', ' ').split('/');
    return '${parts.last} — ${parts.take(parts.length - 1).join(', ')}';
  }

  @override
  ZoneOffset at(DateTime instant) {
    final zone = _location.timeZone(instant.millisecondsSinceEpoch);
    return (
      offset: tz.TZDateTime.from(instant, _location).timeZoneOffset,
      abbreviation: zone.abbreviation,
    );
  }

  @override
  DateTime instantOf(DateTime wallClock) => DateTime.fromMillisecondsSinceEpoch(
    tz.TZDateTime(
      _location,
      wallClock.year,
      wallClock.month,
      wallClock.day,
      wallClock.hour,
      wallClock.minute,
      wallClock.second,
    ).millisecondsSinceEpoch,
    isUtc: true,
  );
}

List<TimeZone>? _zones;

/// Every zone on offer: local, UTC, then the places by city. One list for the
/// process, so a zone chosen is found in it again.
List<TimeZone> timeZones() => _zones ??= _readZones();

List<TimeZone> _readZones() {
  _ensureInitialized();
  final places = [
    for (final MapEntry(key: name, value: location)
        in tz.timeZoneDatabase.locations.entries)
      if (_regions.contains(name.split('/').first)) NamedZone._(name, location),
  ]..sort((a, b) => a.label.compareTo(b.label));
  return [const LocalZone(), const UtcZone(), ...places];
}

/// The place the database calls [name], or null.
NamedZone? namedZone(String name) {
  for (final zone in timeZones()) {
    if (zone is NamedZone && zone.name == name) return zone;
  }
  return null;
}
