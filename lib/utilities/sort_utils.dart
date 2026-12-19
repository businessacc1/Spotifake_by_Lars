/*
 *     Copyright (C) 2026 Valeri Gokadze
 *
 *     Musify is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 *
 *     Musify is distributed in the hope that it will be useful,
 *     but WITHOUT ANY WARRANTY; without even the implied warranty of
 *     MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *     GNU General Public License for more details.
 *
 *     You should have received a copy of the GNU General Public License
 *     along with this program.  If not, see <https://www.gnu.org/licenses/>.
 *
 *
 *     For more information about Musify, including how to contribute,
 *     please visit: https://github.com/gokadzev/Musify
 */

import 'package:musify/services/song_name_overrides.dart';
import 'package:musify/utilities/media_duration.dart';

/// Returns a new list sorted by [sortKey] (case-insensitive).
/// Stable: ties keep their input order (List.sort alone is not stable).
/// Title/artist sort by the user-chosen (displayed) name of a renamed
/// song, not by the original name a stored copy may still carry.
List<dynamic> sortSongsByKey(List<dynamic> songs, String sortKey) {
  String keyOf(dynamic song) {
    if (song is! Map) return '';
    final stored = (song[sortKey] ?? '').toString();
    final displayed = switch (sortKey) {
      'title' => displaySongTitle(song['ytid'], stored),
      'artist' => displaySongArtist(song['ytid'], stored),
      _ => stored,
    };
    return displayed.toLowerCase();
  }

  final indexed =
      [for (var i = 0; i < songs.length; i++) (index: i, key: keyOf(songs[i]))]
        ..sort((a, b) {
          final byKey = a.key.compareTo(b.key);
          return byKey != 0 ? byKey : a.index.compareTo(b.index);
        });
  return [for (final entry in indexed) songs[entry.index]];
}

/// Returns a new list sorted by duration, shortest first.
///
/// Reads the song map's `duration` in every format the app stores
/// (seconds as number/string, `m:ss`, [Duration]) via [readMediaDuration].
/// Songs without a known duration go last; ties keep their input order.
List<dynamic> sortSongsByDuration(List<dynamic> songs) {
  Duration? durationOf(dynamic song) =>
      readMediaDuration(song is Map ? song['duration'] : null);

  final indexed =
      [
        for (var i = 0; i < songs.length; i++)
          (index: i, duration: durationOf(songs[i])),
      ]..sort((a, b) {
        final aDuration = a.duration;
        final bDuration = b.duration;
        if (aDuration == null || bDuration == null) {
          // Unknown durations last, stable among themselves.
          if (aDuration == bDuration) return a.index.compareTo(b.index);
          return aDuration == null ? 1 : -1;
        }
        final byDuration = aDuration.compareTo(bDuration);
        return byDuration != 0 ? byDuration : a.index.compareTo(b.index);
      });
  return [for (final entry in indexed) songs[entry.index]];
}

/// Returns a new list ordered by newest [dateKey], preserving ties.
List<dynamic> sortSongsByDateAdded(
  List<dynamic> songs, {
  String dateKey = 'dateAdded',
}) {
  int dateOf(dynamic song) {
    final value = song is Map ? song[dateKey] : null;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  final indexed =
      [
        for (var i = 0; i < songs.length; i++)
          (index: i, date: dateOf(songs[i])),
      ]..sort((a, b) {
        final byDate = b.date.compareTo(a.date);
        return byDate != 0 ? byDate : a.index.compareTo(b.index);
      });
  return [for (final entry in indexed) songs[entry.index]];
}
