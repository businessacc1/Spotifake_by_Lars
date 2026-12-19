import 'package:youtube_explode_dart/youtube_explode_dart.dart';

/// Clients tried in order - the next one is used only if the previous fails
final fallbackClients = [
  YoutubeApiClient.visionOs,
  YoutubeApiClient.ios,
  YoutubeApiClient.android,
  YoutubeApiClient.webEmbedded,
];

// Client that produced the stream URL of each song, so playback can send
// the matching headers.
final Map<String, YoutubeApiClient> _songClients = {};

int _clientRotation = 0;

/// Call after a stream URL failed to play: the next manifest lookup starts
/// with a different client instead of minting the same failing URL again.
void rotateStreamClients() => _clientRotation++;

Future<StreamManifest> getManifestWithFallback(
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
      _songClients[songId] = client;
      return manifest;
    } catch (e, s) {
      lastError = e;
      lastStack = s;
    }
  }

  Error.throwWithStackTrace(lastError!, lastStack!);
}

/// Headers googlevideo.com expects for URLs minted by the client that served
/// [songId]; a mismatched User-Agent can cause HTTP 403.
Map<String, String> streamPlaybackHeaders(String? songId) {
  final client = _songClients[songId] ?? fallbackClients.first;
  final userAgent = client.payload['context']?['client']?['userAgent'];
  return {
    if (userAgent is String) 'user-agent': userAgent,
    for (final entry in client.headers.entries) entry.key: '${entry.value}',
  };
}

/// Name of the client that minted [songId]'s stream URL, for persisting
/// alongside cached URLs so headers still match after an app restart.
String? streamClientName(String songId) =>
    _songClients[songId]?.payload['context']?['client']?['clientName']
        ?.toString();

/// Restores the minting client for a cached URL (see [streamClientName]).
void restoreStreamClient(String songId, String? clientName) {
  if (clientName == null) return;
  final orderedClients = [
    for (var i = 0; i < fallbackClients.length; i++)
      fallbackClients[(_clientRotation + i) % fallbackClients.length],
  ];
  for (final client in orderedClients) {
    if (client.payload['context']?['client']?['clientName'] == clientName) {
      _songClients[songId] = client;
      return;
    }
  }
}
