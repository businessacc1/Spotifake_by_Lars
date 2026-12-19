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
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/local_files_service.dart';
import 'package:musify/services/playlist_download_service.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/services/song_name_overrides.dart';
import 'package:musify/theme/app_typography.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/utilities/formatter.dart';
import 'package:musify/utilities/playlist_dialogs.dart';
import 'package:musify/utilities/song_radio.dart';
import 'package:musify/widgets/no_artwork_cube.dart';
import 'package:musify/widgets/overflow_menu_button.dart';
import 'package:musify/widgets/popup_menu_item.dart';
import 'package:musify/widgets/song_rename_menu.dart';

List<PopupMenuEntry<String>> _buildSongMenuItems({
  required BuildContext context,
  required ColorScheme colorScheme,
  required ValueListenable<bool> songOfflineStatus,
  required bool showQueueActions,
  required String ytid,
  bool isRecentSong = false,
  bool canRemove = false,
  bool showGoToArtist = false,
  bool showSongRadio = false,
}) {
  final l10n = context.l10n!;
  final playNextText = l10n.playNext;
  final addToQueueText = l10n.addToQueue;
  final removeFromPlaylistText = l10n.removeFromPlaylist;
  final addToPlaylistText = l10n.addToPlaylist;
  final removeFromRecentlyPlayedText = l10n.removeFromRecentlyPlayed;
  final removeOfflineText = l10n.removeOffline;
  final makeOfflineText = l10n.makeOffline;

  return [
    if (showQueueActions)
      buildPopupMenuItem<String>(
        value: 'play_next',
        icon: FluentIcons.receipt_play_24_regular,
        label: playNextText,
        colorScheme: colorScheme,
      ),
    if (showGoToArtist)
      buildPopupMenuItem<String>(
        value: 'go_to_artist',
        icon: FluentIcons.person_24_regular,
        label: l10n.goToArtist,
        colorScheme: colorScheme,
      ),
    if (showQueueActions)
      buildPopupMenuItem<String>(
        value: 'add_to_queue',
        icon: FluentIcons.text_bullet_list_add_24_regular,
        label: addToQueueText,
        colorScheme: colorScheme,
      ),
    if (showSongRadio)
      buildPopupMenuItem<String>(
        value: 'song_radio',
        icon: FluentIcons.sparkle_24_filled,
        label: l10n.startSongRadio,
        colorScheme: colorScheme,
      ),
    // Rename is available for every song, in every list; the chosen
    // name is stored globally (see song_name_overrides.dart).
    ...buildSongRenameMenuItems(
      context: context,
      colorScheme: colorScheme,
      ytid: ytid,
    ),
    if (canRemove)
      buildPopupMenuItem<String>(
        value: 'remove',
        icon: FluentIcons.delete_24_regular,
        label: removeFromPlaylistText,
        colorScheme: colorScheme,
      ),
    if (!offlineMode.value)
      buildPopupMenuItem<String>(
        value: 'add_to_playlist',
        icon: FluentIcons.album_add_24_regular,
        label: addToPlaylistText,
        colorScheme: colorScheme,
      ),
    if (isRecentSong)
      buildPopupMenuItem<String>(
        value: 'remove_from_recents',
        icon: FluentIcons.delete_24_regular,
        label: removeFromRecentlyPlayedText,
        colorScheme: colorScheme,
      ),
    if (!offlineMode.value || songOfflineStatus.value)
      PopupMenuItem<String>(
        value: 'offline',
        child: ValueListenableBuilder<Set<String>>(
          valueListenable: downloadingSongIds,
          builder: (_, downloadingIds, __) {
            final isDownloading = downloadingIds.contains(ytid);
            return ValueListenableBuilder<bool>(
              valueListenable: songOfflineStatus,
              builder: (_, value, __) {
                return Row(
                  children: [
                    if (isDownloading)
                      SizedBox(
                        width: 24,
                        height: 24,
                        child: Center(
                          child: SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: colorScheme.primary,
                            ),
                          ),
                        ),
                      )
                    else
                      Icon(
                        value
                            ? FluentIcons.checkmark_24_filled
                            : FluentIcons.cloud_arrow_down_24_regular,
                        color: colorScheme.primary,
                      ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        value ? removeOfflineText : makeOfflineText,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: colorScheme.onSurface),
                      ),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
  ];
}

Future<void> _handleSongMenuAction({
  required BuildContext context,
  required String value,
  required dynamic song,
  required String ytid,
  required ValueNotifier<bool> songOfflineStatus,
  VoidCallback? onRemove,
  VoidCallback? onRenamed,
}) async {
  switch (value) {
    case 'play_next':
      await audioHandler.playNext(song);
      showToast(
        context,
        context.l10n!.songAdded,
        duration: const Duration(seconds: 1),
      );
      break;
    case 'go_to_artist':
      // Search by the original artist, not a user-chosen display name.
      final artistName =
          songNameOverrideFor(ytid)?['originalArtist']?.trim() ??
          (song is Map ? (song['artist']?.toString().trim() ?? '') : '');
      if (artistName.isEmpty) return;
      unawaited(
        context.push(
          '${NavigationManager.searchPath}/artist/${Uri.encodeComponent(artistName)}',
          extra: {'title': artistName, 'ytid': artistName},
        ),
      );
      break;
    case 'add_to_queue':
      await audioHandler.addToQueue(song);
      showToast(
        context,
        context.l10n!.songAdded,
        duration: const Duration(seconds: 1),
      );
      break;
    case 'song_radio':
      if (song is Map) await startSongRadio(context, song);
      break;
    case 'remove':
      onRemove?.call();
      break;
    case songRenameMenuValue:
    case songRestoreNameMenuValue:
      await handleSongRenameMenuAction(
        context: context,
        value: value,
        ytid: ytid,
        title: song is Map ? (song['title']?.toString() ?? '') : '',
        artist: song is Map ? (song['artist']?.toString() ?? '') : '',
        onRenamed: onRenamed,
      );
      break;
    case 'add_to_playlist':
      showAddToPlaylistDialog(context, song: song);
      break;
    case 'remove_from_recents':
      try {
        await removeFromRecentlyPlayed(ytid);
      } catch (e) {
        logger.log('Error removing from recently played', error: e);
      }
      break;
    case 'offline':
      await _toggleSongOfflineStatus(
        context,
        song,
        ytid,
        songOfflineStatus,
      );
      break;
  }
}

Future<void> _toggleSongOfflineStatus(
  BuildContext context,
  dynamic song,
  String ytid,
  ValueNotifier<bool> songOfflineStatus,
) async {
  // Already downloading (menu, player or playlist download): a second
  // tap must not start a duplicate download.
  if (isSongDownloading(ytid)) return;
  final originalValue = songOfflineStatus.value;

  try {
    final bool success;
    if (originalValue) {
      success = await OfflinePlaylistService().removeSongFromOfflineAndResync(
        ytid,
      );
      if (success && context.mounted) {
        showToast(context, context.l10n!.songRemovedFromOffline);
      }
    } else {
      // Spinner comes from downloadingSongIds, set inside makeSongOffline.
      success = await makeSongOffline(song);
      if (success && context.mounted) {
        showToast(context, context.l10n!.songAddedToOffline);
      }
    }

    if (!success) {
      songOfflineStatus.value = originalValue;
    }
  } catch (e) {
    songOfflineStatus.value = originalValue;
    logger.log('Error toggling offline status', error: e);
    if (context.mounted) {
      showToast(context, context.l10n!.error);
    }
  }
}

class SongBar extends StatefulWidget {
  const SongBar(
    this.song,
    this.clearPlaylist, {
    this.backgroundColor,
    this.showMusicDuration = false,
    this.onPlay,
    this.isRecentSong,
    this.onRemove,
    this.borderRadius = BorderRadius.zero,
    this.showQueueActions = true,
    this.showPlayTime = false,
    this.playlistId,
    this.onRenamed,
    this.rank,
    this.playCount,
    this.barPadding,
    this.onAdd,
    super.key,
  });

  final dynamic song;
  final bool clearPlaylist;
  final Color? backgroundColor;
  final VoidCallback? onRemove;
  final VoidCallback? onPlay;
  final bool? isRecentSong;
  final bool showMusicDuration;
  final bool showPlayTime;
  final BorderRadius borderRadius;

  final bool showQueueActions;
  final String? playlistId;
  final VoidCallback? onRenamed;
  final EdgeInsetsGeometry? barPadding;
  final int? rank;

  /// Play count to show next to the artist, e.g. `1.2B`. Presentation only,
  /// like [rank]: it belongs to where the song is listed, not to the song.
  final String? playCount;

  /// Replaces the trailing overflow menu with an add button when set.
  final VoidCallback? onAdd;

  @override
  State<SongBar> createState() => _SongBarState();
}

class _SongBarState extends State<SongBar> {
  late final ValueNotifier<bool> _songOfflineStatus;
  late String _songTitle;
  late String _songArtist;
  late final String? _artworkPath;
  late final String _lowResImageUrl;
  late final String _ytid;

  @override
  void initState() {
    super.initState();

    // Cache frequently accessed values. Title/artist are the displayed
    // name: a user-chosen rename (song_name_overrides.dart) wins over
    // the stored/original name in the song map.
    _ytid = widget.song['ytid']?.toString() ?? '';
    _songTitle = displaySongTitle(_ytid, widget.song['title'] ?? '');
    _songArtist = displaySongArtist(
      _ytid,
      widget.song['artist']?.toString() ?? '',
    );
    _artworkPath = _firstNonEmptyString([
      widget.song['artworkPath'],
      widget.song['artWorkPath'],
    ]);
    _lowResImageUrl =
        _firstNonEmptyString([
          widget.song['lowResImage'],
          widget.song['image'],
          widget.song['highResImage'],
        ]) ??
        '';

    // Initialize ValueNotifiers only once
    final isOffline = isSongAlreadyOffline(_ytid);
    _songOfflineStatus = ValueNotifier(isOffline);
    userOfflineSongs.addListener(_syncOfflineStatus);
    songNameOverrides.addListener(_syncSongName);
  }

  /// A rename/restore anywhere updates this row immediately, even if
  /// the underlying song map still carries the original name.
  void _syncSongName() {
    final newTitle = displaySongTitle(_ytid, widget.song['title'] ?? '');
    final newArtist = displaySongArtist(
      _ytid,
      widget.song['artist']?.toString() ?? '',
    );
    if (mounted && (_songTitle != newTitle || _songArtist != newArtist)) {
      setState(() {
        _songTitle = newTitle;
        _songArtist = newArtist;
      });
    }
  }

  void _syncOfflineStatus() {
    final newStatus = isSongAlreadyOffline(_ytid);
    if (_songOfflineStatus.value != newStatus) {
      _songOfflineStatus.value = newStatus;
    }
  }

  @override
  void didUpdateWidget(SongBar oldWidget) {
    super.didUpdateWidget(oldWidget);

    // Update cached (displayed) title and artist if they changed
    final newTitle = displaySongTitle(_ytid, widget.song['title'] ?? '');
    final newArtist = displaySongArtist(
      _ytid,
      widget.song['artist']?.toString() ?? '',
    );

    if (_songTitle != newTitle || _songArtist != newArtist) {
      setState(() {
        _songTitle = newTitle;
        _songArtist = newArtist;
      });
    }
  }

  @override
  void dispose() {
    userOfflineSongs.removeListener(_syncOfflineStatus);
    songNameOverrides.removeListener(_syncSongName);
    _songOfflineStatus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // Either the local listening count, or a play count supplied by the
    // caller. Never read off the song itself: the same map travels into the
    // queue, where the artist page counter has no meaning.
    final plays = widget.showPlayTime
        ? _listeningCountLabel()
        : widget.playCount;

    return Material(
      color: widget.backgroundColor ?? colorScheme.surfaceContainerLow,
      borderRadius: widget.borderRadius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _handleSongTap,
        child: Padding(
          padding:
              widget.barPadding ??
              const EdgeInsetsDirectional.symmetric(
                vertical: 10,
                horizontal: 12,
              ),
          child: Row(
            children: [
              if (widget.rank != null) ...[
                SizedBox(
                  width: 28,
                  child: Text(
                    '${widget.rank}',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: colorScheme.primary,
                      fontSize: AppType.sizeBody,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
              ],

              _buildAlbumArt(colorScheme),
              const SizedBox(width: 14),

              Expanded(
                child: _SongInfo(
                  title: _songTitle,
                  artist: _songArtist,
                  plays: plays,
                  colorScheme: colorScheme,
                ),
              ),

              if (widget.onAdd != null)
                IconButton(
                  padding: EdgeInsets.zero,
                  icon: Icon(
                    FluentIcons.add_circle_24_regular,
                    color: colorScheme.primary,
                  ),
                  tooltip: context.l10n!.addToPlaylist,
                  onPressed: widget.onAdd,
                )
              else
                OverflowMenuButton<String>(
                  onSelected: (value) => _handleSongMenuAction(
                    context: context,
                    value: value,
                    song: widget.song,
                    ytid: _ytid,
                    songOfflineStatus: _songOfflineStatus,
                    onRemove: widget.onRemove,
                    onRenamed: widget.onRenamed,
                  ),
                  itemBuilder: (context) =>
                      _buildMenuItems(context, colorScheme),
                ),
            ],
          ),
        ),
      ),
    );
  }

  String? _listeningCountLabel() {
    final count = widget.song['listeningCount'];
    final plays = count is int
        ? count
        : int.tryParse(count?.toString() ?? '') ?? 0;
    return plays > 0 ? '$plays' : null;
  }

  void _handleSongTap() {
    if (widget.onPlay != null) {
      widget.onPlay!();
      return;
    }

    if (widget.clearPlaylist) {
      audioHandler.addPlaylistToQueue([widget.song], replace: true);
    } else {
      audioHandler.playSong(widget.song);
    }
  }

  Widget _buildAlbumArt(ColorScheme colorScheme) {
    const size = 52.0;
    final isDurationAvailable =
        widget.showMusicDuration && widget.song['duration'] != null;

    return ValueListenableBuilder<Set<String>>(
      valueListenable: downloadingSongIds,
      builder: (context, downloadingIds, _) => Stack(
        alignment: Alignment.center,
        children: [
          _ArtworkDisplay(
            lowResImageUrl: _lowResImageUrl,
            artworkPath: _artworkPath,
            size: size,
            isDurationAvailable: isDurationAvailable,
            colorScheme: colorScheme,
            offlineStatus: _songOfflineStatus,
            duration: widget.song['duration'],
          ),
          if (downloadingIds.contains(_ytid))
            Positioned.fill(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: ColoredBox(
                  color: colorScheme.scrim.withValues(alpha: 0.42),
                  child: Center(
                    child: Material(
                      // Deckende Flaeche, Spinner in
                      // kontraststarkem primary.
                      color: colorScheme.surfaceContainerHigh,
                      elevation: 2,
                      shape: const CircleBorder(),
                      child: Padding(
                        padding: const EdgeInsets.all(7),
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: colorScheme.primary,
                            backgroundColor:
                                colorScheme.surfaceContainerHighest,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  List<PopupMenuEntry<String>> _buildMenuItems(
    BuildContext context,
    ColorScheme colorScheme,
  ) {
    return _buildSongMenuItems(
      context: context,
      colorScheme: colorScheme,
      songOfflineStatus: _songOfflineStatus,
      showQueueActions: widget.showQueueActions,
      ytid: _ytid,
      isRecentSong: widget.isRecentSong == true,
      canRemove: widget.onRemove != null,
      showGoToArtist: !offlineMode.value && _songArtist.isNotEmpty,
      showSongRadio:
          widget.showQueueActions &&
          !offlineMode.value &&
          !isLocalSongId(_ytid),
    );
  }
}

class _SongInfo extends StatelessWidget {
  const _SongInfo({
    required this.title,
    required this.artist,
    this.plays,
    required this.colorScheme,
  });

  final String title;
  final String artist;
  final String? plays;
  final ColorScheme colorScheme;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: AppType.sizeListTitle,
            color: colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: 2),
        Row(
          children: [
            Flexible(
              child: Text(
                artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w400,
                  fontSize: AppType.sizeBodySmall,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            if (plays != null && plays!.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  '•',
                  style: TextStyle(
                    fontSize: AppType.sizeBodySmall,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              Icon(
                FluentIcons.headphones_20_filled,
                size: 12,
                color: colorScheme.primary,
              ),
              const SizedBox(width: 3),
              Text(
                plays!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppType.sizeCaption,
                  fontWeight: FontWeight.w600,
                  color: colorScheme.primary,
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

String? _firstNonEmptyString(Iterable<Object?> values) {
  for (final value in values) {
    final stringValue = value?.toString().trim();
    if (stringValue != null && stringValue.isNotEmpty) return stringValue;
  }
  return null;
}

class _OfflineArtwork extends StatelessWidget {
  const _OfflineArtwork({
    required this.artworkPath,
    required this.size,
    required this.colorScheme,
  });

  final String artworkPath;
  final double size;
  final ColorScheme colorScheme;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Stack(
          children: [
            Image.file(
              File(artworkPath),
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) =>
                  NullArtworkWidget(iconSize: 30, size: size),
            ),
            Positioned(
              top: 3,
              right: 3,
              child: _DownloadedBadge(colorScheme: colorScheme),
            ),
          ],
        ),
      ),
    );
  }
}

class _OnlineArtwork extends StatelessWidget {
  const _OnlineArtwork({
    required this.lowResImageUrl,
    required this.size,
    required this.isDurationAvailable,
    required this.colorScheme,
    required this.duration,
    required this.isOffline,
  });

  final String lowResImageUrl;
  final double size;
  final bool isDurationAvailable;
  final ColorScheme colorScheme;
  final dynamic duration;
  final bool isOffline;

  @override
  Widget build(BuildContext context) {
    final isImageSmall = lowResImageUrl.contains('default.jpg');

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          CachedNetworkImage(
            imageUrl: lowResImageUrl,
            width: size,
            height: size,
            fit: BoxFit.cover,
            memCacheWidth: 256,
            memCacheHeight: 256,
            imageBuilder: (context, imageProvider) => ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Stack(
                children: [
                  Image(
                    image: imageProvider,
                    fit: isImageSmall ? BoxFit.fill : BoxFit.cover,
                    width: size,
                    height: size,
                    centerSlice: isImageSmall
                        ? const Rect.fromLTRB(1, 1, 1, 1)
                        : null,
                  ),
                  if (isOffline)
                    Positioned(
                      top: 3,
                      right: 3,
                      child: _DownloadedBadge(colorScheme: colorScheme),
                    ),
                ],
              ),
            ),
            errorWidget: (context, url, error) =>
                NullArtworkWidget(iconSize: 30, size: size),
          ),
          if (isDurationAvailable && !isOffline)
            Positioned(
              bottom: 4,
              right: 4,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.85,
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  formatDuration(duration),
                  style: TextStyle(
                    color: colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                    fontSize: AppType.sizeCaptionSmall,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ArtworkDisplay extends StatelessWidget {
  const _ArtworkDisplay({
    required this.lowResImageUrl,
    required this.artworkPath,
    required this.size,
    required this.isDurationAvailable,
    required this.colorScheme,
    required this.offlineStatus,
    required this.duration,
  });

  final String lowResImageUrl;
  final String? artworkPath;
  final double size;
  final bool isDurationAvailable;
  final ColorScheme colorScheme;
  final ValueListenable<bool> offlineStatus;
  final dynamic duration;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: offlineStatus,
      builder: (_, isOffline, __) {
        if (isOffline && artworkPath != null) {
          return _OfflineArtwork(
            artworkPath: artworkPath!,
            size: size,
            colorScheme: colorScheme,
          );
        }

        return _OnlineArtwork(
          lowResImageUrl: lowResImageUrl,
          size: size,
          isDurationAvailable: isDurationAvailable,
          colorScheme: colorScheme,
          duration: duration,
          isOffline: isOffline,
        );
      },
    );
  }
}

/// Marks a song that is fully downloaded: filled green circle with a
/// checkmark, so "downloaded" reads at a glance in every song list.
class _DownloadedBadge extends StatelessWidget {
  const _DownloadedBadge({required this.colorScheme});

  final ColorScheme colorScheme;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        color: colorScheme.primary,
        shape: BoxShape.circle,
        // Ring trennt das Badge vom Artwork darunter.
        border: Border.all(color: colorScheme.surface, width: 1.5),
      ),
      child: Icon(
        FluentIcons.checkmark_24_filled,
        size: 12,
        // Kontraststark zum Gruen (siehe Theme onPrimary).
        color: colorScheme.onPrimary,
      ),
    );
  }
}
