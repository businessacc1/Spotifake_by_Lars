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

import 'package:material_ui/material_ui.dart';

class PlaylistSliverAppBar extends StatelessWidget {
  const PlaylistSliverAppBar({
    super.key,
    required this.title,
    required this.artwork,
    this.leading,
  });

  final String title;
  final Widget artwork;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.sizeOf(context);

    return SliverAppBar(
      leading: leading,
      pinned: true,
      // v5.3.0 (Punkt 20): deckend schwarzer Hintergrund, damit der
      // gepinnte Titel beim Scrollen lesbar bleibt und keine Songs
      // durchscheinen. Das globale appBarTheme ist transparent, daher
      // hier explizit opak schwarz (kein Glas/Alpha), ohne Surface-Tint
      // oder Schatten, der die Farbe beim Scrollen veraendern wuerde.
      // Vordergrund/Titel/Icons weiss, sonst waeren sie im hellen
      // Theme (dunkles onSurface) auf Schwarz unlesbar; iconTheme
      // explizit, weil das Theme-iconTheme foregroundColor schlaegt.
      backgroundColor: Colors.black,
      foregroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      iconTheme: const IconThemeData(color: Colors.white),
      actionsIconTheme: const IconThemeData(color: Colors.white),
      expandedHeight: screenSize.width > screenSize.height ? 380 : 340,
      flexibleSpace: FlexibleSpaceBar(
        centerTitle: true,
        // 1.15 statt 1.35: langer Titel skaliert sonst
        // ueber die Titel-Padding-Kanten hinaus (Overflow).
        expandedTitleScale: 1.15,
        titlePadding: const EdgeInsetsDirectional.only(
          start: 64,
          end: 64,
          bottom: 16,
        ),
        title: Text(
          title,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
            // Weiss auf dem deckend schwarzen Balken (siehe oben),
            // unabhaengig vom Theme lesbar.
            color: Colors.white,
            letterSpacing: 0,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        background: Padding(
          padding: const EdgeInsets.only(top: 56, bottom: 64),
          child: Center(child: artwork),
        ),
      ),
    );
  }
}
