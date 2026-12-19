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

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:http/http.dart' as http;
import 'package:musify/constants/clients.dart';
import 'package:musify/main.dart' show audioHandler, logger;
import 'package:musify/services/data_manager.dart';
import 'package:musify/services/io_service.dart';
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/services/local_files_service.dart';
import 'package:musify/services/lyrics_manager.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/proxy_manager.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/services/song_name_overrides.dart';
import 'package:musify/utilities/app_utils.dart';
import 'package:musify/utilities/formatter.dart';
import 'package:musify/utilities/map_utils.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

const _autoPickMaxDuration = Duration(minutes: 8);
const _autoPickMinDuration = Duration(seconds: 30);

List globalSongs = [];

ValueNotifier<List> userLikedSongsList = ValueNotifier<List>(
  Hive.box('user').get('likedSongs', defaultValue: []),
);


ValueNotifier<List> userRecentlyPlayed = ValueNotifier<List>(
  Hive.box('user').get('recentlyPlayedSongs', defaultValue: []),
);
ValueNotifier<List> userOfflineSongs = ValueNotifier<List>(
  Hive.box('userNoBackup').get('offlineSongs', defaultValue: []),
);

/// Ytids of songs currently being downloaded via [makeSongOffline],
/// whichever path started it (song menu, player, playlist download).
/// UI listens to this to show a spinner instead of the download icon;
/// a song counts as downloaded only once it lands in [userOfflineSongs].
final ValueNotifier<Set<String>> downloadingSongIds =
    ValueNotifier<Set<String>>(const {});

// Refcount per ytid: the same song can be requested twice at once
// (e.g. playlist download + manual tap) and must stay "downloading"
// until the last request finishes.
final _downloadingSongRefCounts = <String, int>{};

bool isSongDownloading(Object? songId) {
  final id = songId?.toString();
  return id != null && downloadingSongIds.value.contains(id);
}

void _trackSongDownloadStart(String ytid) {
  _downloadingSongRefCounts[ytid] =
      (_downloadingSongRefCounts[ytid] ?? 0) + 1;
  if (!downloadingSongIds.value.contains(ytid)) {
    downloadingSongIds.value = {...downloadingSongIds.value, ytid};
  }
}

void _trackSongDownloadEnd(String ytid) {
  final remaining = (_downloadingSongRefCounts[ytid] ?? 1) - 1;
  if (remaining > 0) {
    _downloadingSongRefCounts[ytid] = remaining;
    return;
  }
  _downloadingSongRefCounts.remove(ytid);
  if (downloadingSongIds.value.contains(ytid)) {
    downloadingSongIds.value = {...downloadingSongIds.value}..remove(ytid);
  }
}

Set<String> _createSongIdCache(ValueNotifier<List> source) {
  final cache = _songIds(source.value);

  source.addListener(() {
    cache
      ..clear()
      ..addAll(_songIds(source.value));
  });

  return cache;
}

Set<String> _songIds(Iterable songs) =>
    songs.whereType<Map>().map(songYtid).whereType<String>().toSet();

final _cachedLikedSongIds = _createSongIdCache(userLikedSongsList);
final _cachedOfflineSongIds = _createSongIdCache(userOfflineSongs);

var _songLikeUpdateToken = 0;
final _latestSongLikeUpdateTokens = <String, int>{};

final lyrics = ValueNotifier<String?>(null);

/// v5.5: Playlist, aus der die aktuelle Queue stammt (Plus/Minus).
final currentQueuePlaylistId = ValueNotifier<String?>(null);
String? lastFetchedLyrics;

void reloadSongLibraryStateFromStorage() {
  final userBox = Hive.box('user');
  userLikedSongsList.value = List.from(
    userBox.get('likedSongs', defaultValue: []),
  );
  userRecentlyPlayed.value = List.from(
    userBox.get('recentlyPlayedSongs', defaultValue: []),
  );
  reloadSongNameOverridesFromStorage();
}

// Timeouts and durations used across manifest fetching and cache validation.
// Pro Client; Gesamt-Deadline in getManifestWithFallback. 30 s pro
// Client x 4 Clients + Proxy liess Transitions minutenlang haengen.
const Duration _manifestTimeout = Duration(seconds: 12);
const Duration _cacheValidationDuration = Duration(hours: 1);
const Duration _urlValidationTimeout = Duration(seconds: 3);
const Duration _urlExpiryMargin = Duration(minutes: 1);

/// A playable stream URL together with the playback headers of the
/// client that minted it. The pair is a snapshot: resolving headers
/// later by song id races with concurrent fetches for the same song
/// (preload vs. play vs. retry) and can pair a URL with the wrong
/// client's User-Agent, which googlevideo.com answers with 403.
class ResolvedSongStream {
  const ResolvedSongStream({
    required this.url,
    required this.headers,
    this.clientName,
  });

  final String url;
  final Map<String, String> headers;
  final String? clientName;
}

/// Fetches a stream manifest for a song, honoring proxy settings.
Future<StreamManifestResult?> _fetchStreamManifest(String songId) async {
  if (useProxy.value) {
    return ProxyManager().getSongManifest(songId).timeout(_manifestTimeout);
  }

  try {
    return await getManifestWithFallback(
      ytClient,
      songId,
      timeout: _manifestTimeout,
    );
  } on Exception catch (error, stackTrace) {
    logger.log(
      'Direct stream lookup failed for $songId; trying proxy fallback',
      error: error,
      stackTrace: stackTrace,
    );
    final manifest = await ProxyManager()
        .getSongManifestViaProxy(songId)
        .timeout(_manifestTimeout);
    if (manifest != null) return manifest;
    Error.throwWithStackTrace(error, stackTrace);
  }
}

Future<void> _deleteCachedSongUrl(String cacheKey) async {
  await deleteData('cache', cacheKey);
  await deleteData('cache', '${cacheKey}_date');
  await deleteData('cache', '${cacheKey}_client');
}

/// Returns a cached song URL (with its minting client's headers) if
/// present and still valid.
Future<ResolvedSongStream?> _getCachedSongUrl(
  String songId,
  String cacheKey,
  Duration cacheDuration,
) async {
  final cachedUrl = await getData(
    'cache',
    cacheKey,
    cachingDuration: cacheDuration,
  );

  if (cachedUrl is! String || cachedUrl.isEmpty) {
    return null;
  }

  if (_isUrlExpired(cachedUrl)) {
    await _deleteCachedSongUrl(cacheKey);
    return null;
  }

  final cacheBox = await Hive.openBox('cache');
  final cacheDate = cacheBox.get('${cacheKey}_date') as DateTime?;
  final now = DateTime.now();
  final isOld =
      cacheDate != null && now.difference(cacheDate) > _cacheValidationDuration;
  final clientName = cacheBox.get('${cacheKey}_client')?.toString();
  final resolved = ResolvedSongStream(
    url: cachedUrl,
    headers: headersForStreamClient(streamClientByName(clientName)),
    clientName: clientName,
  );

  if (!isOld) {
    return resolved;
  }

  final validation = await _validateCachedUrl(cachedUrl, resolved.headers);
  if (validation != false) {
    // true = gueltig, null = Netzfehler bei der Pruefung: Cache
    // behalten statt ihn bei WLAN-Ausfall zu loeschen und danach
    // auch noch am Manifest-Fetch zu scheitern. Ist die URL wirklich
    // tot, greift der Fresh-URL-Retry beim Abspielen.
    return resolved;
  }

  await _deleteCachedSongUrl(cacheKey);
  return null;
}

/// Whether a stream URL's `expire` timestamp (Unix seconds) has passed.
/// URLs without a parsable `expire` are reported as not expired.
bool _isUrlExpired(String url) {
  final expire = int.tryParse(
    Uri.tryParse(url)?.queryParameters['expire'] ?? '',
  );
  if (expire == null) return false;
  final expiresAt = DateTime.fromMillisecondsSinceEpoch(expire * 1000)
      .subtract(_urlExpiryMargin);
  return DateTime.now().isAfter(expiresAt);
}

/// Checks if a cached URL still responds successfully.
/// Returns null when the check itself failed (no network), so the
/// caller can keep the cached URL instead of discarding it.
Future<bool?> _validateCachedUrl(
  String cachedUrl,
  Map<String, String> headers,
) async {
  try {
    final response = await http
        .head(Uri.parse(cachedUrl), headers: headers)
        .timeout(_urlValidationTimeout);
    return response.statusCode >= 200 && response.statusCode < 300;
  } catch (_) {
    return null;
  }
}

Future<List> fetchSongsList(String searchQuery) async {
  try {
    // If not in cache, perform the search
    final List<Video> searchResults = await ytClient.search.search(searchQuery);
    final songsList = searchResults
        .map((video) => returnSongLayout(0, video))
        .toList();

    return songsList;
  } catch (e, stackTrace) {
    logger.log('Error in fetchSongsList', error: e, stackTrace: stackTrace);
    return [];
  }
}

Future<List> getRecommendedSongs() async {
  try {
    if (externalRecommendations.value && userRecentlyPlayed.value.isNotEmpty) {
      return await _getRecommendationsFromRecentlyPlayed();
    } else {
      return await _getRecommendationsFromMixedSources();
    }
  } catch (e, stackTrace) {
    logger.log(
      'Error in getRecommendedSongs',
      error: e,
      stackTrace: stackTrace,
    );
    return [];
  }
}

Future<List> _getRecommendationsFromRecentlyPlayed() async {
  final latest = userRecentlyPlayed.value.take(20).toList();
  final picks = latest.asMap().entries.toList()..shuffle();
  final seeds = (picks.take(5).toList()..sort((a, b) => a.key.compareTo(b.key)))
      .map((entry) => entry.value)
      .toList();

  return _getRecommendationsFromSeedSongs(seeds);
}

/// Expands seed songs into related videos and ranks them for home and playlist recommendations.
Future<List> _getRecommendationsFromSeedSongs(List seedSongs) async {
  final seeds = seedSongs
      .whereType<Map>()
      .where((song) => (song['ytid']?.toString() ?? '').isNotEmpty)
      .toList();
  if (seeds.isEmpty) return [];

  final seedIds = seeds.map((song) => song['ytid'].toString()).toSet();
  final scores = <String, double>{};
  final songMap = <String, Map>{};

  final futures = seeds.asMap().entries.map((entry) async {
    final seedIndex = entry.key;
    final songData = entry.value;
    try {
      await () async {
        final song = await ytClient.videos.get(songData['ytid']);
        final related = await ytClient.videos.getRelatedVideos(song) ?? [];
        var rank = 0;
        for (final video in related) {
          if (rank >= 8) break;
          if (!_looksLikeSingleSong(video)) continue;
          final s = returnSongLayout(0, video);
          final id = s['ytid']?.toString();
          if (id == null || seedIds.contains(id)) continue;
          final positionWeight = 1.0 - (rank / 8);
          final recencyWeight = 1.0 - (seedIndex / seeds.length);
          scores[id] = (scores[id] ?? 0) + positionWeight * recencyWeight;
          songMap[id] = s;
          rank++;
        }
      }().timeout(const Duration(seconds: 10));
    } catch (e, st) {
      logger.log(
        'related videos error for ${songData['ytid']}',
        error: e,
        stackTrace: st,
      );
    }
  }).toList();

  await Future.wait(futures);

  final sorted = scores.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  return sorted.take(15).map((e) => songMap[e.key]!).toList();
}

/// Number of playlist tracks used to seed recommendations while keeping network cost bounded.
const _playlistRecommendationSeedCount = 5;

/// In-memory recommendations cache keyed by playlist ytid and cleared on app restart.
final Map<String, List> _playlistRecommendationsCache = {};

/// Gets playlist-seeded recommendations, reusing cached results and returning an empty list on failure.
Future<List> getRecommendedSongsForPlaylist(
  String playlistId,
  List playlistSongs,
) async {
  try {
    final existingIds = playlistSongs
        .whereType<Map>()
        .map((song) => song['ytid']?.toString())
        .toSet();

    final cached = _playlistRecommendationsCache[playlistId];
    if (cached != null) {
      final stillFresh = cached
          .where((song) => !existingIds.contains(song['ytid']?.toString()))
          .toList();
      if (stillFresh.isNotEmpty) return stillFresh;
    }

    final seeds = _sampleSeedSongs(
      playlistSongs,
      _playlistRecommendationSeedCount,
    );
    final recommendations = await _getRecommendationsFromSeedSongs(seeds);
    final filtered = recommendations
        .where((song) => !existingIds.contains(song['ytid']?.toString()))
        .toList();

    _playlistRecommendationsCache[playlistId] = filtered;
    return filtered;
  } catch (e, stackTrace) {
    logger.log(
      'Error in getRecommendedSongsForPlaylist',
      error: e,
      stackTrace: stackTrace,
    );
    return [];
  }
}

/// Uniformly samples up to [count] valid songs in one pass without copying or shuffling the playlist.
List<Map> _sampleSeedSongs(List songs, int count) {
  final random = Random();
  final reservoir = <Map>[];
  var seen = 0;

  for (final song in songs) {
    if (song is! Map || (song['ytid']?.toString() ?? '').isEmpty) continue;
    seen++;
    if (reservoir.length < count) {
      reservoir.add(song);
    } else {
      final slot = random.nextInt(seen);
      if (slot < count) reservoir[slot] = song;
    }
  }

  return reservoir;
}

Future<List> _getRecommendationsFromMixedSources() async {
  final recommendationSources = <Iterable<dynamic>>[
    userLikedSongsList.value,
    userRecentlyPlayed.value,
  ];

  if (globalSongs.isEmpty) {
    const playlistId = 'PLgzTt0k8mXzEk586ze4BjvDXR7c-TUSnx';
    globalSongs = await getSongsFromPlaylist(playlistId);
  }
  recommendationSources.add(globalSongs.take(10));

  for (final userPlaylist in userCustomPlaylists.value) {
    final playlistSongs = userPlaylist['list'];
    if (playlistSongs is List) {
      recommendationSources.add(_sampleSeedSongs(playlistSongs, 5));
    }
  }

  return sampleUniqueSongs(recommendationSources, 15);
}

Future<void> updateSongLikeStatus(
  dynamic songId,
  bool add, {
  Map? songData,
}) async {
  final normalizedSongId = songId?.toString().trim() ?? '';
  if (normalizedSongId.isEmpty || isLocalSongId(normalizedSongId)) return;

  final updateToken = ++_songLikeUpdateToken;
  _latestSongLikeUpdateTokens[normalizedSongId] = updateToken;

  try {
    final songToAdd = add
        ? await _resolveSongForLikedStatus(normalizedSongId, songData)
        : null;

    if (_latestSongLikeUpdateTokens[normalizedSongId] != updateToken) {
      return;
    }

    final updatedLikedSongs = _deduplicateLikedSongs(userLikedSongsList.value);

    if (add) {
      if (songToAdd != null &&
          !updatedLikedSongs.any(
            (song) => song['ytid']?.toString() == normalizedSongId,
          )) {
        updatedLikedSongs.insert(0, songToAdd);
      }
    } else {
      updatedLikedSongs.removeWhere(
        (song) => song['ytid']?.toString() == normalizedSongId,
      );
    }

    if (_likedSongIdsAreEqual(userLikedSongsList.value, updatedLikedSongs)) {
      return;
    }

    userLikedSongsList.value = updatedLikedSongs;
    unawaited(
      addOrUpdateData<List>('user', 'likedSongs', userLikedSongsList.value),
    );
  } catch (e, stackTrace) {
    logger.log(
      'Error updating song like status',
      error: e,
      stackTrace: stackTrace,
    );
  } finally {
    // Only the newest request for a song may clear its entry; an older one
    // that finishes late still sees a different token and is ignored above.
    if (_latestSongLikeUpdateTokens[normalizedSongId] == updateToken) {
      _latestSongLikeUpdateTokens.remove(normalizedSongId);
    }
  }
}

Future<Map?> _resolveSongForLikedStatus(String songId, Map? songData) async {
  final Map? resolved;
  if (songData?['ytid']?.toString() == songId) {
    resolved = Map<String, dynamic>.from(songData!);
  } else {
    final cachedSong = findSongByYtid(userLikedSongsList.value, songId);
    resolved = cachedSong != null
        ? Map<String, dynamic>.from(cachedSong)
        : await getSongDetails(userLikedSongsList.value.length, songId);
  }
  // A renamed song keeps its chosen name in the stored liked copy.
  if (resolved != null) applySongNameOverride(resolved);
  return resolved;
}

List _deduplicateLikedSongs(Iterable<dynamic> likedSongs) {
  final seenSongIds = <String>{};
  final deduplicatedSongs = [];

  for (final song in likedSongs) {
    if (song is! Map) {
      deduplicatedSongs.add(song);
      continue;
    }

    final songId = song['ytid']?.toString();
    if (songId == null || songId.isEmpty) {
      deduplicatedSongs.add(song);
      continue;
    }

    if (seenSongIds.add(songId)) {
      deduplicatedSongs.add(song);
    }
  }

  return deduplicatedSongs;
}

bool _likedSongIdsAreEqual(List previous, List updated) {
  if (previous.length != updated.length) return false;

  for (var i = 0; i < previous.length; i++) {
    final previousSong = previous[i];
    final updatedSong = updated[i];
    if (previousSong is! Map || updatedSong is! Map) {
      if (previousSong != updatedSong) return false;
      continue;
    }

    if (previousSong['ytid']?.toString() != updatedSong['ytid']?.toString()) {
      return false;
    }
  }

  return true;
}

Future<void> renameSongInLikedSongs(
  dynamic songId,
  String newTitle,
  String newArtist,
) async {
  try {
    final songIndex = userLikedSongsList.value.indexWhere(
      (song) => song['ytid'] == songId,
    );

    if (songIndex != -1) {
      final updatedList = List.from(userLikedSongsList.value);
      updatedList[songIndex] = Map.from(updatedList[songIndex] as Map)
        ..['title'] = newTitle
        ..['artist'] = newArtist;
      userLikedSongsList.value = updatedList;

      unawaited(
        addOrUpdateData<List>('user', 'likedSongs', userLikedSongsList.value),
      );
    }
  } catch (e, stackTrace) {
    logger.log(
      'Error renaming song in liked songs',
      error: e,
      stackTrace: stackTrace,
    );
    rethrow;
  }
}

/// Renames a song everywhere, not only in one list.
///
/// Stores the chosen name (with the original, for restoring) as a
/// song-name override so every surface shows it, and propagates it into
/// the persisted song lists (liked, recently played, offline/downloads,
/// custom playlists incl. folders, local files) so their stored copies,
/// filtering and sorting match the displayed name.
Future<void> renameSongEverywhere({
  required String ytid,
  required String newTitle,
  required String newArtist,
  required String currentTitle,
  required String currentArtist,
}) async {
  // Resolve the true original before the override changes: renaming
  // twice passes the displayed (chosen) name as current name.
  final originalTitle = originalSongTitle(ytid, currentTitle);
  final originalArtist = originalSongArtist(ytid, currentArtist);
  await setSongNameOverride(
    ytid: ytid,
    title: newTitle,
    artist: newArtist,
    currentTitle: currentTitle,
    currentArtist: currentArtist,
  );
  // Effective displayed name: an empty new artist keeps the original
  // artist, and renaming back to the original drops the override.
  // Propagating the raw input would wipe the artist from every list.
  await _propagateSongName(
    ytid,
    displaySongTitle(ytid, originalTitle),
    displaySongArtist(ytid, originalArtist),
    originalTitle: originalTitle,
    originalArtist: originalArtist,
  );
}

/// Restores the original name of a renamed song everywhere.
/// Returns false if the song has no stored original (never renamed
/// through the override, e.g. renamed by an older app version inside
/// liked songs/a playlist only - that original is lost).
Future<bool> restoreSongNameEverywhere(String ytid) async {
  final override = songNameOverrideFor(ytid);
  if (override == null) return false;
  final originalTitle = override['originalTitle'] ?? '';
  final originalArtist = override['originalArtist'] ?? '';
  if (originalTitle.isEmpty) return false;
  // Propagate first, drop the override last: until then surfaces keep
  // showing the chosen name instead of flickering to a stale stored copy.
  // Queue/player MediaItems carry the chosen name as a plain string, so
  // they must be rewritten here too - dropping the override alone
  // would leave the renamed title in queue, player and notification.
  await _propagateSongName(
    ytid,
    originalTitle,
    originalArtist,
    originalTitle: originalTitle,
    originalArtist: originalArtist,
  );
  await removeSongNameOverride(ytid);
  return true;
}

Future<void> _propagateSongName(
  String ytid,
  String title,
  String artist, {
  required String originalTitle,
  required String originalArtist,
}) async {
  _propagateSongNameToQueueAndPlayer(ytid, title, artist);
  // Stats always store the original name (display applies the
  // override); fix entries recorded under the chosen name.
  unawaited(
    listeningStatsService
        .normalizeStoredSongName(
          ytid,
          originalTitle: originalTitle,
          originalArtist: originalArtist,
        )
        .catchError((Object e, StackTrace st) {
          logger.log(
            'Error normalizing stats song name',
            error: e,
            stackTrace: st,
          );
        }),
  );
  _renameInSongList(
    userLikedSongsList,
    'user',
    'likedSongs',
    ytid,
    title,
    artist,
  );
  _renameInSongList(
    userRecentlyPlayed,
    'user',
    'recentlyPlayedSongs',
    ytid,
    title,
    artist,
  );
  _renameInSongList(
    userOfflineSongs,
    'userNoBackup',
    'offlineSongs',
    ytid,
    title,
    artist,
  );
  _renameInCustomPlaylists(ytid, title, artist);
  await renameLocalFileEntry(ytid, title, artist);
}

/// Rewrites the name in the live queue and the current player item.
///
/// Queue song maps and MediaItems (player, mini player, notification,
/// widget) hold plain title/artist strings; the override display layer
/// alone cannot fix them once it is removed (restore) or before the
/// next track starts (rename).
void _propagateSongNameToQueueAndPlayer(
  String ytid,
  String title,
  String artist,
) {
  try {
    var changed = false;
    for (final song in audioHandler.queueSongs) {
      if (song['ytid']?.toString() == ytid) {
        song['title'] = title;
        song['artist'] = artist;
        changed = true;
      }
    }

    final queueItems = audioHandler.queue.value;
    if (queueItems.any((item) => item.extras?['ytid']?.toString() == ytid)) {
      audioHandler.queue.add([
        for (final item in queueItems)
          if (item.extras?['ytid']?.toString() == ytid)
            item.copyWith(title: title, artist: artist)
          else
            item,
      ]);
      changed = true;
    }

    final current = audioHandler.mediaItem.value;
    if (current != null && current.extras?['ytid']?.toString() == ytid) {
      audioHandler.mediaItem.add(
        current.copyWith(title: title, artist: artist),
      );
      changed = true;
    }

    if (changed) audioHandler.persistPlaybackState();
  } catch (e, stackTrace) {
    // Audio handler not initialized yet (e.g. in tests): the persisted
    // lists and the override are already updated, the queue is built
    // from them on the next start.
    logger.log(
      'Error propagating song name to queue/player',
      error: e,
      stackTrace: stackTrace,
    );
  }
}

/// Pushes restored backup state into the live player after a restore:
/// queue/player names follow the restored overrides/library (a song
/// renamed before the restore, or un-renamed by it, must not keep the
/// stale name in queue, player and notification), and the restored
/// equalizer values are applied to the live effect instead of only
/// landing in the settings notifiers.
Future<void> propagateRestoredStateToPlayer() async {
  try {
    final seen = <String>{};
    for (final song in audioHandler.queueSongs) {
      final ytid = song['ytid']?.toString() ?? '';
      if (ytid.isEmpty || !seen.add(ytid)) continue;
      final stored = _findStoredSong(ytid);
      final fallbackTitle =
          stored?['title']?.toString() ?? song['title']?.toString() ?? '';
      final fallbackArtist =
          stored?['artist']?.toString() ?? song['artist']?.toString() ?? '';
      _propagateSongNameToQueueAndPlayer(
        ytid,
        displaySongTitle(ytid, fallbackTitle),
        displaySongArtist(ytid, fallbackArtist),
      );
    }

    // Live EQ: the setters mark the effect dirty and push the values
    // onto it; reloadSettingsFromStorage alone only updates notifiers.
    await audioHandler.setEqualizerBandGains(
      List<double>.of(equalizerBandGains.value),
    );
    await audioHandler.setEqualizerEnabled(equalizerEnabled.value);

    if (wrappedEnabled.value) {
      audioHandler.startListeningStatsSessionIfNeeded();
    }
  } catch (e, stackTrace) {
    logger.log(
      'Error propagating restored state to player',
      error: e,
      stackTrace: stackTrace,
    );
  }
}

Map? _findStoredSong(String ytid) {
  for (final list in [
    userLikedSongsList.value,
    userRecentlyPlayed.value,
    userOfflineSongs.value,
  ]) {
    final song = findSongByYtid(list, ytid);
    if (song != null) return song;
  }
  for (final playlist in userCustomPlaylists.value) {
    final list = playlist['list'];
    if (list is List) {
      final song = findSongByYtid(list, ytid);
      if (song != null) return song;
    }
  }
  for (final folder in userPlaylistFolders.value) {
    final playlists = folder['playlists'];
    if (playlists is! List) continue;
    for (final playlist in playlists) {
      if (playlist is! Map) continue;
      final list = playlist['list'];
      if (list is List) {
        final song = findSongByYtid(list, ytid);
        if (song != null) return song;
      }
    }
  }
  return null;
}

void _renameInSongList(
  ValueNotifier<List> notifier,
  String box,
  String key,
  String ytid,
  String title,
  String artist,
) {
  var changed = false;
  final updated = [
    for (final song in notifier.value)
      if (song is Map && song['ytid']?.toString() == ytid)
        () {
          changed = true;
          return Map<String, dynamic>.from(song)
            ..['title'] = title
            ..['artist'] = artist;
        }()
      else
        song,
  ];
  if (!changed) return;
  notifier.value = updated;
  unawaited(addOrUpdateData<List>(box, key, updated));
}

void _renameInCustomPlaylists(String ytid, String title, String artist) {
  Map? renameInPlaylist(Map playlist) {
    final list = playlist['list'];
    if (list is! List) return null;
    var changed = false;
    final updatedSongs = [
      for (final song in list)
        if (song is Map && song['ytid']?.toString() == ytid)
          () {
            changed = true;
            return Map<String, dynamic>.from(song)
              ..['title'] = title
              ..['artist'] = artist;
          }()
        else
          song,
    ];
    if (!changed) return null;
    return Map<String, dynamic>.from(playlist)..['list'] = updatedSongs;
  }

  var playlistsChanged = false;
  final updatedPlaylists = <Map>[
    for (final playlist in userCustomPlaylists.value)
      renameInPlaylist(playlist) ?? playlist,
  ];
  for (var i = 0; i < updatedPlaylists.length; i++) {
    if (!identical(updatedPlaylists[i], userCustomPlaylists.value[i])) {
      playlistsChanged = true;
    }
  }
  if (playlistsChanged) {
    userCustomPlaylists.value = updatedPlaylists;
    unawaited(
      addOrUpdateData<List>('user', 'customPlaylists', updatedPlaylists),
    );
  }

  var foldersChanged = false;
  final updatedFolders = <Map>[
    for (final folder in userPlaylistFolders.value)
      if (folder['playlists'] is List)
        () {
          final folderPlaylists = folder['playlists'] as List;
          final updated = <dynamic>[
            for (final playlist in folderPlaylists)
              if (playlist is Map)
                renameInPlaylist(playlist) ?? playlist
              else
                playlist,
          ];
          var changed = false;
          for (var i = 0; i < updated.length; i++) {
            if (!identical(updated[i], folderPlaylists[i])) changed = true;
          }
          if (!changed) return folder;
          foldersChanged = true;
          return Map<String, dynamic>.from(folder)
            ..['playlists'] = updated;
        }()
      else
        folder,
  ];
  if (foldersChanged) {
    userPlaylistFolders.value = updatedFolders;
    unawaited(
      addOrUpdateData<List>('user', 'playlistFolders', updatedFolders),
    );
  }
}

bool isSongAlreadyLiked(songIdToCheck) {
  final songId = songIdToCheck?.toString();
  return songId != null && _cachedLikedSongIds.contains(songId);
}

bool isPlaylistAlreadyLiked(playlistIdToCheck) {
  final playlistId = playlistIdToCheck?.toString();
  if (playlistId == null || playlistId.isEmpty) return false;
  return userLikedPlaylists.value.any(
    (playlist) => playlist['ytid']?.toString() == playlistId,
  );
}




bool isSongAlreadyOffline(songIdToCheck) {
  final songId = songIdToCheck?.toString();
  return songId != null && _cachedOfflineSongIds.contains(songId);
}

bool isPlaylistFullyOffline(List songs) {
  if (songs.isEmpty) return false;
  return songs.every((s) => _cachedOfflineSongIds.contains(songYtid(s)));
}

Map<String, dynamic> getOfflineSongByYtid(String ytid) {
  try {
    final song = userOfflineSongs.value.firstWhere(
      (s) => s['ytid'] == ytid,
      orElse: () => <String, dynamic>{},
    );
    return Map<String, dynamic>.from(song);
  } catch (_) {
    return <String, dynamic>{};
  }
}

Future<List<String>> getSearchSuggestions(String query) async {
  // Custom implementation:

  // const baseUrl = 'https://suggestqueries.google.com/complete/search';
  // final parameters = {
  //   'client': 'firefox',
  //   'ds': 'yt',
  //   'q': query,
  // };

  // final uri = Uri.parse(baseUrl).replace(queryParameters: parameters);

  // try {
  //   final response = await http.get(
  //     uri,
  //     headers: {
  //       'User-Agent':
  //           'Mozilla/5.0 (Windows NT 10.0; rv:96.0) Gecko/20100101 Firefox/96.0',
  //     },
  //   );

  //   if (response.statusCode == 200) {
  //     final suggestions = jsonDecode(response.body)[1] as List<dynamic>;
  //     final suggestionStrings = suggestions.cast<String>().toList();
  //     return suggestionStrings;
  //   }
  // } catch (e, stackTrace) {
  //   logger.log('Error in getSearchSuggestions:$e\n$stackTrace');
  // }

  // Built-in implementation:

  final suggestions = await ytClient.search.getQuerySuggestions(query);

  return suggestions;
}

List<Map<String, int>> _mergeSkipSegments(List<Map<String, int>> segments) {
  final sorted = [...segments]
    ..sort((a, b) => a['start']!.compareTo(b['start']!));
  final merged = <Map<String, int>>[];
  for (final segment in sorted) {
    if (segment['end']! <= segment['start']!) continue;
    if (merged.isNotEmpty && segment['start']! <= merged.last['end']!) {
      merged.last['end'] = max(merged.last['end']!, segment['end']!);
    } else {
      merged.add({...segment});
    }
  }
  return merged;
}

Future<List<Map<String, int>>> _fetchSkipSegments(String id) async {
  final res = await ProxyManager().getProxiedResponse(
    Uri(
      scheme: 'https',
      host: 'sponsor.ajay.app',
      path: '/api/skipSegments',
      queryParameters: {
        'videoID': id,
        'category': [
          'sponsor',
          'selfpromo',
          'interaction',
          'intro',
          'outro',
          'music_offtopic',
        ],
        'actionType': 'skip',
      },
    ),
  );
  // 404 is how the API answers "this video has no segments", so it is a real
  // empty result and safe to remember. Any other non-200 is a failure, and
  // throwing keeps it from being stored as a confirmed "no segments".
  if (res.statusCode == 404 || res.body == 'Not Found') return [];
  if (res.statusCode != 200) {
    throw HttpException('SponsorBlock responded ${res.statusCode} for $id');
  }

  final data = jsonDecode(res.body) as List;
  return _mergeSkipSegments([
    for (final obj in data)
      {
        'start': (obj['segment'].first as num).floor(),
        'end': (obj['segment'].last as num).ceil(),
      },
  ]);
}

Future<List<Map<String, int>>> getSkipSegments(String id) async {
  try {
    return await _fetchSkipSegments(id);
  } catch (e, stackTrace) {
    logger.log('Error in getSkipSegments', error: e, stackTrace: stackTrace);
    return [];
  }
}

bool _looksLikeSingleSong(Video video) {
  if (video.isLive) return false;
  final duration = video.duration;
  // Unknown length: keep it, rather than drop every candidate.
  if (duration == null) return true;
  return duration >= _autoPickMinDuration && duration <= _autoPickMaxDuration;
}

/// The first song related to [songYtId] whose ytid is not in [excludedYtIds].
Future<Map<String, dynamic>?> getSimilarSong(
  String songYtId, {
  Set<String> excludedYtIds = const {},
}) async {
  try {
    final song = await ytClient.videos.get(songYtId);
    final relatedSongs = await ytClient.videos.getRelatedVideos(song) ?? [];

    for (final video in relatedSongs) {
      if (!_looksLikeSingleSong(video)) continue;
      final candidate = returnSongLayout(0, video);
      if (!excludedYtIds.contains(candidate['ytid']?.toString())) {
        return candidate;
      }
    }
  } catch (e, stackTrace) {
    logger.log(
      'Error while fetching next similar song:',
      error: e,
      stackTrace: stackTrace,
    );
  }
  return null;
}

/// Up to [limit] songs related to [songYtId], in related-videos order.
///
/// Same source and single-song filter as [getSimilarSong], but collects a
/// whole list for song radio. Returns an empty list instead of throwing
/// when the lookup fails.
Future<List<Map<String, dynamic>>> getSimilarSongs(
  String songYtId, {
  int limit = 20,
}) async {
  try {
    final song = await ytClient.videos.get(songYtId);
    final relatedSongs = await ytClient.videos.getRelatedVideos(song) ?? [];

    final similar = <Map<String, dynamic>>[];
    final seenYtIds = <String>{songYtId};
    for (final video in relatedSongs) {
      if (similar.length >= limit) break;
      if (!_looksLikeSingleSong(video)) continue;
      final candidate = returnSongLayout(0, video);
      final candidateYtid = candidate['ytid']?.toString();
      if (candidateYtid == null ||
          candidateYtid.isEmpty ||
          !seenYtIds.add(candidateYtid)) {
        continue;
      }
      similar.add(candidate);
    }
    return similar;
  } catch (e, stackTrace) {
    logger.log(
      'Error while fetching similar songs:',
      error: e,
      stackTrace: stackTrace,
    );
    return [];
  }
}

/// In-memory cache of the audio stream picked for a song at the current
/// quality setting. The Hive cache only keeps the URL, so without this every
/// caller that needs the stream itself (bitrate, codec) would fetch the
/// manifest again right after playback already resolved it. The minting
/// client's name is cached alongside, for matching playback headers.
final Map<
  String,
  ({AudioOnlyStreamInfo stream, DateTime resolvedAt, String? clientName})
>
_selectedAudioStreams = {};

const _maxSelectedAudioStreams = 50;

String _selectedAudioStreamKey(String songId, String quality) =>
    '$songId|$quality';

// Stream-fetch deduplication: preload, play, crossfade and retries
// regularly ask for the same song at the same time. Without dedup
// each minted its own URL/client and the last registration won,
// pairing earlier URLs with the wrong headers (403) and hammering
// the manifest endpoints.
final Map<String, Future<ResolvedSongStream?>>
_inFlightSongStreamFetches = {};
final Map<
  String,
  Future<({AudioOnlyStreamInfo stream, String? clientName})?>
>
_inFlightBestStreamFetches = {};

// Bumped by invalidateSongStreamCache: a fetch that started before
// invalidation must not re-cache the dead URL/client afterwards.
final Map<String, int> _streamFetchGenerations = {};

int _streamFetchGeneration(String songId) =>
    _streamFetchGenerations[songId] ?? 0;

/// Returns the stream resolved earlier for a song, unless it is old
/// enough that its URL may have expired.
({AudioOnlyStreamInfo stream, String? clientName})? _getSelectedAudioStream(
  String songId,
  String quality,
) {
  final key = _selectedAudioStreamKey(songId, quality);
  final entry = _selectedAudioStreams[key];
  if (entry == null) return null;

  if (DateTime.now().difference(entry.resolvedAt) >
          _cacheValidationDuration ||
      _isUrlExpired(entry.stream.url.toString())) {
    _selectedAudioStreams.remove(key);
    return null;
  }

  return (stream: entry.stream, clientName: entry.clientName);
}

void _cacheSelectedAudioStream(
  String songId,
  String quality,
  AudioOnlyStreamInfo stream,
  String? clientName,
) {
  // Never cache an already-expired URL: it would be handed out (and
  // written to the Hive cache with a fresh date) until the age cap.
  if (_isUrlExpired(stream.url.toString())) return;
  if (_selectedAudioStreams.length >= _maxSelectedAudioStreams) {
    _selectedAudioStreams.remove(_selectedAudioStreams.keys.first);
  }

  _selectedAudioStreams[_selectedAudioStreamKey(songId, quality)] = (
    stream: stream,
    resolvedAt: DateTime.now(),
    clientName: clientName,
  );
}

/// Drops both cached forms of a song's stream, so the next request
/// resolves it again. Used when a cached URL turns out to be dead.
/// In-flight fetches are detached (the next request starts a fresh
/// one) and barred from re-caching their result via the generation.
Future<void> invalidateSongStreamCache(String songId) async {
  _streamFetchGenerations[songId] = _streamFetchGeneration(songId) + 1;
  _selectedAudioStreams.removeWhere(
    (key, _) => key.startsWith('$songId|'),
  );
  _inFlightSongStreamFetches.removeWhere(
    (key, _) => key.startsWith('$songId|'),
  );
  _inFlightBestStreamFetches.removeWhere(
    (key, _) => key.startsWith('$songId|'),
  );
  final cacheKey = 'song_${songId}_${audioQualitySetting.value}_url';
  await _deleteCachedSongUrl(cacheKey);
}

/// Fetches the best available audio stream for a song, with the name
/// of the client that minted its URL. Concurrent calls for the same
/// song/quality share one manifest fetch.
Future<({AudioOnlyStreamInfo stream, String? clientName})?>
_fetchBestAudioStreamResolved(String songId) {
  final quality = audioQualitySetting.value;
  final key = '$songId|$quality';
  final inFlight = _inFlightBestStreamFetches[key];
  if (inFlight != null) return inFlight;

  final generation = _streamFetchGeneration(songId);
  final future = () async {
    try {
      final cachedStream = _getSelectedAudioStream(songId, quality);
      if (cachedStream != null) return cachedStream;

      final result = await _fetchStreamManifest(songId);
      final audioStream = result?.manifest.audioOnly;
      if (result == null || audioStream == null || audioStream.isEmpty) {
        logger.log('fetchBestAudioStream: no audio streams for $songId');
        return null;
      }

      final selectedStream = selectAudioOnlyStreamForQuality(audioStream);
      if (selectedStream == null) {
        logger.log(
          'fetchBestAudioStream: no compatible audio streams for $songId',
        );
        return null;
      }

      final clientName = streamClientNameOf(result.client);
      if (generation == _streamFetchGeneration(songId)) {
        _cacheSelectedAudioStream(songId, quality, selectedStream, clientName);
        registerStreamClient(songId, result.client);
      }
      return (stream: selectedStream, clientName: clientName);
    } on TimeoutException catch (_) {
      logger.log('fetchBestAudioStream request timed out for $songId');
      return null;
    } catch (e, stackTrace) {
      logger.log(
        'Error while fetching best audio stream',
        error: e,
        stackTrace: stackTrace,
      );
      return null;
    }
  }();
  _inFlightBestStreamFetches[key] = future;
  unawaited(
    future.whenComplete(() {
      if (identical(_inFlightBestStreamFetches[key], future)) {
        _inFlightBestStreamFetches.remove(key);
      }
    }),
  );
  return future;
}

/// Fetches the best available audio stream for a song.
Future<AudioOnlyStreamInfo?> fetchBestAudioStream(String? songId) async {
  if (songId == null || songId.isEmpty || isLocalSongId(songId)) {
    return null;
  }
  final resolved = await _fetchBestAudioStreamResolved(songId);
  return resolved?.stream;
}

/// Resolves a playable stream URL plus its matching playback
/// headers (cached when possible). Concurrent calls for the same
/// song/quality/live flag share one fetch.
Future<ResolvedSongStream?> fetchResolvedSongStream(
  String songId,
  bool isLive,
) {
  if (isLocalSongId(songId) || songId.isEmpty) {
    if (songId.isEmpty) logger.log('fetchSongStreamUrl: songId is empty');
    return Future.value(null);
  }
  final quality = audioQualitySetting.value;
  final key = '$songId|$quality|${isLive ? 'live' : 'vod'}';
  final inFlight = _inFlightSongStreamFetches[key];
  if (inFlight != null) return inFlight;

  final generation = _streamFetchGeneration(songId);
  final future = () async {
    try {
      if (isLive) {
        final streamInfo = await ytClient.videos.streamsClient
            .getHttpLiveStreamUrl(VideoId(songId))
            .timeout(const Duration(seconds: 15));
        return ResolvedSongStream(url: streamInfo, headers: const {});
      }

      const cacheDuration = Duration(hours: 3);
      final cacheKey = 'song_${songId}_${quality}_url';

      // Try to get from cache (URL + minting client as one snapshot).
      final cached = await _getCachedSongUrl(songId, cacheKey, cacheDuration);
      if (cached != null) {
        if (generation == _streamFetchGeneration(songId)) {
          registerStreamClientByName(songId, cached.clientName);
        }
        return cached;
      }

      // Get fresh URL, reusing the stream already resolved for this song.
      final selected = await _fetchBestAudioStreamResolved(songId);
      if (selected == null) {
        logger.log('fetchSongStreamUrl: no audio streams for $songId');
        return null;
      }

      final url = selected.stream.url.toString();
      if (_isUrlExpired(url)) {
        // Minted already expired (stale manifest): do not hand it
        // out and above all do not re-cache it with a fresh date.
        logger.log('fetchSongStreamUrl: expired stream URL for $songId');
        _selectedAudioStreams.remove(
          _selectedAudioStreamKey(songId, quality),
        );
        return null;
      }

      final resolved = ResolvedSongStream(
        url: url,
        headers: headersForStreamClient(
          streamClientByName(selected.clientName),
        ),
        clientName: selected.clientName,
      );

      if (generation == _streamFetchGeneration(songId)) {
        registerStreamClientByName(songId, selected.clientName);
        // Awaited, client first: an unawaited write could land after
        // a later invalidation and resurrect the dead URL, and a URL
        // without its client would pair with default headers.
        if (selected.clientName != null) {
          await addOrUpdateData<String>(
            'cache',
            '${cacheKey}_client',
            selected.clientName!,
          );
        }
        if (generation == _streamFetchGeneration(songId)) {
          await addOrUpdateData<String>('cache', cacheKey, url);
        }
      }

      return resolved;
    } on TimeoutException catch (_) {
      logger.log('fetchSongStreamUrl request timed out for $songId');
      return null;
    } catch (e, stackTrace) {
      logger.log(
        'Error in fetchSongStreamUrl for $songId:',
        error: e,
        stackTrace: stackTrace,
      );
      return null;
    }
  }();
  _inFlightSongStreamFetches[key] = future;
  unawaited(
    future.whenComplete(() {
      if (identical(_inFlightSongStreamFetches[key], future)) {
        _inFlightSongStreamFetches.remove(key);
      }
    }),
  );
  return future;
}

/// Resolves a playable stream URL for a song (cached when possible).
Future<String?> fetchSongStreamUrl(String songId, bool isLive) async {
  final resolved = await fetchResolvedSongStream(songId, isLive);
  return resolved?.url;
}

Future<Map<String, dynamic>> getSongDetails(
  int songIndex,
  String songId,
) async {
  if (isLocalSongId(songId)) return {};
  try {
    final song = await ytClient.videos.get(songId);
    return returnSongLayout(songIndex, song);
  } catch (e, stackTrace) {
    logger.log(
      'Error while getting song details',
      error: e,
      stackTrace: stackTrace,
    );
    rethrow;
  }
}

String? _currentLyricsKey;
String? _lyricsMissKey;
DateTime _lyricsMissAt = DateTime.fromMillisecondsSinceEpoch(0);

Lyrics? _lastLyricsResult;

/// Plain-text version of [result] as shown for unsynced lyrics.
String formatPlainLyrics(Lyrics result) {
  final text = result.text
      .replaceAll('\r\n', '\n')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();
  return '$text\n\n© ${result.source}';
}

/// Fetches lyrics for a song, keeping timestamps when the provider has them.
///
/// Providers only know the original name: for a renamed song ([ytid]
/// given) the lookup and its cache key use the original title/artist,
/// never the user-chosen name the player displays.
Future<Lyrics?> getSongLyricsResult(
  String? artist,
  String title, {
  Duration? duration,
  String? album,
  String? ytid,
}) async {
  if (artist == null) return null;
  final lookupArtist = originalSongArtist(ytid, artist);
  final lookupTitle = originalSongTitle(ytid, title);
  final key = '$lookupArtist - $lookupTitle';
  if (lastFetchedLyrics == key) return _lastLyricsResult;
  if (_lyricsMissKey == key &&
      DateTime.now().difference(_lyricsMissAt) < const Duration(minutes: 5)) {
    return null;
  }

  lyrics.value = null;
  _currentLyricsKey = key;
  final result = await LyricsManager().fetchLyricsResult(
    TrackInfo(
      title: lookupTitle,
      artist: lookupArtist,
      album: album,
      duration: duration,
    ),
  );

  // The user already moved on to another song: this answer is not for them.
  if (_currentLyricsKey != key) return null;

  if (result == null) {
    _lyricsMissKey = key;
    _lyricsMissAt = DateTime.now();
    return null;
  }

  _lastLyricsResult = result;
  lyrics.value = formatPlainLyrics(result);
  lastFetchedLyrics = key;
  return result;
}

Future<bool> makeSongOffline(dynamic song) async {
  final ytid = song is Map ? song['ytid']?.toString() : null;
  if (ytid == null || ytid.isEmpty) return _makeSongOffline(song);
  _trackSongDownloadStart(ytid);
  try {
    return await _makeSongOffline(song);
  } finally {
    _trackSongDownloadEnd(ytid);
  }
}

Future<bool> _makeSongOffline(dynamic song) async {
  try {
    final String? ytid = song['ytid'];

    if (ytid == null || ytid.isEmpty || isLocalSongId(ytid)) {
      logger.log('makeSongOffline: song["ytid"] is null or empty');
      return false;
    }

    if (isSongAlreadyOffline(ytid)) {
      final existingPath = FilePaths.getAudioPath(ytid);
      if (await File(existingPath).exists()) {
        // Fehlendes Thumbnail nachladen (aeltere Downloads).
        final artworkPath = FilePaths.getArtworkPath(ytid);
        if (!await File(artworkPath).exists()) {
          final songMap = Map<String, dynamic>.from(song as Map);
          final saved = await _downloadArtworkWithFallbacks(
            songMap,
            ytid,
            artworkPath,
          );
          if (saved != null) {
            final updated = List.from(userOfflineSongs.value);
            final idx = updated.indexWhere((e) => e['ytid'] == ytid);
            if (idx != -1) {
              updated[idx] = {...updated[idx], 'artworkPath': saved};
              userOfflineSongs.value = updated;
              unawaited(addOrUpdateData<List>(
                'userNoBackup', 'offlineSongs', updated));
            }
          }
        }
        unawaited(cacheSponsorBlockSegments(ytid));
        return true;
      }
    }

    final offlineSong = Map<String, dynamic>.from(song as Map);
    // Downloads of a renamed song carry the chosen name.
    applySongNameOverride(offlineSong);

    final audioPath = FilePaths.getAudioPath(ytid);
    final audioFile = File(audioPath);
    final artworkPath = FilePaths.getArtworkPath(ytid);

    await audioFile.parent.create(recursive: true);

    int? audioBitrateKbps;
    String? audioCodec;
    IOSink? fileStream;
    try {
      final audioManifest = await fetchBestAudioStream(ytid);
      if (audioManifest == null) {
        logger.log('makeSongOffline: audioManifest is null for $ytid');
        return false;
      }
      audioBitrateKbps = audioManifest.bitrate.kiloBitsPerSecond.round();
      audioCodec = audioManifest.audioCodec;

      final stream = ytClient.videos.streamsClient.get(audioManifest);
      fileStream = audioFile.openWrite();
      await stream.pipe(fileStream);
      await fileStream.flush();
      await fileStream.close();
      fileStream = null;
    } catch (e, stackTrace) {
      logger.log(
        'Error downloading audio file',
        error: e,
        stackTrace: stackTrace,
      );
      try {
        await fileStream?.close();
      } catch (_) {}
      if (await audioFile.exists()) {
        await audioFile.delete();
      }
      return false;
    }

    // Thumbnail immer mit herunterladen (v5.5): Fallback-Kette
    // highRes -> lowRes -> image/thumbnail -> YouTube-Thumbnail,
    // damit das Cover auch offline sichtbar ist.
    offlineSong['artworkPath'] = await _downloadArtworkWithFallbacks(
      offlineSong,
      ytid,
      artworkPath,
    );

    offlineSong['audioPath'] = audioFile.path;
    offlineSong['audioBitrateKbps'] = audioBitrateKbps;
    offlineSong['audioCodec'] = audioCodec;
    offlineSong['dateAdded'] = DateTime.now().millisecondsSinceEpoch;

    try {
      final existingIndex = userOfflineSongs.value.indexWhere(
        (s) => s['ytid'] == ytid,
      );

      final updatedOfflineSongs = List.from(userOfflineSongs.value);
      if (existingIndex != -1) {
        updatedOfflineSongs[existingIndex] = offlineSong;
      } else {
        updatedOfflineSongs.add(offlineSong);
      }
      userOfflineSongs.value = updatedOfflineSongs;

      unawaited(
        addOrUpdateData<List>(
          'userNoBackup',
          'offlineSongs',
          userOfflineSongs.value,
        ),
      );

      unawaited(cacheSponsorBlockSegments(ytid));
    } catch (e, st) {
      logger.log(
        'Error updating global offline songs list',
        error: e,
        stackTrace: st,
      );
    }

    return true;
  } catch (e, stackTrace) {
    logger.log('Error making song offline', error: e, stackTrace: stackTrace);
    return false;
  }
}


Future<String?> _downloadArtworkWithFallbacks(
  Map<String, dynamic> song,
  String ytid,
  String artworkPath,
) async {
  final candidates = <String>{
    for (final key in ['highResImage', 'lowResImage', 'image', 'thumbnail'])
      if (song[key]?.toString().trim().isNotEmpty ?? false)
        song[key].toString().trim(),
    'https://i.ytimg.com/vi/$ytid/maxresdefault.jpg',
    'https://i.ytimg.com/vi/$ytid/hqdefault.jpg',
  };
  for (final url in candidates) {
    if (!url.startsWith('http')) continue;
    try {
      final file = await _downloadAndSaveArtworkFile(url, artworkPath);
      if (file != null && await file.exists() && await file.length() > 0) {
        return artworkPath;
      }
    } catch (e) {
      logger.log('Artwork download failed for $ytid ($url)', error: e);
    }
  }
  return null;
}

Future<void> _deleteFileIfExists(File file, String errorDescription) async {
  try {
    if (await file.exists()) {
      await file.delete(recursive: true);
    }
  } catch (e, stackTrace) {
    logger.log(
      'Error deleting $errorDescription',
      error: e,
      stackTrace: stackTrace,
    );
  }
}

Future<bool> removeSongFromOffline(dynamic songId) async {
  try {
    final audioPath = FilePaths.getAudioPath(songId);
    final artworkPath = FilePaths.getArtworkPath(songId);

    await Future.wait([
      _deleteFileIfExists(File(audioPath), 'audio file'),
      _deleteFileIfExists(File(artworkPath), 'artwork file'),
    ]);

    try {
      userOfflineSongs.value = List.from(userOfflineSongs.value)
        ..removeWhere((song) => song['ytid'] == songId);
      unawaited(
        addOrUpdateData<List>(
          'userNoBackup',
          'offlineSongs',
          userOfflineSongs.value,
        ),
      );
    } catch (e, st) {
      logger.log(
        'Error updating offline songs registry after removal',
        error: e,
        stackTrace: st,
      );
    }

    return true;
  } catch (e, stackTrace) {
    logger.log(
      'Error removing song from offline storage',
      error: e,
      stackTrace: stackTrace,
    );
    return false;
  }
}

const _sponsorCallSpacing = Duration(seconds: 1);
Future<void> _sponsorSerialChain = Future.value();

/// Runs SponsorBlock lookups one at a time, spaced out, so that a playlist
/// download finishing several songs at once does not fire them all together.
Future<T> _sponsorSerialCall<T>(Future<T> Function() action) {
  final result = _sponsorSerialChain.then((_) => action());
  _sponsorSerialChain = result
      .then((_) {}, onError: (_) {})
      .then((_) => Future<void>.delayed(_sponsorCallSpacing));
  return result;
}

/// Stores the SponsorBlock segments of a downloaded song next to the download
/// itself, so they last exactly as long as it does: they are not backed up,
/// they never expire, and removing the song removes them.
///
/// Looked up once per song: a stored result — including a confirmed empty one —
/// is never fetched again.
Future<void> cacheSponsorBlockSegments(String ytid) async {
  try {
    if (isLocalSongId(ytid)) return;
    if (getOfflineSongByYtid(ytid)['sponsorSegments'] != null) return;

    // Two attempts, spaced out by the queue above; a failure stores nothing so
    // it is not mistaken for a confirmed "no segments", and is looked up again
    // the next time the song plays.
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final segments = await _sponsorSerialCall(
          () => _fetchSkipSegments(ytid),
        );
        await _storeSponsorBlockSegments(ytid, segments);
        return;
      } catch (_) {
        continue;
      }
    }
  } catch (e, stackTrace) {
    logger.log(
      'Error caching sponsor block for $ytid',
      error: e,
      stackTrace: stackTrace,
    );
  }
}

Future<void> _storeSponsorBlockSegments(
  String ytid,
  List<Map<String, int>> segments,
) async {
  final index = userOfflineSongs.value.indexWhere((s) => s['ytid'] == ytid);
  // The song was removed while the lookup was in flight.
  if (index == -1) return;

  final updatedOfflineSongs = List.from(userOfflineSongs.value);
  updatedOfflineSongs[index] = {
    ...Map<String, dynamic>.from(updatedOfflineSongs[index] as Map),
    'sponsorSegments': segments,
  };
  userOfflineSongs.value = updatedOfflineSongs;
  await addOrUpdateData<List>(
    'userNoBackup',
    'offlineSongs',
    userOfflineSongs.value,
  );
}

/// The stored segments of a downloaded song, or null when it has none stored
/// yet. An empty list means the song was looked up and has no segments.
List<Map<String, int>>? getCachedSponsorBlockSegments(String ytid) {
  final stored = getOfflineSongByYtid(ytid)['sponsorSegments'];
  if (stored is! List) return null;
  return [for (final segment in stored) Map<String, int>.from(segment as Map)];
}

Future<File?> _downloadAndSaveArtworkFile(String url, String filePath) async {
  try {
    final response = await ProxyManager().getProxiedResponse(Uri.parse(url));

    if (response.statusCode == 200) {
      final file = File(filePath);
      await file.parent.create(recursive: true);
      await file.writeAsBytes(response.bodyBytes);

      // Validate that the file was actually written
      if (await file.exists() && await file.length() > 0) {
        return file;
      } else {
        logger.log('Artwork file was not written properly: $filePath');
        return null;
      }
    } else {
      logger.log(
        'Failed to download file. Status code: ${response.statusCode}',
      );
    }
  } catch (e, stackTrace) {
    logger.log(
      'Error downloading and saving file',
      error: e,
      stackTrace: stackTrace,
    );
  }

  return null;
}

const recentlyPlayedSongsLimit = 100;

/// Updates the recently played list and listening count for [songId].
///
/// When [songFallback] is provided, its metadata is used to seed the history
/// entry if the song has never been played before. This avoids a network
/// request when registering offline songs whose metadata is already available
/// locally (e.g. from [userOfflineSongs]).
Future<void> updateRecentlyPlayed(dynamic songId, {Map? songFallback}) async {
  if (isLocalSongId(songId)) return;
  try {
    final now = DateTime.now();

    if (userRecentlyPlayed.value.isNotEmpty &&
        userRecentlyPlayed.value[0]['ytid'] == songId) {
      final updatedList = List.from(userRecentlyPlayed.value);
      final existing = Map.from(updatedList[0] as Map);
      existing['listeningCount'] = (existing['listeningCount'] ?? 0) + 1;
      existing['lastPlayed'] = now;
      updatedList[0] = existing;
      userRecentlyPlayed.value = updatedList;
      unawaited(
        addOrUpdateData<List>(
          'user',
          'recentlyPlayedSongs',
          userRecentlyPlayed.value,
        ),
      );
      return;
    }

    final existingIndex = userRecentlyPlayed.value.indexWhere(
      (song) => song['ytid'] == songId,
    );

    final updatedList = List.from(userRecentlyPlayed.value);

    if (existingIndex == -1 && updatedList.length >= recentlyPlayedSongsLimit) {
      updatedList.removeLast();
    }

    if (existingIndex != -1) {
      final song = Map.from(updatedList.removeAt(existingIndex) as Map);
      song['listeningCount'] = (song['listeningCount'] ?? 0) + 1;
      song['lastPlayed'] = now;
      updatedList.insert(0, song);
    } else {
      final dynamic fetchedSongDetails = songFallback != null
          ? Map<String, dynamic>.from(songFallback)
          : await getSongDetails(0, songId);

      if (fetchedSongDetails is! Map) {
        logger.log('Failed to update recently played: invalid song details');
        return;
      }

      final newSongDetails = Map<String, dynamic>.from(fetchedSongDetails);
      newSongDetails['ytid'] ??= songId;
      newSongDetails['listeningCount'] = 1;
      newSongDetails['lastPlayed'] = now;
      updatedList.insert(0, newSongDetails);
    }

    userRecentlyPlayed.value = updatedList;
    unawaited(
      addOrUpdateData<List>(
        'user',
        'recentlyPlayedSongs',
        userRecentlyPlayed.value,
      ),
    );
  } catch (e, stackTrace) {
    logger.log(
      'Error updating recently played',
      error: e,
      stackTrace: stackTrace,
    );
  }
}

Future<void> removeFromRecentlyPlayed(dynamic songId) async {
  if (userRecentlyPlayed.value.any((song) => song['ytid'] == songId)) {
    userRecentlyPlayed.value = List.from(userRecentlyPlayed.value)
      ..removeWhere((song) => song['ytid'] == songId);
    unawaited(
      addOrUpdateData<List>(
        'user',
        'recentlyPlayedSongs',
        userRecentlyPlayed.value,
      ),
    );
  }
}
