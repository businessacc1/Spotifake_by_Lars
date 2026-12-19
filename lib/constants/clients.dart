import 'package:youtube_explode_dart/youtube_explode_dart.dart';

/// Clients tried in order - the next one is used only if the previous fails
final fallbackClients = [
  YoutubeApiClient.visionOs,
  YoutubeApiClient.ios,
  YoutubeApiClient.android,
  YoutubeApiClient.webEmbedded,
];

// Client that produced the stream URL of each song, so playback can
// send the matching headers. This is only a legacy fallback: callers
// that resolve a URL should carry the header snapshot that belongs
// to that exact URL (see ResolvedSongStream), because this map can
// be overwritten by a concurrent fetch for the same song.
final Map<String, YoutubeApiClient> _songClients = {};

int _clientRotation = 0;

/// Call after a stream URL failed to play: the next manifest lookup starts
/// with a different client instead of minting the same failing URL again.
void rotateStreamClients() => _clientRotation++;

/// A manifest plus the client that minted its stream URLs. The pair
/// must travel together: googlevideo.com can answer HTTP 403 when
/// the playback headers belong to a different client than the URL.
class StreamManifestResult {
  const StreamManifestResult({required this.manifest, required this.client});

  final StreamManifest manifest;
  final YoutubeApiClient client;
}

Future<StreamManifestResult> getManifestWithFallback(
  YoutubeExplode yt,
  String songId, {
  required Duration timeout,
}) async {
  Object? lastError;
  StackTrace? lastStack;

  final orderedClients = [
    for (var i = 0; i < fallbackClients.length; i++)
      fallbackClients[(_clientRotation + i) % fallbackClients.length],
  ];
  // Gesamt-Deadline ueber alle Clients, sonst summieren sich die
  // Einzel-Timeouts bei totem Netz auf Minuten.
  final deadline = DateTime.now().add(const Duration(seconds: 30));
  for (final client in orderedClients) {
    final remaining = deadline.difference(DateTime.now());
    if (remaining < const Duration(seconds: 2)) break;
    try {
      final manifest = await yt.videos.streams
          .getManifest(songId, ytClients: [client])
          .timeout(remaining < timeout ? remaining : timeout);
      if (manifest.audioOnly.isEmpty) {
        throw VideoUnavailableException('No audio streams for "$songId"');
      }
      // Deliberately no _songClients write here: validation/proxy
      // probes mint URLs nobody plays, and overwriting the map
      // would break the headers of a URL already handed out.
      // Registration happens where a URL is actually used/cached.
      return StreamManifestResult(manifest: manifest, client: client);
    } catch (e, s) {
      lastError = e;
      lastStack = s;
    }
  }

  Error.throwWithStackTrace(lastError!, lastStack!);
}

String? streamClientNameOf(YoutubeApiClient client) =>
    client.payload['context']?['client']?['clientName']?.toString();

YoutubeApiClient? streamClientByName(String? clientName) {
  if (clientName == null) return null;
  for (final client in fallbackClients) {
    if (streamClientNameOf(client) == clientName) return client;
  }
  return null;
}

/// Headers googlevideo.com expects for URLs minted by [client]; a
/// mismatched User-Agent can cause HTTP 403.
Map<String, String> headersForStreamClient(YoutubeApiClient? client) {
  final effective = client ?? fallbackClients.first;
  final userAgent = effective.payload['context']?['client']?['userAgent'];
  return {
    if (userAgent is String) 'user-agent': userAgent,
    for (final entry in effective.headers.entries)
      entry.key: '${entry.value}',
  };
}

/// Legacy lookup by song id. Prefer the header snapshot resolved
/// together with the URL; this map reflects the last registration.
Map<String, String> streamPlaybackHeaders(String? songId) =>
    headersForStreamClient(_songClients[songId]);

/// Name of the client last registered for [songId]'s stream URL.
String? streamClientName(String songId) {
  final client = _songClients[songId];
  return client == null ? null : streamClientNameOf(client);
}

/// Registers the client that minted the URL actually being used or
/// cached for [songId] (legacy header fallback + persistence).
void registerStreamClient(String songId, YoutubeApiClient client) {
  _songClients[songId] = client;
}

void registerStreamClientByName(String songId, String? clientName) {
  final client = streamClientByName(clientName);
  if (client != null) _songClients[songId] = client;
}

/// Restores the minting client for a cached URL (see [streamClientName]).
void restoreStreamClient(String songId, String? clientName) =>
    registerStreamClientByName(songId, clientName);
