import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';
import 'package:http/http.dart' as http;
import 'package:musify/services/audio_service.dart';
import 'package:musify/services/song_name_overrides.dart';
import 'package:path_provider/path_provider.dart';

/// Abschnitt A7: Homescreen-Widget.
///
/// Schreibt Titel/Interpret/Cover/Play-Status des aktuellen Songs ueber das
/// home_widget-Plugin in die SharedPreferences des Android-Widget-Providers
/// (MusifyWidgetProvider.kt) und reagiert auf Klicks im Widget
/// (musify://widget/{open,previous,playpause,next}).
class WidgetService {
  WidgetService._();

  static final WidgetService instance = WidgetService._();

  static const String _androidProvider =
      'com.gokadzev.musify.MusifyWidgetProvider';
  static const String _artworkFileName = 'widget_artwork.jpg';

  MusifyAudioHandler? _handler;
  StreamSubscription<MediaItem?>? _mediaSub;
  StreamSubscription<PlaybackState>? _stateSub;
  StreamSubscription<Uri?>? _clickSub;
  bool _initialized = false;
  bool _updateInFlight = false;
  bool _updateQueued = false;

  Future<void> init(MusifyAudioHandler handler) async {
    if (_initialized) return;
    // Das home_widget-Plugin existiert nur fuer Android.
    if (defaultTargetPlatform != TargetPlatform.android) return;
    _initialized = true;
    _handler = handler;

    await HomeWidget.setAppGroupId('group.com.gokadzev.musify');

    _mediaSub = handler.mediaItem.listen((_) => unawaited(_update()));
    _stateSub = handler.playbackState.listen((_) => unawaited(_update()));
    // Renaming/restoring the playing song must reach the widget even
    // if no new MediaItem is emitted for it.
    songNameOverrides.addListener(_onSongNameOverridesChanged);
    _clickSub = HomeWidget.widgetClicked.listen(_handleClick);

    // Falls die App direkt ueber einen Widget-Klick gestartet wurde.
    final initial = await HomeWidget.initiallyLaunchedFromHomeWidget();
    if (initial != null) {
      unawaited(_handleClick(initial));
    }

    await _update();
  }

  void _onSongNameOverridesChanged() => unawaited(_update());

  Future<void> dispose() async {
    songNameOverrides.removeListener(_onSongNameOverridesChanged);
    await _mediaSub?.cancel();
    await _stateSub?.cancel();
    await _clickSub?.cancel();
    _mediaSub = null;
    _stateSub = null;
    _clickSub = null;
    _handler = null;
    _initialized = false;
  }

  Future<void> _handleClick(Uri? uri) async {
    final handler = _handler;
    if (uri == null || handler == null) return;
    if (uri.scheme != 'musify' || uri.host != 'widget') return;
    if (uri.pathSegments.isEmpty) return;

    switch (uri.pathSegments.first) {
      case 'previous':
        await handler.skipToPrevious();
      case 'next':
        await handler.skipToNext();
      case 'playpause':
        if (handler.playbackState.value.playing) {
          await handler.pause();
        } else {
          await handler.play();
        }
      case 'open':
        // App ist bereits im Vordergrund, nichts weiter zu tun.
        break;
    }
  }

  Future<void> _update() async {
    // playbackState fires constantly during playback; coalesce bursts
    // into one trailing update instead of overlapping widget writes
    // (and artwork downloads) racing each other.
    if (_updateInFlight) {
      _updateQueued = true;
      return;
    }
    _updateInFlight = true;
    try {
      do {
        _updateQueued = false;
        await _writeWidgetData();
      } while (_updateQueued);
    } finally {
      _updateInFlight = false;
    }
  }

  Future<void> _writeWidgetData() async {
    final handler = _handler;
    if (handler == null) return;

    final item = handler.mediaItem.value;
    final playing = handler.playbackState.value.playing;
    final ytid = item?.extras?['ytid'];

    await HomeWidget.saveWidgetData(
      'title',
      item == null ? 'Musify' : displaySongTitle(ytid, item.title),
    );
    await HomeWidget.saveWidgetData(
      'artist',
      item == null ? '' : displaySongArtist(ytid, item.artist ?? ''),
    );
    await HomeWidget.saveWidgetData('playing', playing);
    await HomeWidget.saveWidgetData(
      'artworkPath',
      await _cacheArtwork(item?.artUri),
    );
    await HomeWidget.updateWidget(qualifiedAndroidName: _androidProvider);
  }

  /// Laedt das Cover lokal herunter, damit das Widget es ohne Netzwerk
  /// anzeigen kann. Liefert null, wenn kein Cover verfuegbar ist.
  Future<String?> _cacheArtwork(Uri? artUri) async {
    try {
      if (artUri == null) return null;
      final dir = await getApplicationSupportDirectory();
      final file = File('${dir.path}/$_artworkFileName');

      if (artUri.scheme == 'http' || artUri.scheme == 'https') {
        final response = await http.get(artUri);
        if (response.statusCode == 200) {
          await file.writeAsBytes(response.bodyBytes);
          return file.path;
        }
      } else {
        final source = File.fromUri(artUri);
        if (await source.exists()) {
          await source.copy(file.path);
          return file.path;
        }
      }
    } catch (_) {
      // Cover optional - bei Fehler ohne Cover weitermachen.
    }
    return null;
  }
}
