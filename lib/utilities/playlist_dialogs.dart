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

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/common/widgets/glass_widgets.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/theme/liquid_glass.dart';
import 'package:musify/utilities/artwork_provider.dart';
import 'package:musify/utilities/playlist_image_picker.dart';

void showCreatePlaylistDialog(
  BuildContext context, {
  dynamic songToAdd,
  List<dynamic>? songsToAdd,
}) {
  var id = '';
  var customPlaylistName = '';
  var isYouTubeMode = songToAdd == null && songsToAdd == null;
  String? imageUrl;
  String? imageBase64;

  showDialog(
    context: context,
    builder: (BuildContext context) {
      return StatefulBuilder(
        builder: (context, dialogSetState) {
          final colorScheme = Theme.of(context).colorScheme;

          Future<void> _pickImage() async {
            final result = await pickImage();
            if (result != null) {
              dialogSetState(() {
                imageBase64 = result;
                imageUrl = null;
              });
            }
          }

          Widget _imagePreview() {
            return buildImagePreview(
              imageBase64: imageBase64,
              imageUrl: imageUrl,
            );
          }

          return GlassAlertDialog(
            icon: LiquidGlassContainer(
              radius: 28,
              color: colorScheme.surfaceContainerHigh,
              opacity: 1.0,
              padding: const EdgeInsets.all(16),
              child: Icon(
                FluentIcons.add_24_filled,
                color: accentGreen,
                size: 32,
              ),
            ),
            title: context.l10n!.addPlaylist,
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (songToAdd == null && songsToAdd == null)
                    LiquidGlassContainer(
                      radius: 16,
                      color: colorScheme.surfaceContainerHigh,
                      opacity: 1.0,
                      padding: const EdgeInsets.all(4),
                      child: Row(
                        children: [
                          Expanded(
                            child: GestureDetector(
                              onTap: () {
                                dialogSetState(() {
                                  isYouTubeMode = true;
                                  id = '';
                                  customPlaylistName = '';
                                  imageUrl = null;
                                  imageBase64 = null;
                                });
                              },
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                                decoration: BoxDecoration(
                                  color: isYouTubeMode
                                      ? accentGreen
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      FluentIcons.globe_20_filled,
                                      size: 20,
                                      color: isYouTubeMode
                                          ? ultraDark
                                          : colorScheme.onSurfaceVariant,
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      'YouTube',
                                      style: TextStyle(
                                        color: isYouTubeMode
                                            ? ultraDark
                                            : colorScheme.onSurfaceVariant,
                                        fontWeight: isYouTubeMode
                                            ? FontWeight.w600
                                            : FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          Expanded(
                            child: GestureDetector(
                              onTap: () {
                                dialogSetState(() {
                                  isYouTubeMode = false;
                                  id = '';
                                  customPlaylistName = '';
                                  imageUrl = null;
                                  imageBase64 = null;
                                });
                              },
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                                decoration: BoxDecoration(
                                  color: !isYouTubeMode
                                      ? accentGreen
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      FluentIcons.person_20_filled,
                                      size: 20,
                                      color: !isYouTubeMode
                                          ? ultraDark
                                          : colorScheme.onSurfaceVariant,
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      context.l10n!.custom,
                                      style: TextStyle(
                                        color: !isYouTubeMode
                                            ? ultraDark
                                            : colorScheme.onSurfaceVariant,
                                        fontWeight: !isYouTubeMode
                                            ? FontWeight.w600
                                            : FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 20),
                  if (isYouTubeMode)
                    TextField(
                      decoration: InputDecoration(
                        labelText: context.l10n!.youtubePlaylistLinkOrId,
                        prefixIcon: Icon(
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
                          borderSide: BorderSide(color: accentGreen, width: 2),
                        ),
                        filled: true,
                        fillColor: colorScheme.surfaceContainerHigh,
                      ),
                      onChanged: (value) {
                        id = value;
                      },
                    )
                  else ...[
                    TextField(
                      decoration: InputDecoration(
                        labelText: context.l10n!.customPlaylistName,
                        prefixIcon: Icon(
                          FluentIcons.text_field_20_regular,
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
                          borderSide: BorderSide(color: accentGreen, width: 2),
                        ),
                        filled: true,
                        fillColor: colorScheme.surfaceContainerHigh,
                      ),
                      autofocus: true,
                      onChanged: (value) {
                        customPlaylistName = value;
                      },
                    ),
                    if (imageBase64 == null) ...[
                      const SizedBox(height: 12),
                      TextField(
                        decoration: InputDecoration(
                          labelText: context.l10n!.customPlaylistImgUrl,
                          prefixIcon: Icon(
                            FluentIcons.image_20_regular,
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
                            borderSide: BorderSide(color: accentGreen, width: 2),
                          ),
                          filled: true,
                          fillColor: colorScheme.surfaceContainerHigh,
                        ),
                        onChanged: (value) {
                          imageUrl = value;
                          imageBase64 = null;
                          dialogSetState(() {});
                        },
                      ),
                    ],
                    const SizedBox(height: 12),
                    if (imageUrl == null) ...[
                      buildImagePickerRow(
                        context,
                        _pickImage,
                        imageBase64 != null,
                      ),
                      _imagePreview(),
                    ],
                  ],
                ],
              ),
            ),
            actions: [
              GlassDialogAction.outlined(
                label: context.l10n!.cancel,
                onPressed: () => Navigator.pop(context),
              ),
              GlassDialogAction.filled(
                label: context.l10n!.add,
                onPressed: () async {
                  if (isYouTubeMode && id.isNotEmpty) {
                    final result = await addUserPlaylist(id, context);
                    if (context.mounted) GlassInfoSnackBar.show(context, message: result);
                    if (!context.mounted) return;
                    Navigator.pop(context);
                  } else if (!isYouTubeMode && customPlaylistName.isNotEmpty) {
                    final (result, newPlaylistId) = createCustomPlaylist(
                      customPlaylistName.trim(),
                      imageBase64 ?? imageUrl,
                      context,
                    );
                    if (songToAdd != null) {
                      if (context.mounted) {
                        final addResult = addSongInCustomPlaylist(
                          context,
                          newPlaylistId,
                          songToAdd,
                        );
                        GlassSuccessSnackBar.show(context, message: addResult);
                      }
                    } else if (songsToAdd != null && songsToAdd.isNotEmpty) {
                      if (context.mounted) {
                        final addResult = addSongsInCustomPlaylist(
                          context,
                          newPlaylistId,
                          songsToAdd,
                        );
                        GlassSuccessSnackBar.show(context, message: addResult);
                      }
                    } else {
                      if (context.mounted) GlassInfoSnackBar.show(context, message: result);
                    }
                    if (!context.mounted) return;
                    Navigator.pop(context);
                  } else {
                    GlassErrorSnackBar.show(
                      context,
                      message: '${context.l10n!.provideIdOrNameError}.',
                    );
                  }
                },
                // icon removed
                // duplicate label removed
              ),
            ],
          );
        },
      );
    },
  );
}

/// "Zu Playlist hinzufuegen" (v5.2): nur die einzelnen Playlists,
/// sonst nichts. Keine Suche, keine Buttons, kein Erstellen, keine
/// Ordner-Kopfzeilen (Ordner-Playlists stehen flach in der Liste),
/// kein Chevron. Geschlossen wird per Tippen ausserhalb oder
/// Zurueck-Geste. Der Dialog ist deckend (ultraDarkElevated).
void showAddToPlaylistDialog(
  BuildContext context, {
  dynamic song,
  List<dynamic>? songs,
}) {
  // Alle eigenen Playlists flach sammeln: zuerst die ohne Ordner,
  // dann die aus Ordnern, per ytid dedupliziert. Playlists ohne
  // ytid koennen nichts aufnehmen und werden ausgelassen.
  final playlists = <Map>[];
  final seenIds = <String>{};
  void collect(dynamic playlist) {
    if (playlist is! Map) return;
    final id = playlist['ytid']?.toString().trim() ?? '';
    if (id.isEmpty || !seenIds.add(id)) return;
    playlists.add(playlist);
  }

  for (final playlist in getPlaylistsNotInFolders()) {
    collect(playlist);
  }
  for (final folder in userPlaylistFolders.value) {
    final folderPlaylists = folder['playlists'];
    if (folderPlaylists is List) {
      for (final playlist in folderPlaylists) {
        collect(playlist);
      }
    }
  }

  final outerContext = context;
  showDialog(
    context: context,
    builder: (BuildContext context) {
      final colorScheme = Theme.of(context).colorScheme;
      final isLight = Theme.of(context).brightness == Brightness.light;

      // v5.5: Einzelner Song = Toggle pro Playlist, Dialog bleibt
      // offen, Song kann in mehreren Playlists sein / entfernt werden.
      void addTo(Map playlist, void Function(void Function()) setState) {
        if (song != null) {
          final songId = song['ytid']?.toString();
          final playlistId = playlist['ytid']?.toString() ?? '';
          if (songInCustomPlaylist(playlistId, songId)) {
            final ok = removeSongFromCustomPlaylistById(
              playlistId,
              Map<String, dynamic>.from(song as Map),
            );
            GlassSuccessSnackBar.show(
              context,
              message: ok
                  ? context.l10n!.songRemoved
                  : context.l10n!.error,
            );
          } else {
            GlassSuccessSnackBar.show(
              context,
              message: addSongInCustomPlaylist(
                context,
                playlist['ytid'],
                song,
              ),
            );
          }
          setState(() {});
          return;
        }
        if (songs != null && songs.isNotEmpty) {
          GlassSuccessSnackBar.show(
            context,
            message:
                addSongsInCustomPlaylist(context, playlist['ytid'], songs),
          );
        }
        Navigator.pop(context);
      }

      return Dialog(
        // Deckend und themeabhaengig: kein Durchscheinen der Seite
        // dahinter, Text im Light-Mode lesbar (A1).
        backgroundColor:
            isLight ? colorScheme.surfaceContainerLow : ultraDarkElevated,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(
          horizontal: 24,
          vertical: 24,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(
            color: isLight ? colorScheme.outlineVariant : glassBorder,
          ),
        ),
        child: Semantics(
          label: context.l10n!.addToPlaylist,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 400,
              maxHeight: MediaQuery.sizeOf(context).height * 0.6,
            ),
            child: playlists.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 28,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          context.l10n!.noCustomPlaylists,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: colorScheme.onSurfaceVariant,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 16),
                        // Leerzustand: direkt Playlist erstellen (A11).
                        FilledButton(
                          onPressed: () {
                            Navigator.pop(context);
                            showCreatePlaylistDialog(
                              outerContext,
                              songToAdd: song,
                              songsToAdd: songs,
                            );
                          },
                          style: FilledButton.styleFrom(
                            backgroundColor: accentGreen,
                            foregroundColor: ultraDark,
                          ),
                          child: Text(
                            context.l10n!.createPlaylist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                : ClipRRect(
                    borderRadius: BorderRadius.circular(24),
                    child: ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      itemCount: playlists.length,
                      separatorBuilder: (_, _) => Divider(
                        height: 1,
                        indent: 76,
                        color:
                            colorScheme.outlineVariant.withValues(alpha: 0.4),
                      ),
                      itemBuilder: (context, index) {
                      final playlist = playlists[index];
                      return StatefulBuilder(
                        builder: (context, setRowState) {
                      final title =
                          playlist['title']?.toString().trim() ?? '';
                      return InkWell(
                        onTap: () => addTo(playlist, setRowState),
                        splashColor: accentGreen.withValues(alpha: 0.12),
                        highlightColor: accentGreen.withValues(alpha: 0.06),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              _playlistArtworkLeading(playlist),
                              const SizedBox(width: 16),
                              Expanded(
                                child: Text(
                                  title.isEmpty
                                      ? context.l10n!.playlist
                                      : title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: colorScheme.onSurface,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 15,
                                  ),
                                ),
                              ),
                              if (song != null)
                                Icon(
                                  songInCustomPlaylist(
                                        playlist['ytid']?.toString(),
                                        song['ytid']?.toString(),
                                      )
                                      ? FluentIcons.subtract_24_filled
                                      : FluentIcons.add_24_regular,
                                  color: accentGreen,
                                ),
                            ],
                          ),
                        ),
                      );
                        },
                      );
                    },
                    ),
                  ),
          ),
        ),
      );
    },
  );
}

Widget _playlistArtworkLeading(dynamic playlist) {
  Widget fallback() => Container(
    width: 44,
    height: 44,
    decoration: BoxDecoration(
      // Deckende Volltonfarbe (surfaceContainerHigh dunkel).
      color: const Color(0xFF2A2A3A),
      borderRadius: BorderRadius.circular(12),
    ),
    child: const Icon(
      FluentIcons.text_bullet_list_24_filled,
      color: accentGreen,
      size: 22,
    ),
  );

  if (playlist is! Map) return fallback();
  final image = playlist['image']?.toString().trim();
  if (image == null || image.isEmpty) return fallback();

  try {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Image(
        image: ArtworkProvider.get(image),
        width: 44,
        height: 44,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback(),
      ),
    );
  } catch (_) {
    return fallback();
  }
}
