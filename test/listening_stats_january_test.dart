import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/services/song_name_overrides.dart';
import 'package:musify/utilities/listening_stats_utils.dart';

Map<String, dynamic> monthWith(int totalSeconds, String ytid) => {
  'totalSeconds': totalSeconds,
  'songs': {
    ytid: {
      'ytid': ytid,
      'title': 'Song $ytid',
      'artist': 'Artist $ytid',
      'playCount': 3,
      'seconds': totalSeconds,
      'lastPlayed': '2026-06-01T00:00:00.000',
    },
  },
};

void main() {
  group('January stats', () {
    final stats = <String, dynamic>{
      'schemaVersion': wrappedListeningStatsSchemaVersion,
      'year': 2027,
      'currentMonthKey': '2027-01',
      'currentMonth': monthWith(600, 'jan-song'),
      'history': {
        '2026-01': monthWith(1200, 'old-jan'),
        '2026-12': monthWith(1800, 'dec-song'),
      },
    };
    final january = DateTime(2027, 1, 15);

    test('recap year is the previous year, calendar year is new', () {
      expect(listeningStatsAnnualYear(january), 2026);
      final recapMonths = annualListeningMonthsFromStats(stats, january);
      expect(recapMonths.keys, containsAll(['2026-01', '2026-12']));
      expect(recapMonths.keys, isNot(contains('2027-01')));
    });

    test('current-year months already count January listening', () {
      final months = listeningMonthsForYear(stats, january, 2027);
      expect(months.keys, ['2027-01']);
      final songs = annualListeningSongsFromMonths(months);
      expect(songs.single['ytid'], 'jan-song');
    });

    test('February keeps the last 12 months for the spline', () {
      final normalized = normalizeListeningStats(stats, DateTime(2027, 2, 1));
      final history = normalized['history'] as Map;
      // Jan 2027 became history, Dec 2026 stays for the 12-month
      // spline, Jan 2026 (13 months back) is pruned.
      expect(history.keys, containsAll(['2026-12', '2027-01']));
      expect(history.keys, isNot(contains('2026-01')));
    });
  });

  group('stats store the original name', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('stats_original_name');
      Hive.init(dir.path);
      await Hive.openBox('settings');
      await Hive.openBox('user');
      wrappedEnabled.value = true;
      songNameOverrides.value = {
        'abc': {
          'title': 'Mein Name',
          'artist': 'Mein Artist',
          'originalTitle': 'Original',
          'originalArtist': 'Original Artist',
        },
      };
    });

    tearDown(() async {
      songNameOverrides.value = {};
      await Hive.close();
      await dir.delete(recursive: true);
    });

    test('recording a renamed song stores the original', () {
      final service = ListeningStatsService(now: () => DateTime(2026, 12, 19));
      service.recordListening(
        {'ytid': 'abc', 'title': 'Mein Name', 'artist': 'Mein Artist'},
        const Duration(seconds: 120),
        incrementPlayCount: true,
      );
      final top = service.monthTopSongs('2026-12');
      expect(top.single['title'], 'Original');
      expect(top.single['artist'], 'Original Artist');
      // Display layer still shows the chosen name.
      expect(displaySongTitle('abc', top.single['title'] as String), 'Mein Name');
    });

    test('normalizeStoredSongName fixes entries stored renamed', () async {
      final service = ListeningStatsService(now: () => DateTime(2026, 12, 19));
      songNameOverrides.value = {};
      service.recordListening(
        {'ytid': 'abc', 'title': 'Mein Name', 'artist': 'Mein Artist'},
        const Duration(seconds: 120),
        incrementPlayCount: true,
      );
      await service.normalizeStoredSongName(
        'abc',
        originalTitle: 'Original',
        originalArtist: 'Original Artist',
      );
      final top = service.monthTopSongs('2026-12');
      expect(top.single['title'], 'Original');
      expect(top.single['artist'], 'Original Artist');
    });
  });
}
