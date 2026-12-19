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

import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive_ce.dart';

/// User-chosen song names, keyed by song id (`ytid`, incl. `local:` ids).
///
/// This is the display layer for renaming: a song can be renamed from any
/// song menu (search, home, library, queue, player, ...), not only inside
/// liked songs or a custom playlist, and every surface that shows the song
/// reads the name through [displaySongTitle]/[displaySongArtist] while
/// listening to [songNameOverrides]. The original name is kept next to the
/// chosen one so it can be restored at any time.
///
/// Stored in the `user` Hive box under `songNameOverrides` as
/// `{ytid: {title, artist, originalTitle, originalArtist}}`.
/// renameSongEverywhere in common_services.dart additionally propagates
/// the name into the persisted song lists (liked, recents, offline,
/// custom playlists, local files) so filtering/sorting there matches.
final songNameOverrides = ValueNotifier<Map<String, Map<String, String>>>(
  _loadSongNameOverrides(),
);

Map<String, Map<String, String>> _loadSongNameOverrides() {
  try {
    final raw = Hive.box('user').get('songNameOverrides');
    if (raw is! Map) return {};
    return {
      for (final entry in raw.entries)
        if (entry.key != null && entry.value is Map)
          entry.key.toString(): {
            for (final field in (entry.value as Map).entries)
              field.key.toString(): field.value?.toString() ?? '',
          },
    };
  } catch (_) {
    // Box not open yet (e.g. in tests): start empty, reload later.
    return {};
  }
}

/// Re-reads the overrides from storage, e.g. after a backup restore.
void reloadSongNameOverridesFromStorage() {
  songNameOverrides.value = _loadSongNameOverrides();
}

Map<String, String>? songNameOverrideFor(Object? ytid) {
  final id = ytid?.toString() ?? '';
  if (id.isEmpty) return null;
  return songNameOverrides.value[id];
}

bool hasSongNameOverride(Object? ytid) => songNameOverrideFor(ytid) != null;

/// Title to show for a song: the user-chosen name if renamed, else [fallback].
String displaySongTitle(Object? ytid, String fallback) {
  final title = songNameOverrideFor(ytid)?['title']?.trim() ?? '';
  return title.isEmpty ? fallback : title;
}

/// Artist to show for a song: the user-chosen name if renamed, else [fallback].
String displaySongArtist(Object? ytid, String fallback) {
  final artist = songNameOverrideFor(ytid)?['artist']?.trim() ?? '';
  return artist.isEmpty ? fallback : artist;
}

/// Original title of a renamed song, else [fallback]. Lyrics lookup and
/// listening-stats storage must use this, never the user-chosen name:
/// providers do not know the chosen name, and stats stored under it
/// would keep showing it after the name is restored.
String originalSongTitle(Object? ytid, String fallback) {
  final title = songNameOverrideFor(ytid)?['originalTitle']?.trim() ?? '';
  return title.isEmpty ? fallback : title;
}

/// Original artist of a renamed song, else [fallback].
String originalSongArtist(Object? ytid, String fallback) {
  final artist = songNameOverrideFor(ytid)?['originalArtist']?.trim() ?? '';
  return artist.isEmpty ? fallback : artist;
}

/// Writes the original name into a song map (in place), if renamed.
/// Used before a song is stored (stats, downloads) so the persisted
/// copy stays the original and the display layer applies the override.
void applyOriginalSongName(Map song) {
  if (!hasSongNameOverride(song['ytid'])) return;
  song['title'] = originalSongTitle(
    song['ytid'],
    song['title']?.toString() ?? '',
  );
  song['artist'] = originalSongArtist(
    song['ytid'],
    song['artist']?.toString() ?? '',
  );
}

/// Writes the user-chosen name into a song map (in place), if one exists.
/// Used when a song is stored somewhere new (liked, playlist, offline) so
/// the persisted copy carries the chosen name, not the original.
void applySongNameOverride(Map song) {
  final override = songNameOverrideFor(song['ytid']);
  if (override == null) return;
  final title = override['title']?.trim() ?? '';
  final artist = override['artist']?.trim() ?? '';
  if (title.isNotEmpty) song['title'] = title;
  if (artist.isNotEmpty) song['artist'] = artist;
}

/// Stores [title]/[artist] as the chosen name for [ytid].
///
/// The artist is optional: an empty [artist] keeps the original artist,
/// so a song can be renamed by title alone (also when the original
/// artist is unknown/empty). An empty [title] likewise keeps the
/// original title.
///
/// The original name is taken from an existing override if there is one
/// (renaming twice must not lose the true original), otherwise from
/// [currentTitle]/[currentArtist]. Renaming back to the original name
/// removes the override instead of storing a no-op.
Future<void> setSongNameOverride({
  required String ytid,
  required String title,
  required String artist,
  required String currentTitle,
  required String currentArtist,
}) async {
  if (ytid.isEmpty) return;
  final existing = songNameOverrideFor(ytid);
  final originalTitle = existing?['originalTitle'] ?? currentTitle;
  final originalArtist = existing?['originalArtist'] ?? currentArtist;
  final chosenTitle = title.trim().isEmpty ? originalTitle : title.trim();
  final chosenArtist = artist.trim().isEmpty ? originalArtist : artist.trim();

  if (chosenTitle == originalTitle && chosenArtist == originalArtist) {
    await removeSongNameOverride(ytid);
    return;
  }

  final updated = Map<String, Map<String, String>>.from(
    songNameOverrides.value,
  );
  updated[ytid] = {
    'title': chosenTitle,
    'artist': chosenArtist,
    'originalTitle': originalTitle,
    'originalArtist': originalArtist,
  };
  songNameOverrides.value = updated;
  await Hive.box('user').put('songNameOverrides', updated);
}

/// Removes the chosen name for [ytid] and returns it (with the original
/// name inside), or null if the song was never renamed.
Future<Map<String, String>?> removeSongNameOverride(String ytid) async {
  final existing = songNameOverrideFor(ytid);
  if (existing == null) return null;
  final updated = Map<String, Map<String, String>>.from(
    songNameOverrides.value,
  )..remove(ytid);
  songNameOverrides.value = updated;
  await Hive.box('user').put('songNameOverrides', updated);
  return existing;
}
