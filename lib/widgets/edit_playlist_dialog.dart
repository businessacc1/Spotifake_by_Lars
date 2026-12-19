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
import 'package:musify/theme/liquid_glass.dart';
import 'package:musify/utilities/playlist_image_picker.dart';

class EditPlaylistDialog extends StatefulWidget {
  const EditPlaylistDialog({super.key, required this.playlistData});

  final Map playlistData;

  @override
  State<EditPlaylistDialog> createState() => _EditPlaylistDialogState();
}

class _EditPlaylistDialogState extends State<EditPlaylistDialog> {
  late TextEditingController _titleController;
  String? _existingImage;
  String? _imageBase64;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(
      text: widget.playlistData['title'],
    );
    final image = widget.playlistData['image'] as String?;
    _existingImage = image;
    _imageBase64 = (image != null && image.startsWith('data:')) ? image : null;
  }

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    final result = await pickImage();
    if (result != null) {
      setState(() => _imageBase64 = result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    Widget _imagePreview() {
      return buildImagePreview(
        imageBase64: _imageBase64,
        imageUrl: _imageBase64 == null ? _existingImage : null,
      );
    }

    return GlassAlertDialog(
      icon: const Icon(Icons.music_note),
      title: context.l10n!.editPlaylist,
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            LiquidGlassContainer(
              radius: 12,
              // Deckende Eingabeflaeche im Pop-up, kein Glas/Alpha.
              color: colorScheme.surfaceContainerHigh,
              opacity: 1.0,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: TextField(
                controller: _titleController,
                decoration: InputDecoration(
                  labelText: context.l10n!.customPlaylistName,
                  prefixIcon: Icon(
                    FluentIcons.text_field_20_regular,
                    color: colorScheme.onSurfaceVariant,
                  ),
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
              ),
            ),
            const SizedBox(height: 12),
            buildImagePickerRow(context, _pickImage, _imageBase64 != null),
            _imagePreview(),
          ],
        ),
      ),
      actions: [
        GlassDialogAction.outlined(
          label: context.l10n!.cancel,
          onPressed: () => Navigator.pop(context),
        ),
        GlassDialogAction.filled(
          label: context.l10n!.update,
          onPressed: () {
            final newPlaylist = {
              'ytid': widget.playlistData['ytid'],
              'title': _titleController.text,
              'source': widget.playlistData['source'] ?? 'user-created',
              if (_imageBase64 != null)
                'image': _imageBase64
              else if (_existingImage != null)
                'image': _existingImage,
              'list': widget.playlistData['list'],
              if (widget.playlistData['createdAt'] != null)
                'createdAt': widget.playlistData['createdAt'],
            };

            Navigator.pop(context, newPlaylist);
          },
        ),
      ],
    );
  }
}
