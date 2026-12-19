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

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/services/common_services.dart';
import 'package:musify/services/song_name_overrides.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/widgets/popup_menu_item.dart';
import 'package:musify/widgets/rename_song_dialog.dart';

/// Menu values for the rename entries, shared by every song menu
/// (song lists, queue, local files, player) so renaming behaves the
/// same everywhere.
const songRenameMenuValue = 'rename_song';
const songRestoreNameMenuValue = 'restore_song_name';

/// Rename entry (always, for any song with an id) plus a restore entry
/// when the song currently carries a user-chosen name.
List<PopupMenuEntry<String>> buildSongRenameMenuItems({
  required BuildContext context,
  required ColorScheme colorScheme,
  required String ytid,
}) {
  if (ytid.isEmpty) return const [];
  return [
    buildPopupMenuItem<String>(
      value: songRenameMenuValue,
      icon: FluentIcons.edit_24_regular,
      label: context.l10n!.renameSong,
      colorScheme: colorScheme,
    ),
    if (hasSongNameOverride(ytid))
      buildPopupMenuItem<String>(
        value: songRestoreNameMenuValue,
        icon: FluentIcons.arrow_undo_24_regular,
        label: context.l10n!.restoreSongName,
        colorScheme: colorScheme,
      ),
  ];
}

/// Handles [songRenameMenuValue]/[songRestoreNameMenuValue].
/// Returns true if [value] was one of them. [title]/[artist] are the
/// song's stored (possibly original) name; the dialog starts from the
/// currently displayed name.
Future<bool> handleSongRenameMenuAction({
  required BuildContext context,
  required String value,
  required String ytid,
  required String title,
  required String artist,
  VoidCallback? onRenamed,
}) async {
  if (ytid.isEmpty) return false;
  switch (value) {
    case songRenameMenuValue:
      await showDialog<void>(
        context: context,
        builder: (_) => RenameSongDialog(
          currentTitle: displaySongTitle(ytid, title),
          currentArtist: displaySongArtist(ytid, artist),
          onRename: (newTitle, newArtist) {
            unawaited(
              _rename(
                context,
                ytid: ytid,
                newTitle: newTitle,
                newArtist: newArtist,
                currentTitle: displaySongTitle(ytid, title),
                currentArtist: displaySongArtist(ytid, artist),
                onRenamed: onRenamed,
              ),
            );
          },
        ),
      );
      return true;
    case songRestoreNameMenuValue:
      try {
        final restored = await restoreSongNameEverywhere(ytid);
        if (restored && context.mounted) {
          showToast(context, context.l10n!.settingChangedMsg);
          onRenamed?.call();
        }
      } catch (e, stackTrace) {
        logger.log(
          'Error restoring song name',
          error: e,
          stackTrace: stackTrace,
        );
        if (context.mounted) showToast(context, context.l10n!.error);
      }
      return true;
    default:
      return false;
  }
}

Future<void> _rename(
  BuildContext context, {
  required String ytid,
  required String newTitle,
  required String newArtist,
  required String currentTitle,
  required String currentArtist,
  VoidCallback? onRenamed,
}) async {
  try {
    await renameSongEverywhere(
      ytid: ytid,
      newTitle: newTitle,
      newArtist: newArtist,
      currentTitle: currentTitle,
      currentArtist: currentArtist,
    );
    if (context.mounted) {
      showToast(context, context.l10n!.settingChangedMsg);
      onRenamed?.call();
    }
  } catch (e, stackTrace) {
    logger.log('Error renaming song', error: e, stackTrace: stackTrace);
    if (context.mounted) showToast(context, context.l10n!.error);
  }
}
