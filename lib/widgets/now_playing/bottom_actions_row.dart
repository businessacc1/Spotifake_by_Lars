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

import 'package:audio_service/audio_service.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/common/widgets/glass_bottom_sheet.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/local_files_service.dart';
import 'package:musify/services/playlist_download_service.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/mediaitem.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/utilities/playlist_dialogs.dart';
import 'package:musify/widgets/queue_list_view.dart';
import 'package:musify/widgets/song_rename_menu.dart';

class BottomActionsRow extends StatefulWidget {
  const BottomActionsRow({
    super.key,
    required this.metadata,
    required this.iconSize,
    required this.isLargeScreen,
    required this.lyricsController,
  });
  final MediaItem metadata;
  final double iconSize;
  final bool isLargeScreen;
  final dynamic lyricsController;

  @override
  State<BottomActionsRow> createState() => _BottomActionsRowState();
}

class _BottomActionsRowState extends State<BottomActionsRow> {
  late final ValueNotifier<bool> _songOfflineStatus;

  // v5.3 (Punkt 11): Queue-Button leuchtet, solange das
  // Queue-Sheet offen ist.
  bool _queueOpen = false;
  String? get audioId => widget.metadata.extras?['ytid']?.toString();
  bool get isLiveStream => widget.metadata.extras?['isLive'] == true;
  bool get isLocalFile => isLocalSongId(audioId);

  @override
  void initState() {
    super.initState();
    _songOfflineStatus = ValueNotifier<bool>(isSongAlreadyOffline(audioId));
    userOfflineSongs.addListener(_syncOfflineStatus);
  }

  void _syncOfflineStatus() {
    final newStatus = isSongAlreadyOffline(audioId);
    if (_songOfflineStatus.value != newStatus) {
      _songOfflineStatus.value = newStatus;
    }
  }

  @override
  void didUpdateWidget(BottomActionsRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldAudioId = oldWidget.metadata.extras?['ytid']?.toString();
    if (oldAudioId != audioId) {
      _songOfflineStatus.value = isSongAlreadyOffline(audioId);
    }
  }

  @override
  void dispose() {
    userOfflineSongs.removeListener(_syncOfflineStatus);
    _songOfflineStatus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n!; // ignore: unnecessary_null_checks

    final screenWidth = MediaQuery.sizeOf(context).width;
    final responsiveIconSize = screenWidth < 360
        ? widget.iconSize * 0.85
        : widget.iconSize;

    return StreamBuilder<List<Map>>(
      stream: audioHandler.queueAsMapStream,
      builder: (context, snapshot) {

        final actions = <Widget>[
          if (!isLiveStream && !isLocalFile)
            _buildDownloadButton(
              context: context,
              size: responsiveIconSize,
            ),
          if (!offlineMode.value && !isLiveStream && !isLocalFile)
            _buildAddButton(context, responsiveIconSize),
          _buildShuffleButton(context, responsiveIconSize),
          if (!isLiveStream && (audioId?.isNotEmpty ?? false))
            _toolButton(
              icon: FluentIcons.edit_24_regular,
              activeIcon: FluentIcons.edit_24_filled,
              isActive: false,
              size: responsiveIconSize,
              tooltip: l10n.renameSong,
              onPressed: () => handleSongRenameMenuAction(
                context: context,
                value: songRenameMenuValue,
                ytid: audioId!,
                title: widget.metadata.title,
                artist: widget.metadata.artist ?? '',
              ),
            ),
          // Queue-Button nur mobil: auf grossen Bildschirmen ist die
          // Queue daneben sichtbar (B6).
          if (!widget.isLargeScreen)
            _toolButton(
              icon: FluentIcons.apps_list_24_regular,
              activeIcon: FluentIcons.apps_list_24_filled,
              isActive: _queueOpen,
              size: responsiveIconSize,
              tooltip: l10n.queue,
              onPressed: () => unawaited(_showQueue(context)),
            ),
        ];

        // Mit vier Buttons ist die Pille auf schmalen Geraeten
        // (<360dp) mit 28dp Abstand zu breit: 4 Buttons a ca. 40dp
        // + 3*28 Abstand + 38dp Padding/Rahmen = ca. 282dp, verfuegbar
        // sind aber nur Breite minus 40dp Seitenpadding. Darum dort
        // 18dp Abstand (ca. 252dp gesamt), sonst unveraendert 28dp.
        // Abstand und Innenpadding gestaffelt, damit die Pille auch
        // auf sehr schmalen Geraeten (<320dp) passt (B2).
        final actionGap = screenWidth < 320
            ? 8.0
            : screenWidth < 360
            ? 18.0
            : screenWidth < 400
            ? 22.0
            : 28.0;
        final pillPadding = screenWidth < 320
            ? 10.0
            : screenWidth < 360
            ? 14.0
            : 18.0;

        return Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Container(
              // Vertikal 4 statt 6 (v5.2): Pille ist 48dp hoch
              // (Icon-Button 38 + 2*4 Padding + 2*1 Rahmen) und gibt
              // 4dp an die Flaeche darueber ab, damit Bogen und
              // Play-Button tiefer sitzen koennen, ohne die Pille
              // zu beruehren.
              padding: EdgeInsets.symmetric(
                horizontal: pillPadding,
                vertical: 4,
              ),
              decoration: BoxDecoration(
                color: const Color(0x1F02CD41),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: const Color(0x6602CD41)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < actions.length; i++) ...[
                    if (i > 0) SizedBox(width: actionGap),
                    actions[i],
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }


  /// Oeffnet die bestehende Warteschlangen-Ansicht als deckendes
  /// Bottom-Sheet im App-Look. Die QueueWidget-Bottom-Sheet-Variante
  /// markiert den aktuellen (und naechsten) Song, scrollt zum
  /// aktuellen Song und springt per Tippen zu einem Song
  /// (audioHandler.skipToSong) und schliesst sich dabei.
  Future<void> _showQueue(BuildContext context) async {
    setState(() => _queueOpen = true);
    await GlassBottomSheet.show<void>(
      context: context,
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
      child: const QueueWidget(isBottomSheet: true),
    );
    if (mounted) setState(() => _queueOpen = false);
  }

  Widget _buildShuffleButton(BuildContext context, double size) {
    return ValueListenableBuilder<bool>(
      valueListenable: shuffleNotifier,
      builder: (_, value, __) {
        return _toolButton(
          icon: FluentIcons.arrow_shuffle_off_24_regular,
          activeIcon: FluentIcons.arrow_shuffle_24_filled,
          isActive: value,
          size: size,
          tooltip: context.l10n!.shuffle,
          onPressed: () {
            audioHandler.setShuffleMode(
              value
                  ? AudioServiceShuffleMode.none
                  : AudioServiceShuffleMode.all,
            );
          },
        );
      },
    );
  }

  /// Plus ist aktiv (leuchtend), wenn der Song schon in einer
  /// eigenen Playlist liegt (inkl. Ordner-Playlists).
  Widget _buildAddButton(BuildContext context, double size) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        userCustomPlaylists,
        userPlaylistFolders,
        currentQueuePlaylistId,
      ]),
      builder: (_, __) {
        // v5.5: Läuft eine eigene Playlist und ist der Song drin,
        // Minus zum Entfernen aus genau dieser Playlist. Sonst Plus
        // öffnet den Toggle-Dialog (mehrere Playlists möglich).
        final sourceId = currentQueuePlaylistId.value;
        final inSource = songInCustomPlaylist(sourceId, audioId);
        return _toolButton(
          icon: inSource
              ? FluentIcons.subtract_24_regular
              : FluentIcons.add_24_regular,
          activeIcon: inSource
              ? FluentIcons.subtract_24_filled
              : FluentIcons.add_24_filled,
          isActive: inSource || _isInAnyCustomPlaylist(),
          size: size,
          tooltip: inSource
              ? context.l10n!.removeFromPlaylist
              : context.l10n!.addToPlaylist,
          onPressed: () {
            if (inSource && sourceId != null) {
              final ok = removeSongFromCustomPlaylistById(
                sourceId,
                mediaItemToMap(widget.metadata),
              );
              showToast(
                context,
                ok ? context.l10n!.songRemoved : context.l10n!.error,
              );
            } else {
              showAddToPlaylistDialog(
                context,
                song: mediaItemToMap(widget.metadata),
              );
            }
          },
        );
      },
    );
  }

  bool _isInAnyCustomPlaylist() {
    final id = audioId;
    if (id == null || id.isEmpty) return false;
    bool containsSong(dynamic playlist) {
      if (playlist is! Map) return false;
      final songs = playlist['list'];
      if (songs is! List) return false;
      return songs.any(
        (song) => song is Map && song['ytid']?.toString() == id,
      );
    }

    if (userCustomPlaylists.value.any(containsSong)) return true;
    for (final folder in userPlaylistFolders.value) {
      final playlists = folder['playlists'];
      if (playlists is List && playlists.any(containsSong)) return true;
    }
    return false;
  }

  /// Download state at a glance: spinner while downloading (button
  /// disabled, so a tap cannot toggle/remove mid-download), filled
  /// green checkmark once downloaded, plain download arrow otherwise.
  Widget _buildDownloadButton({
    required BuildContext context,
    required double size,
  }) {
    return ValueListenableBuilder<Set<String>>(
      valueListenable: downloadingSongIds,
      builder: (_, downloadingIds, __) {
        final isDownloading =
            audioId != null && downloadingIds.contains(audioId);
        return ValueListenableBuilder<bool>(
          valueListenable: _songOfflineStatus,
          builder: (_, isDownloaded, __) {
            return _toolButton(
              icon: FluentIcons.arrow_download_24_regular,
              activeIcon: FluentIcons.checkmark_24_filled,
              // Download laeuft oder fertig = aktiv/leuchtend.
              isActive: isDownloading || isDownloaded,
              size: size,
              tooltip: isDownloaded
                  ? context.l10n!.removeOffline
                  : context.l10n!.makeOffline,
              busyIcon: isDownloading
                  ? SizedBox(
                      width: size * 0.85,
                      height: size * 0.85,
                      child: const CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: Color(0xFF052E12),
                      ),
                    )
                  : null,
              onPressed: audioId == null || isDownloading
                  ? null
                  : () => _toggleOffline(
                      _songOfflineStatus,
                      audioId,
                      widget.metadata,
                    ),
            );
          },
        );
      },
    );
  }

  /// Gemeinsamer Tool-Button der Pille (v5.3, Punkt 11):
  /// Aktiv = gefuellter Kreis in #02CD41 mit Glow und dunklem,
  /// gefuelltem Icon, deutlich sichtbar. Inaktiv = gedaempftes
  /// Weiss (60%) ohne Hintergrund. Geometrie unveraendert
  /// (Icon + 2*8 Padding = 38dp bei 22dp Icon, Pille bleibt
  /// 48dp hoch), nur Farbe/Hintergrund/Glow wechseln animiert.
  Widget _toolButton({
    required IconData icon,
    IconData? activeIcon,
    required bool isActive,
    required double size,
    String? tooltip,
    Widget? busyIcon,
    required VoidCallback? onPressed,
  }) {
    final iconColor = isActive
        ? const Color(0xFF052E12)
        : onPressed == null
        ? const Color(0x8CFFFFFF)
        // Inaktiv heller (85% statt 60% Weiss), damit z. B.
        // das Download-Icon ueber hellem Cover lesbar bleibt.
        : const Color(0xD9FFFFFF);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: isActive ? const Color(0xFF02CD41) : Colors.transparent,
        boxShadow: isActive
            ? const [
                BoxShadow(color: Color(0x3302CD41), blurRadius: 8),
              ]
            : const [],
      ),
      child: IconButton(
        icon:
            busyIcon ??
            Icon(isActive ? (activeIcon ?? icon) : icon, color: iconColor),
        iconSize: size,
        tooltip: tooltip,
        style: IconButton.styleFrom(
          backgroundColor: Colors.transparent,
          disabledBackgroundColor: Colors.transparent,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: const CircleBorder(),
          padding: const EdgeInsets.all(8),
        ),
        onPressed: onPressed,
      ),
    );
  }

}

Future<void> _toggleOffline(
  ValueNotifier<bool> status,
  String? audioId,
  MediaItem metadata,
) async {
  final originalValue = status.value;
  // No optimistic flip: while downloading, downloadingSongIds drives
  // the spinner; the checkmark appears only once the song is really
  // in userOfflineSongs (synced via listener) or removed from it.

  try {
    final bool success;
    if (originalValue) {
      success =
          !(audioId == null) &&
          await OfflinePlaylistService().removeSongFromOfflineAndResync(
            audioId,
          );
    } else {
      success = await makeSongOffline(mediaItemToMap(metadata));
    }
    _setStatusSafely(status, success ? !originalValue : originalValue);
  } catch (e) {
    _setStatusSafely(status, originalValue);
    logger.log('Error toggling offline status', error: e);
  }
}


void _setStatusSafely(ValueNotifier<bool> status, bool value) {
  try {
    status.value = value;
  } catch (_) {
    // Notifier already disposed (player closed during download toggle).
  }
}
