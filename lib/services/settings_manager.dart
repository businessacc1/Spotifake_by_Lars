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

import 'dart:ui' show PlatformDispatcher;

import 'package:audio_service/audio_service.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/screens/playlist_page.dart';
import 'package:musify/screens/user_songs_page.dart';
import 'package:musify/services/local_files_service.dart';

// Preferences

final playNextSongAutomatically = ValueNotifier<bool>(
  Hive.box('settings').get('playNextSongAutomatically', defaultValue: true),
);

// Dynamic (Material You) accent color is always enabled.
final useSystemColor = ValueNotifier<bool>(false);

final usePureBlackColor = ValueNotifier<bool>(
  Hive.box('settings').get('usePureBlackColor', defaultValue: false),
);

final offlineMode = ValueNotifier<bool>(
  Hive.box('settings').get('offlineMode', defaultValue: false),
);

final wrappedEnabled = ValueNotifier<bool>(
  Hive.box('settings').get('wrappedEnabled', defaultValue: true),
);

final sponsorBlockSupport = ValueNotifier<bool>(
  Hive.box('settings').get('sponsorBlockSupport', defaultValue: false),
);

final externalRecommendations = ValueNotifier<bool>(
  Hive.box('settings').get('externalRecommendations', defaultValue: false),
);

final useProxy = ValueNotifier<bool>(
  Hive.box('settings').get('useProxy', defaultValue: false),
);

// Audio quality is fixed to high.
final audioQualitySetting = ValueNotifier<String>('high');

final showAudioQualityBadge = ValueNotifier<bool>(
  Hive.box('settings').get('showAudioQualityBadge', defaultValue: false),
);

final syncedLyricsEnabled = ValueNotifier<bool>(
  Hive.box('settings').get('syncedLyricsEnabled', defaultValue: true),
);

List<double> _readEqualizerGains() {
  final raw = Hive.box('settings')
      .get('equalizerBandGains', defaultValue: const <dynamic>[]);

  if (raw is List) {
    return raw.map((value) => value is num ? value.toDouble() : 0.0).toList();
  }

  return <double>[];
}

final equalizerEnabled = ValueNotifier<bool>(
  Hive.box('settings').get('equalizerEnabled', defaultValue: false),
);

final equalizerBandGains = ValueNotifier<List<double>>(_readEqualizerGains());

/// Band layout (center frequencies + dB range) of the device equalizer.
///
/// The live Android effect only reports this once an audio source is
/// loaded, so the layout is cached in Hive the first time it is known.
/// Until then [fallback] (the typical 5-band Android layout) is assumed,
/// which keeps the sliders usable before any song has played; the real
/// layout replaces it on playback and the UI adapts via the notifier.
class EqualizerBandMetadata {
  const EqualizerBandMetadata({
    required this.frequencies,
    required this.minDecibels,
    required this.maxDecibels,
  });

  final List<double> frequencies;
  final double minDecibels;
  final double maxDecibels;

  int get bandCount => frequencies.length;

  static const fallback = EqualizerBandMetadata(
    frequencies: [60, 230, 910, 3600, 14000],
    minDecibels: -15,
    maxDecibels: 15,
  );
}

EqualizerBandMetadata _readEqualizerBandMetadata() {
  final settings = Hive.box('settings');
  final rawFrequencies = settings.get(
    'equalizerBandFrequencies',
    defaultValue: const <dynamic>[],
  );
  final minDecibels = settings.get('equalizerMinDecibels');
  final maxDecibels = settings.get('equalizerMaxDecibels');

  if (rawFrequencies is List &&
      rawFrequencies.isNotEmpty &&
      rawFrequencies.every((value) => value is num && value > 0) &&
      minDecibels is num &&
      maxDecibels is num &&
      maxDecibels > minDecibels) {
    return EqualizerBandMetadata(
      frequencies: rawFrequencies
          .map((value) => (value as num).toDouble())
          .toList(),
      minDecibels: minDecibels.toDouble(),
      maxDecibels: maxDecibels.toDouble(),
    );
  }

  return EqualizerBandMetadata.fallback;
}

final equalizerBandMetadata = ValueNotifier<EqualizerBandMetadata>(
  _readEqualizerBandMetadata(),
);

// Crossfade settings: duration in seconds (0 = disabled).
final crossfadeEnabled = ValueNotifier<bool>(
  Hive.box('settings').get('crossfadeEnabled', defaultValue: false),
);

final crossfadeDurationSeconds = ValueNotifier<int>(
  Hive.box('settings').get('crossfadeDurationSeconds', defaultValue: 10),
);

// Anzahl naechster Songs, die vorgeladen werden sollen (UI-Setting,
// Playback-Logik nutzt es noch nicht).
final preloadCount = ValueNotifier<int>(
  Hive.box('settings').get('preloadCount', defaultValue: 3),
);

// Sport-Modus: Playlist (ytid), die der Sport-Button auf der
// Startseite abspielt. null = noch keine gewaehlt.
final sportPlaylistId = ValueNotifier<String?>(
  Hive.box('settings').get('sportPlaylistId')?.toString(),
);

// Sport-Modus: App, die nach dem Playlist-Start geoeffnet wird
// (v5.3.0 Punkt 15). Preset-ID aus sportAppOptions (sport_mode.dart),
// 'none' = keine App, 'custom' = eigene Eingabe unten.
// Standard bleibt Strava wie bisher.
final sportAppId = ValueNotifier<String>(
  Hive.box('settings').get('sportAppId', defaultValue: 'strava')?.toString() ??
      'strava',
);

// Eigene Sport-App: Deep-Link-URL (mit ://) oder Android-Paketname.
final sportAppCustom = ValueNotifier<String>(
  Hive.box('settings').get('sportAppCustom', defaultValue: '')?.toString() ??
      '',
);

// Battery saver: reduces background activity and prefers pure-black UI
// (OLED-friendly). All playback features (preload, crossfade, EQ) stay on.
final batterySaverEnabled = ValueNotifier<bool>(
  Hive.box('settings').get('batterySaverEnabled', defaultValue: false),
);

// No language picker: follow the system language, German or English.
Locale languageSetting =
    PlatformDispatcher.instance.locale.languageCode == 'de'
    ? const Locale('de')
    : const Locale('en');

// Theme always follows the system setting (ThemeMode.system).
int themeModeSetting = 0;

String playlistSortSetting = Hive.box('settings')
    .get('playlistSortType', defaultValue: PlaylistSortType.default_.name);

String offlineSortSetting = Hive.box('settings')
    .get('offlineSortType', defaultValue: OfflineSortType.default_.name);

// Spotifree accent is fixed to #02CD41; migrate the old amber/sky defaults
// that earlier versions stored on the device.
Color primaryColorSetting = const Color(0xFF02CD41);

final shuffleNotifier = ValueNotifier<bool>(
  Hive.box('settings').get('shuffleEnabled', defaultValue: false),
);

final repeatNotifier = ValueNotifier<AudioServiceRepeatMode>(
  AudioServiceRepeatMode.values[Hive.box('settings')
      .get('repeatMode', defaultValue: 0)],
);

final localSyncEnabled = ValueNotifier<bool>(
  Hive.box('settings').get('localSyncEnabled', defaultValue: false),
);

final localSyncAutomatic = ValueNotifier<bool>(
  Hive.box('settings').get('localSyncAutomatic', defaultValue: true),
);

final localSyncLastSyncedAt = ValueNotifier<DateTime?>(
  _readDateTimeSetting('localSyncLastSyncedAt'),
);

bool _readShowLocalFiles(Box settings) =>
    settings.get('showLocalFiles', defaultValue: localFiles.value.isNotEmpty);

final showLocalFiles = ValueNotifier<bool>(
  _readShowLocalFiles(Hive.box('settings')),
);

// Non-storage notifiers

var sleepTimerNotifier = ValueNotifier<Duration?>(null);

// Server-Notifiers

final announcementURL = ValueNotifier<String?>(null);

DateTime? _readDateTimeSetting(String key) =>
    DateTime.tryParse(Hive.box('settings').get(key)?.toString() ?? '');

void reloadSettingsFromStorage() {
  final settings = Hive.box('settings');

  playNextSongAutomatically.value = settings.get(
    'playNextSongAutomatically',
    defaultValue: false,
  );
  useSystemColor.value = false;
  usePureBlackColor.value = settings.get(
    'usePureBlackColor',
    defaultValue: false,
  );
  offlineMode.value = settings.get('offlineMode', defaultValue: false);
  wrappedEnabled.value = settings.get('wrappedEnabled', defaultValue: true);
  sponsorBlockSupport.value = settings.get(
    'sponsorBlockSupport',
    defaultValue: false,
  );
  externalRecommendations.value = settings.get(
    'externalRecommendations',
    defaultValue: false,
  );
  useProxy.value = settings.get('useProxy', defaultValue: false);
  showLocalFiles.value = _readShowLocalFiles(settings);
  audioQualitySetting.value = 'high';
  showAudioQualityBadge.value = settings.get(
    'showAudioQualityBadge',
    defaultValue: false,
  );
  syncedLyricsEnabled.value = settings.get(
    'syncedLyricsEnabled',
    defaultValue: true,
  );
  equalizerEnabled.value = settings.get(
    'equalizerEnabled',
    defaultValue: false,
  );
  equalizerBandGains.value = _readEqualizerGains();
  equalizerBandMetadata.value = _readEqualizerBandMetadata();
  crossfadeEnabled.value = settings.get(
    'crossfadeEnabled',
    defaultValue: false,
  );
  crossfadeDurationSeconds.value = settings.get(
    'crossfadeDurationSeconds',
    defaultValue: 10,
  );
  preloadCount.value = settings.get('preloadCount', defaultValue: 3);
  batterySaverEnabled.value = settings.get(
    'batterySaverEnabled',
    defaultValue: false,
  );
  sportPlaylistId.value = settings.get('sportPlaylistId')?.toString();
  sportAppId.value =
      settings.get('sportAppId', defaultValue: 'strava')?.toString() ??
      'strava';
  sportAppCustom.value =
      settings.get('sportAppCustom', defaultValue: '')?.toString() ?? '';

  // Theme mode stays on system and language stays on English.
  themeModeSetting = 0;

  final restoredPlaylistSort = settings.get(
    'playlistSortType',
    defaultValue: PlaylistSortType.default_.name,
  );
  if (restoredPlaylistSort is String) {
    playlistSortSetting = restoredPlaylistSort;
  }

  final restoredOfflineSort = settings.get(
    'offlineSortType',
    defaultValue: OfflineSortType.default_.name,
  );
  if (restoredOfflineSort is String) {
    offlineSortSetting = restoredOfflineSort;
  }

  final restoredAccentColor = settings.get(
    'accentColor',
    defaultValue: 0xFF02CD41,
  );
  if (restoredAccentColor is int) {
    // Migrate old amber/sky defaults stored by earlier versions.
    primaryColorSetting =
        (restoredAccentColor == 0xffffb300 ||
                restoredAccentColor == 0xff91cef4)
            ? const Color(0xFF02CD41)
            : Color(restoredAccentColor);
  }

  shuffleNotifier.value = settings.get('shuffleEnabled', defaultValue: false);
  final restoredRepeatIndex = settings.get('repeatMode', defaultValue: 0);
  if (restoredRepeatIndex is int &&
      restoredRepeatIndex >= 0 &&
      restoredRepeatIndex < AudioServiceRepeatMode.values.length) {
    repeatNotifier.value = AudioServiceRepeatMode.values[restoredRepeatIndex];
  }

  localSyncEnabled.value = settings.get(
    'localSyncEnabled',
    defaultValue: false,
  );
  localSyncAutomatic.value = settings.get(
    'localSyncAutomatic',
    defaultValue: true,
  );

  localSyncLastSyncedAt.value = _readDateTimeSetting('localSyncLastSyncedAt');
}
