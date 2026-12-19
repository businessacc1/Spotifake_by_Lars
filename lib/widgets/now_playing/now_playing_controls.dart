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
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/services/local_files_service.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/song_name_overrides.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/app_utils.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/widgets/now_playing/marquee_text_widget.dart';
import 'package:musify/widgets/playback_icon_button.dart';
import 'package:musify/widgets/now_playing/arc_progress.dart';

class NowPlayingControls extends StatelessWidget {
  const NowPlayingControls({
    super.key,
    required this.size,
    required this.audioId,
    required this.adjustedIconSize,
    required this.adjustedMiniIconSize,
    required this.metadata,
  });

  final Size size;
  final dynamic audioId;
  final double adjustedIconSize;
  final double adjustedMiniIconSize;
  final MediaItem metadata;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDesktop = size.width > 800;

    final titleFontSize = getResponsiveTitleFontSize(size);
    final artistFontSize = getResponsiveArtistFontSize(size);
    final canOpenArtist = _canOpenArtist(metadata);

    return LayoutBuilder(
      builder: (context, constraints) {
        final availableHeight = constraints.maxHeight;
        // Grosse Systemschrift braucht mehr Hoehe: fuer die
        // Compact-Entscheidung die effektive Hoehe herunterrechnen,
        // sonst laeuft der Slot ueber (B1).
        final textScale = MediaQuery.textScalerOf(context).scale(1);
        final effectiveHeight =
            availableHeight / textScale.clamp(1.0, 1.6);
        // Schwellen (v5.2): Der Controls-Slot ist im Portrait
        // 5/8 der Expanded-Flaeche. Bei 640dp Hoehe und ca. 48dp
        // SafeArea bleiben ca. 300dp fuer diesen Slot (Rechnung in
        // now_playing_page.dart), das ist noch die Normalstufe.
        // Darunter (Split-Screen, Landscape) wird kompakt skaliert,
        // damit Bogen, Play-Button und die Pille darunter nie
        // ueberlappen oder ueberlaufen.
        final isCompact = effectiveHeight < 290;
        final isVeryCompact = effectiveHeight < 240;

        final spacing = isVeryCompact
            ? 2.0
            : isCompact
            ? 4.0
            : 8.0;
        final iconScale = isVeryCompact
            ? 0.65
            : isCompact
            ? 0.75
            : 1.0;
        final fontScale =
            (isCompact ? 0.9 : 1.0) / textScale.clamp(1.0, 1.3);

        // v5.5 (Punkte 3+5, Korrektur): Songname + Kuenstler
        // viel tiefer, direkt ueber dem Halbbogen, und der
        // Bogen selbst nochmals deutlich tiefer. Frueher wuchs
        // der Abstand Titel->Bogen auf hohen Geraeten auf bis
        // 126dp (Titel klebte oben, Bogen weit darunter) und
        // der Bogen war nur per Transform um 12dp verschoben.
        // Jetzt: fester kleiner Abstand Titel->Bogen (6dp,
        // plus 14dp Bogen-Innenrand = ca. 20dp zwischen
        // Kuenstler und Bogenstrich) und Titel+Bogen als
        // Cluster um 32dp nach unten verschoben (Compact 18,
        // VeryCompact 12). Die Spalte ist unten verankert
        // (FittedBox bottomCenter), die freie Hoehe landet
        // also ueber dem Titel statt zwischen Titel und Bogen.
        //
        // Keine Kollision mit den Tools (Pille darunter):
        // Play-Button bleibt unveraendert und haelt 8dp
        // Reserve zur Pille (siehe Spaltenende). Der Bogen
        // ragt visuell in die Play-Zeile hinein (Zeiten
        // enden ca. 24dp unter deren Oberkante), aber nur
        // seitlich: Zeiten stehen bei 14dp Seitenabstand
        // (Textende ca. x=48), Vor/Zurueck beginnen erst ab
        // ca. x=57 (320dp Geraet) bzw. x=86 (412dp), und die
        // Bogenenden liegen bei ca. x=15. Play ist mittig,
        // dort ist der Bogen hohl. Hit-Tests gewinnen die
        // spaeteren Kinder (Play-Zeile liegt ueber dem Bogen).
        final arcTopGap = isVeryCompact ? 4.0 : 6.0;
        final clusterShift = isVeryCompact
            ? 12.0
            : isCompact
            ? 18.0
            : 32.0;
        const playTopGap = 8.0;

        // Bogenbreite an die Slot-Hoehe koppeln: Auf breiten, aber
        // niedrigen Bildschirmen (z. B. 412x640) wuerde der volle
        // Bogen den Slot sprengen und den Play-Button in die Pille
        // druecken. 1.05 * Slot-Hoehe haelt die Hoehenrechnung ein;
        // auf normalen Handys ist die Bildschirmbreite die Grenze.
        final arcMaxWidth = (availableHeight * 1.05)
            .clamp(0.0, isDesktop ? 400.0 : constraints.maxWidth)
            .toDouble();

        // Cluster unten verankert (bottomCenter) mit 8dp
        // Reserve am Spaltenende zur Pille darunter: Play-Button
        // kann die Tools-Pille nie beruehren, auch nicht wenn die
        // FittedBox bei sehr grosser Schrift / kleinem Slot den
        // ganzen Block herunterskaliert statt zu ueberlaufen
        // (Reserve skaliert dann nur minimal mit).
        return FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.bottomCenter,
          child: SizedBox(
            width: constraints.maxWidth,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Titel + Kuenstler + Bogen als ein Cluster
                // deutlich tiefer (clusterShift, siehe oben).
                // Layout-Hoehe bleibt gleich, nur die Malerei
                // und Hit-Tests wandern nach unten; die freie
                // Hoehe ueber dem Titel waechst entsprechend.
                Transform.translate(
                  offset: Offset(0, clusterShift),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        // Kein Padding unten: Kuenstler steht
                        // direkt ueber dem Bogen (nur arcTopGap).
                        padding: EdgeInsets.fromLTRB(
                          isDesktop ? 16 : 24,
                          spacing,
                          isDesktop ? 16 : 24,
                          0,
                        ),
                        // Displayed name follows a rename
                        // immediately; the MediaItem itself
                        // (notification etc.) is unchanged.
                        child: ValueListenableBuilder(
                          valueListenable: songNameOverrides,
                          builder: (_, __, ___) => Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onLongPress: () =>
                                    _copyNowPlayingSong(context, metadata),
                                child: MarqueeTextWidget(
                                  text: displaySongTitle(
                                    metadata.extras?['ytid'],
                                    metadata.title,
                                  ),
                                  fontColor: Colors.white,
                                  fontSize: titleFontSize * fontScale,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              SizedBox(height: spacing),
                              if (metadata.artist != null ||
                                  hasSongNameOverride(
                                    metadata.extras?['ytid'],
                                  ))
                                GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: canOpenArtist
                                      ? () =>
                                            _openArtistPage(context, metadata)
                                      : null,
                                  onLongPress: () => _copyNowPlayingSong(
                                    context,
                                    metadata,
                                  ),
                                  child: MarqueeTextWidget(
                                    text: displaySongArtist(
                                      metadata.extras?['ytid'],
                                      metadata.artist ?? '',
                                    ),
                                    fontColor: Colors.white70,
                                    fontSize: artistFontSize * fontScale,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      SizedBox(height: arcTopGap),
                      ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: arcMaxWidth),
                        child: const ArcProgress(),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: playTopGap),
                PlayerControlButtons(
                  metadata: metadata,
                  iconSize: adjustedIconSize * iconScale,
                  miniIconSize: adjustedMiniIconSize * iconScale,
                ),
                // Feste Reserve zur Tools-Pille darunter:
                // 8dp Abstand, keine Kollision.
                const SizedBox(height: 8),
              ],
            ),
          ),
        );
      },
    );
  }

  bool _canOpenArtist(MediaItem metadata) {
    final info = _extractArtistInfo(metadata);
    if (isLocalSongId(info.sourceSongId)) return false;
    return !offlineMode.value &&
        (info.artist.isNotEmpty ||
            info.artistId.isNotEmpty ||
            info.sourceSongId.isNotEmpty);
  }

  void _openArtistPage(BuildContext context, MediaItem metadata) {
    final info = _extractArtistInfo(metadata);
    final lookup = info.artistId.isNotEmpty
        ? info.artistId
        : info.artist.isNotEmpty
        ? info.artist
        : info.sourceSongId;

    if (lookup.isEmpty) return;

    final router = GoRouter.of(context);
    final artistPath = NavigationManager.artistPath(context, lookup);
    final artistData = {
      'ytid': info.artistId.isNotEmpty ? info.artistId : lookup,
      if (info.artist.isNotEmpty) 'title': info.artist,
      if (info.sourceSongId.isNotEmpty) 'sourceSongId': info.sourceSongId,
      if (info.videoAuthor.isNotEmpty) 'videoAuthor': info.videoAuthor,
      'source': 'youtube-artist',
      'isArtist': true,
      'list': [],
    };

    Navigator.of(context).pop();
    unawaited(router.push(artistPath, extra: artistData));
  }

  ({String artist, String artistId, String sourceSongId, String videoAuthor})
  _extractArtistInfo(MediaItem metadata) {
    return (
      artist: metadata.artist?.trim() ?? '',
      artistId: metadata.extras?['artistId']?.toString().trim() ?? '',
      sourceSongId: metadata.extras?['ytid']?.toString().trim() ?? '',
      videoAuthor: metadata.extras?['videoAuthor']?.toString().trim() ?? '',
    );
  }
}

Future<void> _copyNowPlayingSong(
  BuildContext context,
  MediaItem metadata,
) async {
  final artist = metadata.artist?.trim();
  final title = metadata.title.trim();
  final text = artist == null || artist.isEmpty ? title : '$artist - $title';
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) showToast(context, context.l10n!.songInfoCopied);
}

class PlayerControlButtons extends StatelessWidget {
  const PlayerControlButtons({
    super.key,
    required this.metadata,
    required this.iconSize,
    required this.miniIconSize,
  });
  final MediaItem metadata;
  final double iconSize;
  final double miniIconSize;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final responsiveIconSize = screenWidth < 360 ? iconSize * 0.85 : iconSize;
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth;
        final isTight = maxWidth < 360;
        final isUltraTight = maxWidth < 320;

        final horizontalPadding = isUltraTight
            ? 10.0
            : isTight
            ? 14.0
            : 20.0;
        final buttonSpacing = isUltraTight
            ? 6.0
            : isTight
            ? 10.0
            : screenWidth < 360
            ? 8.0
            : 16.0;
        final minButtonSize = isUltraTight
            ? 38.0
            : isTight
            ? 42.0
            : 46.0;
        final buttonPadding = EdgeInsets.all(
          isUltraTight
              ? 6.0
              : isTight
              ? 8.0
              : 10.0,
        );

        final buttonConstraints = BoxConstraints(
          minWidth: minButtonSize,
          minHeight: minButtonSize,
        );

        final controlIconSize =
            responsiveIconSize *
            (isUltraTight
                ? 0.75
                : isTight
                ? 0.85
                : 0.92);
        final playPadding = EdgeInsets.all(
          responsiveIconSize *
              (isUltraTight
                  ? 0.30
                  : isTight
                  ? 0.36
                  : 0.45),
        );

        return Padding(
          padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
          child: Center(
            child: _PlaybackControlsRow(
              colorScheme: colorScheme,
              buttonConstraints: buttonConstraints,
              buttonPadding: buttonPadding,
              controlIconSize: controlIconSize,
              // v5.3 (Punkt 8): Vor/Zurueck naeher an Play
              // (Faktor 0.85 statt 1.6, also ca. 14 statt 26dp
              // auf normalen, ca. 9 statt 16dp auf schmalen
              // Geraeten). Button-Groessen/Touchziele unveraendert.
              buttonSpacing: buttonSpacing * 0.85,
              minButtonSize: minButtonSize,
              playPadding: playPadding,
            ),
          ),
        );
      },
    );
  }

}

class _PlaybackControlsRow extends StatelessWidget {
  const _PlaybackControlsRow({
    required this.colorScheme,
    required this.buttonConstraints,
    required this.buttonPadding,
    required this.controlIconSize,
    required this.buttonSpacing,
    required this.minButtonSize,
    required this.playPadding,
  });

  final ColorScheme colorScheme;
  final BoxConstraints buttonConstraints;
  final EdgeInsets buttonPadding;
  final double controlIconSize;
  final double buttonSpacing;
  final double minButtonSize;
  final EdgeInsets playPadding;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<MediaItem>>(
      stream: audioHandler.queue,
      builder: (context, snapshot) {
        return ValueListenableBuilder<AudioServiceRepeatMode>(
          valueListenable: repeatNotifier,
          builder: (_, repeatMode, __) {
            return FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _PlaybackControlButton(
                    icon: FluentIcons.previous_24_regular,
                    isEnabled:
                        audioHandler.hasPrevious ||
                        repeatMode != AudioServiceRepeatMode.none,
                    tooltip: context.l10n!.skipToPrevious,
                    onPressed: () => audioHandler.skipToPrevious(),
                    colorScheme: colorScheme,
                    buttonConstraints: buttonConstraints,
                    buttonPadding: buttonPadding,
                    controlIconSize: controlIconSize,
                    minButtonSize: minButtonSize,
                  ),
                  SizedBox(width: buttonSpacing),
                  Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: const Color(0x2EFFFFFF),
                      border: Border.all(
                        color: const Color(0xFF02CD41),
                        width: 1.6,
                      ),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x4002CD41),
                          blurRadius: 22,
                          spreadRadius: 2,
                        ),
                      ],
                    ),
                    child: PlaybackIconButton(
                      iconColor: const Color(0xFF02CD41),
                      backgroundColor: Colors.transparent,
                      iconSize: controlIconSize,
                      padding: playPadding,
                    ),
                  ),
                  SizedBox(width: buttonSpacing),
                  _PlaybackControlButton(
                    icon: FluentIcons.next_24_regular,
                    isEnabled:
                        audioHandler.hasNext ||
                        repeatMode == AudioServiceRepeatMode.one,
                    tooltip: context.l10n!.skipToNext,
                    onPressed: () => repeatMode == AudioServiceRepeatMode.one
                        ? audioHandler.playAgain()
                        : audioHandler.skipToNext(),
                    colorScheme: colorScheme,
                    buttonConstraints: buttonConstraints,
                    buttonPadding: buttonPadding,
                    controlIconSize: controlIconSize,
                    minButtonSize: minButtonSize,
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _PlaybackControlButton extends StatelessWidget {
  const _PlaybackControlButton({
    required this.icon,
    required this.isEnabled,
    required this.tooltip,
    required this.onPressed,
    required this.colorScheme,
    required this.buttonConstraints,
    required this.buttonPadding,
    required this.controlIconSize,
    required this.minButtonSize,
  });

  final IconData icon;
  final bool isEnabled;
  final String tooltip;
  final VoidCallback onPressed;
  final ColorScheme colorScheme;
  final BoxConstraints buttonConstraints;
  final EdgeInsets buttonPadding;
  final double controlIconSize;
  final double minButtonSize;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: Icon(
        icon,
        color: isEnabled
            ? colorScheme.onSurface
            : colorScheme.onSurface.withValues(alpha: 0.3),
      ),
      tooltip: tooltip,
      constraints: buttonConstraints,
      iconSize: controlIconSize * 0.65,
      onPressed: isEnabled ? onPressed : null,
      style: IconButton.styleFrom(
        backgroundColor: const Color(0x24FFFFFF),
        disabledBackgroundColor: const Color(0x14FFFFFF),
        shape: const CircleBorder(side: BorderSide(color: Color(0x40FFFFFF))),
        padding: buttonPadding,
        minimumSize: Size(minButtonSize, minButtonSize),
      ),
    );
  }
}
