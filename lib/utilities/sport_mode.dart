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
 */

import 'dart:async';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/services/data_manager.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/theme/liquid_glass.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:url_launcher/url_launcher.dart';

/// Sport-Modus (v5.2 Zusatz): spielt die in den Einstellungen
/// gewählte Playlist und öffnet danach die gewählte App
/// (v5.3.0 Punkt 15, Standard Strava). Keine OAuth-/API-
/// Integration, nur App-Start per Paketname (Android, nativer
/// Channel in MainActivity) oder Deep Link (url_launcher).

/// Auswahl-Dialog für die Sport-Playlist. Gibt die gewählte
/// Playlist-ID zurück oder null bei Abbruch/keinen Playlists.
Future<String?> showSportPlaylistPicker(BuildContext context) async {
  final playlists = sportSelectablePlaylists();
  if (playlists.isEmpty) {
    showToast(
      context,
      context.l10n!.sportNoPlaylistYet,
      icon: FluentIcons.info_20_regular,
    );
    return null;
  }

  return showDialog<String>(
    context: context,
    builder: (dialogContext) {
      final colorScheme = Theme.of(dialogContext).colorScheme;
      final isLight = Theme.of(dialogContext).brightness == Brightness.light;
      return Dialog(
        // Themeabhaengig deckend, damit Text im Light-Mode lesbar
        // bleibt (A1).
        backgroundColor:
            isLight ? colorScheme.surfaceContainerLow : ultraDarkElevated,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(
            color: isLight ? colorScheme.outlineVariant : glassBorder,
          ),
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 400,
            maxHeight: MediaQuery.sizeOf(dialogContext).height * 0.65,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
                child: Text(
                  dialogContext.l10n!.sportChoosePlaylist,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colorScheme.onSurface,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: playlists.length,
                  separatorBuilder: (_, _) => Divider(
                    height: 1,
                    indent: 20,
                    color: colorScheme.outlineVariant.withValues(alpha: 0.4),
                  ),
                  itemBuilder: (context, index) {
                    final playlist = playlists[index];
                    final id = playlist['ytid']?.toString() ?? '';
                    final title =
                        playlist['title']?.toString().trim() ?? '';
                    final songCount = playlist['list'] is List
                        ? (playlist['list'] as List).length
                        : 0;
                    final selected = id == sportPlaylistId.value;
                    return InkWell(
                      onTap: () => Navigator.pop(dialogContext, id),
                      splashColor: accentGreen.withValues(alpha: 0.12),
                      highlightColor: accentGreen.withValues(alpha: 0.06),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 12,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              FluentIcons.text_bullet_list_24_filled,
                              color: accentGreen,
                              size: 22,
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    title.isEmpty ? 'Playlist' : title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: colorScheme.onSurface,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 15,
                                    ),
                                  ),
                                  if (songCount > 0)
                                    Text(
                                      '$songCount ${dialogContext.l10n!.songs}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: colorScheme.onSurfaceVariant,
                                        fontSize: 13,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            if (selected)
                              const Icon(
                                FluentIcons.checkmark_circle_24_filled,
                                color: accentGreen,
                                size: 22,
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Sport-Playlist speichern (Einstellungen + Startseite).
Future<void> saveSportPlaylist(String? playlistId) async {
  sportPlaylistId.value = playlistId;
  await addOrUpdateData<String?>('settings', 'sportPlaylistId', playlistId);
}

/// Eine vordefinierte Sport-App (v5.3.0 Punkt 15).
/// [deepLinks] werden der Reihe nach versucht, wenn der Start
/// per [packageName] (Android) nicht klappt bzw. auf anderen
/// Plattformen. Deep Links sind nicht auf Geräten verifiziert;
/// der Paket-Start ist auf Android der verlässliche Weg.
class SportAppOption {
  const SportAppOption({
    required this.id,
    required this.name,
    this.deepLinks = const [],
    this.packageName,
  });

  final String id;

  /// Markenname, wird nicht übersetzt.
  final String name;
  final List<String> deepLinks;
  final String? packageName;
}

/// Gängige Apps für den Sport-Modus. Pakete/Schemes stehen auch
/// in den <queries> der AndroidManifest.xml (Android 11+).
const sportAppOptions = <SportAppOption>[
  SportAppOption(
    id: 'strava',
    name: 'Strava',
    deepLinks: ['strava://'],
    packageName: 'com.strava',
  ),
  SportAppOption(
    id: 'tiktok',
    name: 'TikTok',
    deepLinks: ['snssdk1233://'],
    packageName: 'com.zhiliaoapp.musically',
  ),
  SportAppOption(
    id: 'instagram',
    name: 'Instagram',
    deepLinks: ['instagram://app'],
    packageName: 'com.instagram.android',
  ),
  SportAppOption(
    id: 'youtube',
    name: 'YouTube',
    deepLinks: ['vnd.youtube://', 'youtube://'],
    packageName: 'com.google.android.youtube',
  ),
  SportAppOption(
    id: 'spotify',
    name: 'Spotify',
    deepLinks: ['spotify://'],
    packageName: 'com.spotify.music',
  ),
  SportAppOption(
    id: 'whatsapp',
    name: 'WhatsApp',
    deepLinks: ['whatsapp://'],
    packageName: 'com.whatsapp',
  ),
  SportAppOption(
    id: 'snapchat',
    name: 'Snapchat',
    deepLinks: ['snapchat://'],
    packageName: 'com.snapchat.android',
  ),
  SportAppOption(
    id: 'komoot',
    name: 'Komoot',
    deepLinks: ['komoot://'],
    packageName: 'de.komoot.android',
  ),
  SportAppOption(
    id: 'adidas_running',
    name: 'Adidas Running',
    deepLinks: ['runtastic://'],
    packageName: 'com.runtastic.android',
  ),
  SportAppOption(
    id: 'nike_run_club',
    name: 'Nike Run Club',
    deepLinks: ['nrc://'],
    packageName: 'com.nike.plusgps',
  ),
  SportAppOption(
    id: 'garmin_connect',
    name: 'Garmin Connect',
    deepLinks: ['garminconnect://'],
    packageName: 'com.garmin.android.apps.connectmobile',
  ),
];

/// Spezial-IDs neben den Presets: keine App / eigene Eingabe.
const sportAppNoneId = 'none';
const sportAppCustomId = 'custom';

SportAppOption? sportAppById(String id) {
  for (final option in sportAppOptions) {
    if (option.id == id) return option;
  }
  return null;
}

/// Anzeigename der aktuell gewählten Sport-App (Einstellungen,
/// Start-Beschreibung, Fehler-Toast).
String sportAppLabel(BuildContext context) {
  final id = sportAppId.value;
  if (id == sportAppNoneId) return context.l10n!.sportAppNone;
  if (id == sportAppCustomId) {
    final custom = sportAppCustom.value.trim();
    return custom.isEmpty ? context.l10n!.sportAppCustom : custom;
  }
  return sportAppById(id)?.name ?? sportAppOptions.first.name;
}

/// Sport-App speichern (Einstellungen). [custom] nur bei
/// [sportAppCustomId] nötig, sonst bleibt die Eingabe erhalten.
Future<void> saveSportApp(String id, {String? custom}) async {
  sportAppId.value = id;
  await addOrUpdateData<String>('settings', 'sportAppId', id);
  if (custom != null) {
    sportAppCustom.value = custom;
    await addOrUpdateData<String>('settings', 'sportAppCustom', custom);
  }
}

/// Auswahl-Dialog für die Sport-App. Gibt true zurück, wenn eine
/// Auswahl gespeichert wurde (Preset, keine App oder eigene
/// Eingabe), sonst false bei Abbruch.
Future<bool> showSportAppPicker(BuildContext context) async {
  final picked = await showDialog<String>(
    context: context,
    builder: (dialogContext) {
      final colorScheme = Theme.of(dialogContext).colorScheme;
      final isLight = Theme.of(dialogContext).brightness == Brightness.light;
      final l10n = dialogContext.l10n!;
      // Presets + keine App + eigene Eingabe als eine Liste.
      final rows = <({String id, String label, IconData icon})>[
        for (final option in sportAppOptions)
          (
            id: option.id,
            label: option.name,
            icon: FluentIcons.apps_list_24_filled,
          ),
        (
          id: sportAppNoneId,
          label: l10n.sportAppNone,
          icon: FluentIcons.dismiss_circle_24_regular,
        ),
        (
          id: sportAppCustomId,
          label: l10n.sportAppCustom,
          icon: FluentIcons.edit_24_filled,
        ),
      ];
      return Dialog(
        backgroundColor:
            isLight ? colorScheme.surfaceContainerLow : ultraDarkElevated,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(
            color: isLight ? colorScheme.outlineVariant : glassBorder,
          ),
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 400,
            maxHeight: MediaQuery.sizeOf(dialogContext).height * 0.7,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
                child: Text(
                  l10n.sportChooseApp,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colorScheme.onSurface,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: rows.length,
                  separatorBuilder: (_, _) => Divider(
                    height: 1,
                    indent: 20,
                    color: colorScheme.outlineVariant.withValues(alpha: 0.4),
                  ),
                  itemBuilder: (context, index) {
                    final row = rows[index];
                    final selected = row.id == sportAppId.value;
                    final subtitle = row.id == sportAppCustomId &&
                            sportAppCustom.value.trim().isNotEmpty
                        ? sportAppCustom.value.trim()
                        : null;
                    return InkWell(
                      onTap: () => Navigator.pop(dialogContext, row.id),
                      splashColor: accentGreen.withValues(alpha: 0.12),
                      highlightColor: accentGreen.withValues(alpha: 0.06),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 12,
                        ),
                        child: Row(
                          children: [
                            Icon(row.icon, color: accentGreen, size: 22),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    row.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: colorScheme.onSurface,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 15,
                                    ),
                                  ),
                                  if (subtitle != null)
                                    Text(
                                      subtitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: colorScheme.onSurfaceVariant,
                                        fontSize: 13,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            if (selected)
                              const Icon(
                                FluentIcons.checkmark_circle_24_filled,
                                color: accentGreen,
                                size: 22,
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
  if (picked == null || !context.mounted) return false;
  if (picked == sportAppCustomId) {
    final custom = await _showSportAppCustomDialog(context);
    if (custom == null) return false;
    await saveSportApp(sportAppCustomId, custom: custom);
    return true;
  }
  await saveSportApp(picked);
  return true;
}

/// Paketname wie com.strava (mindestens ein Punkt, keine
/// Leerzeichen/Sonderzeichen ausser Punkt und Unterstrich).
final _packageNamePattern = RegExp(
  r'^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)+$',
);

/// Eigene Eingabe prüfen: Deep-Link-URL (mit :// und Scheme)
/// oder Android-Paketname. Gibt die bereinigte Eingabe zurück
/// oder null, wenn ungültig.
String? validateSportAppCustom(String input) {
  final value = input.trim();
  if (value.isEmpty) return null;
  if (value.contains('://')) {
    final uri = Uri.tryParse(value);
    if (uri == null || uri.scheme.isEmpty) return null;
    return value;
  }
  return _packageNamePattern.hasMatch(value) ? value : null;
}

/// Dialog für die eigene App-Eingabe (Deep-Link-URL oder
/// Paketname). Gibt die gültige Eingabe zurück oder null.
Future<String?> _showSportAppCustomDialog(BuildContext context) async {
  final controller = TextEditingController(text: sportAppCustom.value);
  try {
    return await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        final colorScheme = Theme.of(dialogContext).colorScheme;
        final isLight = Theme.of(dialogContext).brightness == Brightness.light;
        final l10n = dialogContext.l10n!;
        var showError = false;
        return StatefulBuilder(
          builder: (context, setState) {
            void submit() {
              final value = validateSportAppCustom(controller.text);
              if (value == null) {
                setState(() => showError = true);
                return;
              }
              Navigator.pop(dialogContext, value);
            }

            return Dialog(
              backgroundColor:
                  isLight ? colorScheme.surfaceContainerLow : ultraDarkElevated,
              surfaceTintColor: Colors.transparent,
              insetPadding:
                  const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
                side: BorderSide(
                  color: isLight ? colorScheme.outlineVariant : glassBorder,
                ),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: SingleChildScrollView(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
                    child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.sportAppCustom,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colorScheme.onSurface,
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: controller,
                        autofocus: true,
                        autocorrect: false,
                        enableSuggestions: false,
                        keyboardType: TextInputType.url,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => submit(),
                        onChanged: (_) {
                          if (showError) setState(() => showError = false);
                        },
                        style: TextStyle(color: colorScheme.onSurface),
                        decoration: InputDecoration(
                          labelText: l10n.sportAppCustomHint,
                          helperText: showError
                              ? null
                              : l10n.sportAppCustomDescription,
                          helperMaxLines: 2,
                          errorText:
                              showError ? l10n.sportAppCustomInvalid : null,
                          errorMaxLines: 3,
                          prefixIcon: const Icon(
                            FluentIcons.link_20_regular,
                            color: accentGreen,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: glassBorder),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: glassBorder),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(
                              color: accentGreen,
                              width: 2,
                            ),
                          ),
                          filled: true,
                          // Deckende Eingabeflaeche im Pop-up.
                          fillColor: colorScheme.surfaceContainerHigh,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            onPressed: () => Navigator.pop(dialogContext),
                            child: Text(l10n.cancel),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            onPressed: submit,
                            child: Text(l10n.confirm),
                          ),
                        ],
                      ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  } finally {
    // Erst nach der Schliess-Animation disposen, sonst nutzt
    // das noch sichtbare TextField einen disposed Controller.
    Future<void>.delayed(
      const Duration(milliseconds: 500),
      controller.dispose,
    );
  }
}

/// Nativer Android-Channel (MainActivity): App per Paketname
/// starten, ohne neue Dependency.
const _sportAppChannel = MethodChannel('spotifree/sport_app');

/// App per Android-Paketname öffnen. false, wenn nicht
/// installiert, keine Launcher-Activity oder kein Android.
Future<bool> _openPackage(String packageName) async {
  try {
    return await _sportAppChannel
            .invokeMethod<bool>('openPackage', {'package': packageName})
            .timeout(const Duration(seconds: 5)) ??
        false;
  } catch (_) {
    // MissingPluginException (kein Android) / PlatformException /
    // Timeout: als nicht geoeffnet werten, Deep-Link-Fallback laeuft.
    return false;
  }
}

/// Deep Link direkt versuchen, ohne canLaunchUrl-Vorprüfung:
/// canLaunchUrl scheitert auf Android 11+ für Schemes ohne
/// <queries>-Eintrag (eigene Eingabe), launchUrl selbst nicht.
/// false heisst: nicht geöffnet (C9).
Future<bool> _tryDeepLink(String url) async {
  try {
    return await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    ).timeout(const Duration(seconds: 5));
  } catch (_) {
    return false;
  }
}

/// Gewählte Sport-App öffnen. true auch bei «keine App»
/// (nichts zu öffnen, kein Fehler-Toast). Musik läuft in
/// jedem Fall weiter.
Future<bool> _openSportApp() async {
  final id = sportAppId.value;
  if (id == sportAppNoneId) return true;
  if (id == sportAppCustomId) {
    final custom = sportAppCustom.value.trim();
    if (custom.isEmpty) return false;
    return custom.contains('://')
        ? _tryDeepLink(custom)
        : _openPackage(custom);
  }
  final option = sportAppById(id) ?? sportAppOptions.first;
  // Android: Paket-Start zuerst (verlässlich, unabhängig vom
  // Deep-Link-Scheme), Deep Links als Fallback/Restplattformen.
  final packageName = option.packageName;
  if (packageName != null && await _openPackage(packageName)) {
    return true;
  }
  for (final deepLink in option.deepLinks) {
    if (await _tryDeepLink(deepLink)) return true;
  }
  return false;
}

bool _sportModeStarting = false;

/// Playlist laden mit Deadline: ein haengender Netzwerk-Fetch darf
/// den Sport-Start (und dessen Guard) nicht fuer immer blockieren.
/// null = Timeout, leere Liste = Playlist wirklich leer/nicht da.
Future<List<Map>?> _loadSportSongsWithTimeout(String playlistId) async {
  try {
    return await loadSportPlaylistSongs(
      playlistId,
    ).timeout(const Duration(seconds: 15));
  } on TimeoutException {
    return null;
  }
}

/// Ob die Sport-Wiedergabe wirklich gestartet ist.
///
/// Nur `hasActivePlayback` genuegt nicht (False-Positive): lief schon
/// vorher ein Song oder lud einer, war das auch dann true, wenn die
/// Sport-Playlist gar nicht gestartet ist - die App oeffnete sich
/// trotzdem. Verifiziert wird deshalb: der aktuelle Queue-Eintrag ist
/// ein neuer Eintrag (nicht einer von vor dem Start; ein Queue-Replace
/// erzeugt neue Song-Maps), er gehoert zur Sport-Playlist und die
/// Wiedergabe ist aktiv.
bool isSportPlaybackStarted({
  required Set<int> previousQueueSongIds,
  required int? currentQueueSongId,
  required String? currentYtid,
  required Set<String> sportYtids,
  required bool hasActivePlayback,
}) {
  if (!hasActivePlayback) return false;
  if (currentQueueSongId == null ||
      previousQueueSongIds.contains(currentQueueSongId)) {
    return false;
  }
  return currentYtid != null && sportYtids.contains(currentYtid);
}

/// Sport-Modus starten: Playlist spielen, dann die gewählte
/// App öffnen. Musik läuft auch weiter, wenn die App fehlt.
Future<void> startSportMode(BuildContext context) async {
  if (_sportModeStarting) return;
  _sportModeStarting = true;
  try {
    await _startSportMode(context);
  } finally {
    _sportModeStarting = false;
  }
}

Future<void> _startSportMode(BuildContext context) async {
  var playlistId = sportPlaylistId.value;
  if (playlistId == null || playlistId.isEmpty) {
    final hadPlaylists = sportSelectablePlaylists().isNotEmpty;
    playlistId = await showSportPlaylistPicker(context);
    if (!context.mounted) return;
    if (playlistId == null) {
      // Bei gar keinen Playlists hat der Picker schon informiert.
      if (hadPlaylists) {
        showToast(
          context,
          context.l10n!.sportNotChosenToast,
          icon: FluentIcons.info_20_regular,
        );
      }
      return;
    }
    await saveSportPlaylist(playlistId);
    if (!context.mounted) return;
  }

  final songs = await _loadSportSongsWithTimeout(playlistId);
  if (!context.mounted) return;
  if (songs == null) {
    showToast(
      context,
      context.l10n!.sportMusicStartFailed,
      icon: FluentIcons.warning_24_regular,
    );
    return;
  }
  if (songs.isEmpty) {
    showToast(
      context,
      context.l10n!.sportPlaylistEmptyRetry,
      icon: FluentIcons.warning_24_regular,
    );
    final picked = await showSportPlaylistPicker(context);
    if (!context.mounted || picked == null) return;
    await saveSportPlaylist(picked);
    if (!context.mounted) return;
    final retrySongs = await _loadSportSongsWithTimeout(picked);
    if (!context.mounted) return;
    if (retrySongs == null) {
      showToast(
        context,
        context.l10n!.sportMusicStartFailed,
        icon: FluentIcons.warning_24_regular,
      );
      return;
    }
    if (retrySongs.isEmpty) {
      showToast(
        context,
        context.l10n!.sportPlaylistEmptyNotStarted,
        icon: FluentIcons.warning_24_regular,
      );
      return;
    }
    await _playSportSongs(context, picked, retrySongs);
    return;
  }

  await _playSportSongs(context, playlistId, songs);
}

Future<void> _playSportSongs(
  BuildContext context,
  String playlistId,
  List<Map> songs,
) async {
  // Ungueltige Songs (ohne ytid) filtern (C10).
  final validSongs = songs
      .where((song) => (song['ytid']?.toString().trim() ?? '').isNotEmpty)
      .toList();
  if (validSongs.isEmpty) {
    showToast(
      context,
      context.l10n!.sportPlaylistEmptyNotStarted,
      icon: FluentIcons.warning_24_regular,
    );
    return;
  }
  // Musik zuerst wirklich starten, App erst danach öffnen:
  // Die Wiedergabe läuft im Hintergrund weiter, auch wenn die
  // App fehlt. Startet die Musik nicht, wird die App nicht
  // geöffnet und der Fehler gezeigt (C10).
  //
  // Der Start laeuft mit Deadline und wird verifiziert statt nur
  // `hasActivePlayback` zu glauben (siehe isSportPlaybackStarted):
  // ein schon laufender/ladender alter Song ist kein Sport-Start,
  // und ein haengender Manifest-Fetch darf den Guard nicht fuer
  // immer blockieren.
  final previousQueueSongIds = {
    for (final song in audioHandler.queueSongs) identityHashCode(song),
  };
  final sportYtids = {
    for (final song in validSongs) song['ytid'].toString().trim(),
  };
  bool musicStarted() {
    final current = audioHandler.currentSong;
    return isSportPlaybackStarted(
      previousQueueSongIds: previousQueueSongIds,
      currentQueueSongId: current == null ? null : identityHashCode(current),
      currentYtid: current?['ytid']?.toString().trim(),
      sportYtids: sportYtids,
      hasActivePlayback: audioHandler.hasActivePlayback,
    );
  }

  var playCompleted = false;
  unawaited(
    audioHandler
        .playPlaylistSong(
          playlist: {
            'title':
                sportPlaylistTitle(playlistId) ?? context.l10n!.sportMode,
            'list': validSongs,
          },
          songIndex: 0,
        )
        .catchError((Object _) {})
        .whenComplete(() => playCompleted = true),
  );
  final deadline = DateTime.now().add(const Duration(seconds: 20));
  var started = musicStarted();
  var pollsAfterCompletion = 0;
  while (!started && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 200));
    if (!context.mounted) return;
    started = musicStarted();
    // Start-Future durch, aber nach kurzer Nachlaufzeit immer noch
    // kein verifizierter Sport-Song aktiv (z. B. nur der alte Song
    // laeuft/lädt weiter): nicht die volle Deadline abwarten.
    if (playCompleted && ++pollsAfterCompletion >= 10) break;
  }
  if (!context.mounted) return;
  final musicStartedVerified = started;
  if (!musicStartedVerified) {
    showToast(
      context,
      context.l10n!.sportMusicStartFailed,
      icon: FluentIcons.warning_24_regular,
    );
    return;
  }
  final appOpened = await _openSportApp();
  if (!context.mounted) return;
  if (!appOpened) {
    showToast(
      context,
      context.l10n!.sportAppNotFound(sportAppLabel(context)),
      icon: FluentIcons.info_20_regular,
    );
  }
}
