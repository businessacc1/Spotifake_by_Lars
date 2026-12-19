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

/// Filters by title/artist. A renamed song matches both its
/// user-chosen (displayed) name and its original name, whichever the
/// stored copy carries.
List<dynamic> filterSongsByQuery(List<dynamic> songsList, String searchQuery) {
  final q = searchQuery.trim().toLowerCase();
  if (q.isEmpty) return songsList;

  return songsList.where((s) {
    if (s is! Map) return false;
    final ytid = s['ytid'];
    final storedTitle = (s['title'] ?? '').toString();
    final storedArtist = (s['artist'] ?? '').toString();
    final candidates = [
      displaySongTitle(ytid, storedTitle),
      originalSongTitle(ytid, storedTitle),
      displaySongArtist(ytid, storedArtist),
      originalSongArtist(ytid, storedArtist),
    ];
    return candidates.any((name) => name.toLowerCase().contains(q));
  }).toList();
}
