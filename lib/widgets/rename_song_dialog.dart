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

import 'package:material_ui/material_ui.dart';
import 'package:musify/common/widgets/glass_widgets.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/theme/liquid_glass.dart';

class RenameSongDialog extends StatefulWidget {
  const RenameSongDialog({
    super.key,
    required this.currentTitle,
    required this.currentArtist,
    required this.onRename,
  });

  final String currentTitle;
  final String currentArtist;
  final Function(String newTitle, String newArtist) onRename;

  @override
  State<RenameSongDialog> createState() => _RenameSongDialogState();
}

class _RenameSongDialogState extends State<RenameSongDialog> {
  late final TextEditingController _titleController;
  late final TextEditingController _artistController;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.currentTitle);
    _artistController = TextEditingController(text: widget.currentArtist);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _artistController.dispose();
    super.dispose();
  }

  void _handleRename() {
    final newTitle = _titleController.text.trim();
    // Artist is optional: empty keeps the original artist, so a song
    // can be renamed by title alone.
    final newArtist = _artistController.text.trim();

    if (newTitle.isEmpty) {
      GlassErrorSnackBar.show(
        context,
        message: context.l10n!.fieldsNotEmpty,
        duration: const Duration(seconds: 2),
        // margin removed
      );
      return;
    }

    widget.onRename(newTitle, newArtist);
    if (context.mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return GlassAlertDialog(
      icon: const Icon(Icons.edit),
      title: context.l10n!.renameSong,
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LiquidGlassContainer(
              radius: 12,
              // Deckende Eingabeflaeche im Pop-up, kein Glas/Alpha.
              color: colorScheme.surfaceContainerHigh,
              opacity: 1.0,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: TextField(
                controller: _titleController,
                decoration: InputDecoration(
                  labelText: context.l10n!.name,
                  labelStyle: TextStyle(color: colorScheme.onSurfaceVariant),
                  // Nur eine Textbox: der LiquidGlassContainer ist die
                  // sichtbare Box. Das Theme setzt sonst filled:true
                  // plus Outline-enabled/focusedBorder, was eine zweite
                  // Box im Container zeichnen wuerde; border:none allein
                  // schaltet die nicht ab.
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                ),
                style: TextStyle(color: colorScheme.onSurface),
              ),
            ),
            const SizedBox(height: 12),
            LiquidGlassContainer(
              radius: 12,
              // Deckende Eingabeflaeche im Pop-up, kein Glas/Alpha.
              color: colorScheme.surfaceContainerHigh,
              opacity: 1.0,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: TextField(
                controller: _artistController,
                decoration: InputDecoration(
                  labelText: context.l10n!.artist,
                  labelStyle: TextStyle(color: colorScheme.onSurfaceVariant),
                  // Nur eine Textbox: der LiquidGlassContainer ist die
                  // sichtbare Box. Das Theme setzt sonst filled:true
                  // plus Outline-enabled/focusedBorder, was eine zweite
                  // Box im Container zeichnen wuerde; border:none allein
                  // schaltet die nicht ab.
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                ),
                style: TextStyle(color: colorScheme.onSurface),
              ),
            ),
          ],
        ),
      ),
      actions: [
        GlassDialogAction.outlined(
          label: context.l10n!.cancel,
          onPressed: () => Navigator.of(context).pop(),
        ),
        GlassDialogAction.filled(
          label: context.l10n!.confirm,
          onPressed: _handleRename,
        ),
      ],
    );
  }
}
