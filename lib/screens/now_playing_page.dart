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

import 'package:audio_service/audio_service.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/widgets/flip_card.dart';
import 'package:musify/widgets/now_playing/bottom_actions_row.dart';
import 'package:musify/widgets/now_playing/now_playing_artwork.dart';
import 'package:musify/widgets/now_playing/now_playing_controls.dart';
import 'package:musify/widgets/overflow_menu_button.dart';
import 'package:musify/widgets/queue_list_view.dart';
import 'package:musify/widgets/song_rename_menu.dart';

class NowPlayingPage extends StatefulWidget {
  const NowPlayingPage({super.key});

  @override
  State<NowPlayingPage> createState() => _NowPlayingPageState();
}

class _NowPlayingPageState extends State<NowPlayingPage> {
  final _lyricsController = FlipCardController();

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final isLargeScreen = size.width > 800 && size.height > 600;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final screenWidth = size.width;
    final baseIconSize = screenWidth < 360
        ? 36.0
        : screenWidth < 400
        ? 40.0
        : 44.0;
    final miniIconSize = screenWidth < 360 ? 18.0 : 22.0;

    // Akku-Schoner: OLED-sparendes reines Schwarz als Hintergrund in der
    // Now-Playing-Ansicht, spart besonders bei OLED-Displays Energie.
    final backgroundColor = batterySaverEnabled.value
        ? const Color(0xFF000000)
        : colorScheme.surface;

    return Scaffold(
      backgroundColor: backgroundColor,
      body: SafeArea(
        child: GestureDetector(
          onVerticalDragEnd: (details) {
            // Swipe down (oben -> unten) minimiert den Song zurueck zur Mini-Player.
            if (details.primaryVelocity != null &&
                details.primaryVelocity! > 300) {
              if (Navigator.of(context).canPop()) {
                Navigator.of(context).pop();
              }
            }
          },
          child: StreamBuilder<MediaItem?>(
            stream: audioHandler.mediaItem,
            builder: (context, snapshot) {
              if (snapshot.data == null || !snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final metadata = snapshot.data!;
              return Stack(
                children: [
                  if (metadata.artUri != null)
                    Positioned.fill(
                      child: Image.network(
                        metadata.artUri.toString(),
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) =>
                            const SizedBox.shrink(),
                      ),
                    ),
                  const Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Color(0x33070A05),
                            Color(0xE6070A05),
                          ],
                          stops: [0.25, 0.82],
                        ),
                      ),
                    ),
                  ),
                  Column(
                children: [
                  _buildAppBar(context, colorScheme, metadata),
                  Expanded(
                    child: isLargeScreen
                        ? _DesktopLayout(
                            metadata: metadata,
                            size: size,
                            adjustedIconSize: baseIconSize,
                            adjustedMiniIconSize: miniIconSize,
                            lyricsController: _lyricsController,
                          )
                        : _MobileLayout(
                            metadata: metadata,
                            size: size,
                            adjustedIconSize: baseIconSize,
                            adjustedMiniIconSize: miniIconSize,
                            isLargeScreen: isLargeScreen,
                            lyricsController: _lyricsController,
                          ),
                  ),
                  ],
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildAppBar(
    BuildContext context,
    ColorScheme colorScheme,
    MediaItem metadata,
  ) {
    final ytid = metadata.extras?['ytid']?.toString() ?? '';
    final isLive = metadata.extras?['isLive'] == true;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: Row(
        children: [
          IconButton(
            iconSize: 26,
            icon: const Icon(FluentIcons.chevron_down_24_regular),
            style: IconButton.styleFrom(
              backgroundColor: colorScheme.surfaceContainerHighest,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: () => Navigator.pop(context),
          ),
          const Spacer(),
          // Song menu for the playing song: rename / restore name.
          if (!isLive && ytid.isNotEmpty)
            OverflowMenuButton<String>(
              color: Colors.white,
              onSelected: (value) => handleSongRenameMenuAction(
                context: context,
                value: value,
                ytid: ytid,
                title: metadata.title,
                artist: metadata.artist ?? '',
              ),
              itemBuilder: (context) => buildSongRenameMenuItems(
                context: context,
                colorScheme: colorScheme,
                ytid: ytid,
              ),
            ),
        ],
      ),
    );
  }
}

class _DesktopLayout extends StatelessWidget {
  const _DesktopLayout({
    required this.metadata,
    required this.size,
    required this.adjustedIconSize,
    required this.adjustedMiniIconSize,
    required this.lyricsController,
  });
  final MediaItem metadata;
  final Size size;
  final double adjustedIconSize;
  final double adjustedMiniIconSize;
  final FlipCardController lyricsController;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              children: [
                const SizedBox(height: 16),
                Expanded(
                  flex: 5,
                  child: Center(
                    child: NowPlayingArtwork(
                      size: size,
                      metadata: metadata,
                      lyricsController: lyricsController,
                    ),
                  ),
                ),
                if (!(metadata.extras?['isLive'] ?? false))
                  Expanded(
                    flex: 4,
                    child: NowPlayingControls(
                      size: size,
                      audioId: metadata.extras?['ytid'],
                      adjustedIconSize: adjustedIconSize,
                      adjustedMiniIconSize: adjustedMiniIconSize,
                      metadata: metadata,
                    ),
                  ),
                BottomActionsRow(
                  metadata: metadata,
                  iconSize: adjustedMiniIconSize,
                  isLargeScreen: true,
                  lyricsController: lyricsController,
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
        const Expanded(child: QueueWidget()),
      ],
    );
  }
}

class _MobileLayout extends StatelessWidget {
  const _MobileLayout({
    required this.metadata,
    required this.size,
    required this.adjustedIconSize,
    required this.adjustedMiniIconSize,
    required this.isLargeScreen,
    required this.lyricsController,
  });
  final MediaItem metadata;
  final Size size;
  final double adjustedIconSize;
  final double adjustedMiniIconSize;
  final bool isLargeScreen;
  final FlipCardController lyricsController;

  @override
  Widget build(BuildContext context) {
    final isLandscape = size.width > size.height;

    if (isLandscape) {
      return _buildLandscapeLayout(context);
    }
    return _buildPortraitLayout(context);
  }

  Widget _buildPortraitLayout(BuildContext context) {
    final isLive = metadata.extras?['isLive'] ?? false;

    // Hoehenbudget Portrait (v5.3, Punkt 8: Bogen/Play enger
    // und tiefer): Fix sind AppBar 52 (Button 48 + 2*2
    // Padding), oben 4, Pille 48, unten 8, zusammen 112dp. Der
    // Rest geht 3:5 an Cover-Flaeche und Controls. Beispiel
    // kleines Handy 360x640 mit ca. 48dp SafeArea: Inhalt 592,
    // Expanded 480, Cover 180, Controls 300. Darin: Titelblock
    // ca. 68, Abstand 20, Bogen (315 breit, gedeckelt) ca. 107
    // + Zeiten 20, Abstand 6, Play-Button ca. 63, zusammen
    // ca. 284. Es bleiben ca. 16dp Luft zwischen Play-Button
    // und Pille, keine Ueberlappung. Bei 412x640 (Play ca. 80,
    // Titel ca. 59) sind es ca. 292 von 300, also ca. 8dp Luft.
    // Auf hoeheren Geraeten waechst nur der Abstand ueber dem
    // Bogen (siehe now_playing_controls.dart), der Cluster
    // bleibt unten bei der Pille.
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        children: [
          const SizedBox(height: 4),
          Expanded(
            flex: 3,
            child: Center(
              child: NowPlayingArtwork(
                size: size,
                metadata: metadata,
                lyricsController: lyricsController,
                backgroundMode: true,
              ),
            ),
          ),
          if (!isLive)
            Expanded(
              flex: 5,
              child: NowPlayingControls(
                size: size,
                audioId: metadata.extras?['ytid'],
                adjustedIconSize: adjustedIconSize,
                adjustedMiniIconSize: adjustedMiniIconSize,
                metadata: metadata,
              ),
            ),
          BottomActionsRow(
            metadata: metadata,
            iconSize: adjustedMiniIconSize,
            isLargeScreen: isLargeScreen,
            lyricsController: lyricsController,
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _buildLandscapeLayout(BuildContext context) {
    final isLive = metadata.extras?['isLive'] ?? false;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
      child: Row(
        children: [
          Expanded(
            flex: 4,
            child: Center(
              child: NowPlayingArtwork(
                size: size,
                metadata: metadata,
                lyricsController: lyricsController,
              ),
            ),
          ),
          const SizedBox(width: 24),
          Expanded(
            flex: 5,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (!isLive)
                  Expanded(
                    child: NowPlayingControls(
                      size: size,
                      audioId: metadata.extras?['ytid'],
                      adjustedIconSize: adjustedIconSize,
                      adjustedMiniIconSize: adjustedMiniIconSize,
                      metadata: metadata,
                    ),
                  ),
                BottomActionsRow(
                  metadata: metadata,
                  iconSize: adjustedMiniIconSize,
                  isLargeScreen: isLargeScreen,
                  lyricsController: lyricsController,
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
