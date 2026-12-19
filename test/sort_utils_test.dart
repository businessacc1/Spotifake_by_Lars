import 'package:flutter_test/flutter_test.dart';
import 'package:musify/services/song_name_overrides.dart';
import 'package:musify/utilities/sort_utils.dart';

void main() {
  tearDown(() => songNameOverrides.value = {});

  group('sortSongsByKey', () {
    test('sorts case-insensitively without mutating the input', () {
      final songs = [
        {'ytid': '1', 'title': 'b'},
        {'ytid': '2', 'title': 'A'},
        {'ytid': '3', 'title': 'c'},
      ];

      final sorted = sortSongsByKey(songs, 'title');

      expect(sorted.map((s) => s['ytid']), ['2', '1', '3']);
      expect(songs.map((s) => s['ytid']), ['1', '2', '3']);
    });

    test('is stable for equal keys and tolerates missing keys', () {
      final songs = [
        {'ytid': '1', 'artist': 'x'},
        {'ytid': '2'},
        {'ytid': '3', 'artist': 'X'},
        {'ytid': '4', 'artist': 'x'},
      ];

      final sorted = sortSongsByKey(songs, 'artist');

      expect(sorted.map((s) => s['ytid']), ['2', '1', '3', '4']);
    });

    test('sorts renamed songs by their displayed name', () {
      songNameOverrides.value = {
        '1': {
          'title': 'Aaa',
          'artist': 'Zzz',
          'originalTitle': 'Zebra',
          'originalArtist': 'Alpha',
        },
      };
      final songs = [
        {'ytid': '1', 'title': 'Zebra', 'artist': 'Alpha'},
        {'ytid': '2', 'title': 'Mitte', 'artist': 'Mitte'},
      ];

      expect(
        sortSongsByKey(songs, 'title').map((s) => s['ytid']),
        ['1', '2'],
      );
      expect(
        sortSongsByKey(songs, 'artist').map((s) => s['ytid']),
        ['2', '1'],
      );
    });
  });

  group('sortSongsByDuration', () {
    test('sorts shortest first across stored formats, input intact', () {
      final songs = [
        {'ytid': '1', 'duration': 200},
        {'ytid': '2', 'duration': '1:30'},
        {'ytid': '3', 'duration': '90'},
        {'ytid': '4', 'duration': const Duration(minutes: 5)},
      ];

      final sorted = sortSongsByDuration(songs);

      // 90s tie ('2' before '3') keeps input order.
      expect(sorted.map((s) => s['ytid']), ['2', '3', '1', '4']);
      expect(songs.map((s) => s['ytid']), ['1', '2', '3', '4']);
    });

    test('puts unknown durations last, stable among themselves', () {
      final songs = [
        {'ytid': '1'},
        {'ytid': '2', 'duration': 60},
        {'ytid': '3', 'duration': 0},
        {'ytid': '4', 'duration': 'bogus'},
      ];

      final sorted = sortSongsByDuration(songs);

      expect(sorted.map((s) => s['ytid']), ['2', '1', '3', '4']);
    });
  });

  test('sortSongsByDateAdded handles legacy values and preserves ties', () {
    final songs = [
      {'ytid': 'old', 'dateAdded': '100'},
      {'ytid': 'missing'},
      {'ytid': 'new', 'dateAdded': 200},
      {'ytid': 'tie', 'dateAdded': 200},
    ];

    final sorted = sortSongsByDateAdded(songs);

    expect(sorted.map((s) => s['ytid']), ['new', 'tie', 'old', 'missing']);
    expect(songs.map((s) => s['ytid']), ['old', 'missing', 'new', 'tie']);
  });
}
