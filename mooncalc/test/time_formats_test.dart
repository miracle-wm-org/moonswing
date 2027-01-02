// Times read, written, and moved between formats and zones.

import 'package:flutter_test/flutter_test.dart';

import 'package:mooncalc/time/time_formats.dart';
import 'package:mooncalc/time/zones.dart';

const _utc = UtcZone();

Instant? read(String text, {TimeFormat? format, TimeZone zone = _utc}) =>
    parseTime(text, format: format, zone: zone)?.instant;

void main() {
  test('one instant in every format, by reference values', () {
    final instant = read('2023-11-14T22:13:20Z')!;
    expect(
      {
        for (final format in TimeFormat.values)
          format: formatTime(instant, format, zone: _utc),
      },
      {
        TimeFormat.dateTime: '2023-11-14 22:13:20',
        TimeFormat.unixSeconds: '1700000000',
        TimeFormat.unixMillis: '1700000000000',
        TimeFormat.unixMicros: '1700000000000000',
        TimeFormat.unixNanos: '1700000000000000000',
        TimeFormat.julianDate: '2460263.425925926',
        TimeFormat.modifiedJulianDate: '60262.925925926',
        TimeFormat.fileTime: '133444736000000000',
        TimeFormat.dotNetTicks: '638355968000000000',
        TimeFormat.ntpSeconds: '3908988800',
        TimeFormat.appleSeconds: '721692800',
      },
    );
    expect(
      formatTime(read('2000-01-01T12:00Z')!, TimeFormat.julianDate),
      '2451545',
    );
  });

  test('every format reads back what it wrote, to the nanosecond', () {
    for (final text in [
      '2027-01-02 15:04:05.123456789',
      '1969-12-31 23:59:59.999999999',
      '0001-01-01 00:00:00',
      '9999-12-31 23:59:59.999999999',
    ]) {
      final instant = read(text)!;
      for (final format in TimeFormat.values) {
        final back = read(
          formatTime(instant, format, zone: _utc),
          format: format,
        );
        if (format == TimeFormat.julianDate ||
            format == TimeFormat.modifiedJulianDate) {
          // Billionths of a day; the very last of 9999 rounds out of range.
          if (back == null) continue;
          expect(
            (back.nanos - instant.nanos).abs() <= BigInt.from(43200),
            isTrue,
            reason: '$format of $text',
          );
        } else {
          expect(back, instant, reason: '$format of $text');
        }
      }
    }
  });

  test('a bare number is Unix time in the unit its size says', () {
    TimeFormat? guess(String text) => parseTime(text)?.format;
    expect(guess('0'), TimeFormat.unixSeconds);
    expect(guess('-86400'), TimeFormat.unixSeconds);
    expect(guess('1,700,000,000.5'), TimeFormat.unixSeconds);
    expect(guess('1700000000000'), TimeFormat.unixMillis);
    expect(guess('1700000000000000'), TimeFormat.unixMicros);
    expect(guess('1700000000000000000'), TimeFormat.unixNanos);
    expect(guess('2027-01-02'), TimeFormat.dateTime);
  });

  test('dates as people and programs write them', () {
    final instant = read('1798902245');
    for (final text in [
      '2027-01-02T15:04:05Z',
      '2027-01-02 15:04:05 UTC',
      '2027-1-2 15:04:05',
      '2027-01-02T16:04:05+01:00',
      '2027-01-02T09:34:05-0530',
      'Sat, 02 Jan 2027 15:04:05 GMT',
      '2 jan 2027 16:04:05 +0100',
    ]) {
      expect(read(text), instant, reason: text);
    }
  });

  test('what is no time is null', () {
    for (final text in [
      '',
      'tomorrow',
      '2027-02-29',
      '2027-13-01',
      '2027-01-02 24:00',
      '2027-01-02 12:60',
      '2027-01-02T12:00+25:00',
      '12 Foo 2027 10:00',
      '9' * 64,
      '1' * 5000,
      '0000-01-01',
    ]) {
      expect(read(text), isNull, reason: text);
    }
    // A count in the wrong unit: some fifty thousand years off.
    expect(read('1700000000000', format: TimeFormat.unixSeconds), isNull);
    expect(read('2027-01-02', format: TimeFormat.unixSeconds), isNull);
  });

  test('a wall clock is read and written in its zone, summer and winter', () {
    final newYork = namedZone('America/New_York')!;
    final amsterdam = namedZone('Europe/Amsterdam')!;
    final winter = read('2027-01-02 09:00', zone: newYork)!;
    final summer = read('2027-07-02 09:00', zone: newYork)!;
    expect(formatIso(winter, _utc), '2027-01-02T14:00:00Z');
    expect(formatIso(summer, _utc), '2027-07-02T13:00:00Z');
    expect(formatIso(winter, amsterdam), '2027-01-02T15:00:00+01:00');
    expect(
      formatReadable(summer, amsterdam),
      'Fri 2 Jul 2027, 15:00:00 CEST (+02:00)',
    );
    expect(formatRfc2822(winter, newYork), 'Sat, 02 Jan 2027 09:00:00 -0500');
    // An offset of its own outranks the zone.
    expect(read('2027-01-02T14:00Z', zone: newYork), winter);
  });

  test('this machine\'s zone is the one DateTime keeps', () {
    expect(
      read('2027-07-02 09:30:15', zone: const LocalZone()),
      Instant.of(DateTime(2027, 7, 2, 9, 30, 15)),
    );
  });

  test('ISO weeks belong to the year of their Thursday', () {
    expect(formatIsoWeek(read('2027-01-02')!, _utc), '2026-W53-6');
    expect(formatIsoWeek(read('2027-01-04')!, _utc), '2027-W01-1');
    expect(formatIsoWeek(read('2024-12-30')!, _utc), '2025-W01-1');
    expect(dayOfYear(DateTime.utc(2028, 12, 31)), 366);
  });

  test('the zones on offer: local, UTC, then places, none twice', () {
    final zones = timeZones();
    expect(zones.take(2).map((z) => z.label), ['Local time', 'UTC']);
    final labels = zones.map((z) => z.label).toList();
    expect(labels.toSet(), hasLength(labels.length));
    expect(namedZone('Asia/Tokyo'), isNotNull);
    expect(namedZone('Etc/GMT+5'), isNull);
  });
}
