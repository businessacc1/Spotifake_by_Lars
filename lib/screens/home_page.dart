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

import 'dart:math' as math;

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/constants/app_constants.dart';
import 'package:musify/theme/app_themes.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/song_name_overrides.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/theme/app_typography.dart';
import 'package:musify/utilities/sport_mode.dart';
import 'package:musify/utilities/app_utils.dart';
import 'package:musify/utilities/listening_stats_utils.dart';
import 'package:musify/utilities/async_loader.dart';
import 'package:musify/widgets/announcement_box.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';
import 'package:musify/widgets/playlist_cube.dart';
import 'package:musify/widgets/recommended_songs_section.dart';
import 'package:musify/widgets/section_header.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  _HomePageState createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final Future<List> _suggestedPlaylistsFuture;
  late Future<List> _recommendedSongsFuture;

  @override
  void initState() {
    super.initState();
    _suggestedPlaylistsFuture = getPlaylists(
      playlistsNum: recommendedCubesNumber,
    );
    _recommendedSongsFuture = getRecommendedSongs();
    externalRecommendations.addListener(_refreshRecommendedSongs);
  }

  @override
  void dispose() {
    externalRecommendations.removeListener(_refreshRecommendedSongs);
    super.dispose();
  }

  void _refreshRecommendedSongs() {
    if (!mounted) return;
    setState(() {
      _recommendedSongsFuture = getRecommendedSongs();
    });
  }

  @override
  Widget build(BuildContext context) {
    final playlistHeight = MediaQuery.sizeOf(context).height * 0.25 / 1.1;
    // «built by Lars» (v5.3.0 Punkt 21) beginnt exakt unter dem
    // «p» von «Spotifree»: Breite des «S» in der Titel-Schrift
    // messen statt einen festen Wert zu raten, damit die
    // Ausrichtung auch bei anderer Schrift/Textskalierung stimmt.
    final colorScheme = Theme.of(context).colorScheme;
    // Themeabhaengig statt fix Weiss: im Light-Mode steht der
    // Titel dunkel auf hellem Grund und bleibt lesbar.
    final titleStyle = TextStyle(
      fontWeight: FontWeight.w800,
      fontSize: AppType.sizeScreenTitle,
      height: 1.1,
      letterSpacing: -0.5,
      color: colorScheme.onSurface,
    );
    final sPainter = TextPainter(
      text: TextSpan(text: 'S', style: titleStyle),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    // Etwas weiter rechts als exakt unter dem «p» (Nutzer-Feedback).
    final builtByOffset = sPainter.width + 10;
    sPainter.dispose();
    // AppBar-Hoehe folgt der Textskalierung (Titel + «built by
    // Lars»), sonst laeuft die Titelspalte bei grosser
    // Systemschrift vertikal ueber. Logo (46) und Sport-Button
    // (48) bleiben die Untergrenze.
    final textScaler = MediaQuery.textScalerOf(context);
    final titleColumnHeight =
        textScaler.scale(AppType.sizeScreenTitle) * 1.1 +
        textScaler.scale(AppType.sizeMicro);
    final toolbarHeight = titleColumnHeight + 16 < 64
        ? 64.0
        : titleColumnHeight + 16;
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        toolbarHeight: toolbarHeight,
        title: Row(
          children: [
            ClipOval(
              child: Image.asset(
                'assets/icons/spotifree_logo.jpg',
                width: 46,
                height: 46,
                fit: BoxFit.cover,
              ),
            ),
            const SizedBox(width: 12),
            Flexible(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Spotifree',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: titleStyle,
                  ),
                  Padding(
                    padding: EdgeInsets.only(left: builtByOffset),
                    child: Text(
                      'built by Lars',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppType.sizeMicro,
                        height: 1,
                        fontWeight: FontWeight.w500,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        // Sport-Modus (v5.3.0): keine Riesenkachel mehr, nur noch
        // das animierte Basketball-Icon oben rechts.
        actions: const [_SportModeButton(), SizedBox(width: 8)],
      ),
      body: SingleChildScrollView(
        padding: commonSingleChildScrollViewPadding,
        child: Column(
          children: [
            ValueListenableBuilder<String?>(
              valueListenable: announcementURL,
              builder: (_, _url, __) {
                if (_url == null) return const SizedBox.shrink();
                final isSponsorshipAnnouncement = isSponsorshipAnnouncementUrl(
                  _url,
                );
                final _message = isSponsorshipAnnouncement
                    ? context.l10n!.sponsorProject
                    : context.l10n!.newAnnouncement;
                final _icon = isSponsorshipAnnouncement
                    ? FluentIcons.heart_24_filled
                    : FluentIcons.megaphone_24_filled;

                return AnnouncementBox(
                  message: _message,
                  url: _url,
                  icon: _icon,
                  onDismiss: () async {
                    announcementURL.value = null;
                  },
                );
              },
            ),
            const _HomeStatsStrip(),
            _buildSuggestedPlaylists(playlistHeight),
            _buildSuggestedPlaylists(playlistHeight, showOnlyLiked: true),
            _buildRecommendedSongsSection(),
            const MiniPlayerBottomSpace(),
          ],
        ),
      ),
    );
  }

  Widget _buildSuggestedPlaylists(
    double playlistHeight, {
    bool showOnlyLiked = false,
  }) {
    if (showOnlyLiked) {
      return ValueListenableBuilder<List<Map>>(
        valueListenable: userLikedPlaylists,
        builder: (_, likedPlaylists, __) => _buildSuggestedPlaylistsSection(
          playlistHeight,
          likedPlaylists
              .where((playlist) => !isArtistPlaylist(playlist))
              .take(recommendedCubesNumber)
              .toList(),
          showOnlyLiked: true,
        ),
      );
    }

    return AsyncLoader<List<dynamic>>(
      future: _suggestedPlaylistsFuture,
      builder: (context, playlists) =>
          _buildSuggestedPlaylistsSection(playlistHeight, playlists),
    );
  }

  Widget _buildSuggestedPlaylistsSection(
    double playlistHeight,
    List<dynamic> playlists, {
    bool showOnlyLiked = false,
  }) {
    if (playlists.isEmpty) return const SizedBox.shrink();

    final sectionTitle = showOnlyLiked
        ? context.l10n!.backToFavorites
        : context.l10n!.suggestedPlaylists;
    final itemsNumber = playlists.length.clamp(0, recommendedCubesNumber);
    final isLargeScreen = MediaQuery.of(context).size.width > 480;

    return Column(
      children: [
        SectionHeader(
          title: sectionTitle,
          icon: showOnlyLiked
              ? FluentIcons.heart_24_filled
              : FluentIcons.list_24_filled,
        ),
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: playlistHeight),
          child: isLargeScreen
              ? _buildHorizontalList(playlists, itemsNumber, playlistHeight)
              : _buildCarouselView(playlists, itemsNumber, playlistHeight),
        ),
      ],
    );
  }

  Widget _buildHorizontalList(
    List<dynamic> playlists,
    int itemCount,
    double height,
  ) {
    return _ScalingPlaylistCarousel(
      playlists: playlists,
      itemCount: itemCount,
      height: height,
    );
  }

  Widget _buildCarouselView(
    List<dynamic> playlists,
    int itemCount,
    double height,
  ) {
    return _ScalingPlaylistCarousel(
      playlists: playlists,
      itemCount: itemCount,
      height: height,
    );
  }

  Widget _buildRecommendedSongsSection() {
    return AsyncLoader<List<dynamic>>(
      future: _recommendedSongsFuture,
      builder: (context, data) {
        if (data.isEmpty) return const SizedBox.shrink();
        return _buildRecommendedForYouSection(context, data);
      },
    );
  }

  Widget _buildRecommendedForYouSection(
    BuildContext context,
    List<dynamic> data,
  ) {
    return RecommendedSongsSection(
      title: context.l10n!.recommendedForYou,
      songs: data,
      listKeyPrefix: 'home_recommended',
    );
  }

}

/// Hörstatistik-Karte auf Home (v5.5, Punkte 3+5): bewusst
/// viel grösser, dicker und länger als die frühere schmale
/// Zeile (62dp hoch, Hörzeit 18pt) – jetzt ca. 126dp hoch,
/// Hörzeit 36pt fett, grosses Icon, 2dp Rahmen, Top-Song in
/// eigener Zeile darunter statt gequetscht daneben. Daten
/// live aus [listeningStatsService] über dessen `revision`,
/// Wrapped bleibt in den Einstellungen unter Statistiken;
/// ein Tipp führt nur in die Einstellungen. Ohne Daten im
/// laufenden Monat verschwindet die Karte ganz, statt Platz
/// für eine leere Karte zu belegen.
class _HomeStatsStrip extends StatelessWidget {
  const _HomeStatsStrip();

  @override
  Widget build(BuildContext context) {
    // Live on stats changes and on rename/restore of the top song:
    // stats store the original name, the strip shows the chosen one.
    return AnimatedBuilder(
      animation: Listenable.merge([
        listeningStatsService.revision,
        songNameOverrides,
      ]),
      builder: (context, _) {
        final monthKey = listeningStatsMonthKey(DateTime.now());
        final minutes = monthDisplayMinutes(
          listeningStatsService.monthStats(monthKey),
        );
        final topSongs = listeningStatsService.monthTopSongs(
          monthKey,
          limit: 1,
        );
        final topTitle = topSongs.isEmpty
            ? ''
            : displaySongTitle(
                topSongs.first['ytid'],
                topSongs.first['title']?.toString() ?? '',
              ).trim();
        if (minutes <= 0 && topTitle.isEmpty) {
          return const SizedBox.shrink();
        }

        final colorScheme = Theme.of(context).colorScheme;
        final muted = colorScheme.onSurfaceVariant;
        final hours = minutes ~/ 60;
        final listeningTime = hours > 0
            ? '${hours}h ${minutes % 60}m'
            : '${minutes}m';

        return Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Material(
            color: colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(22),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => context.go(NavigationManager.settingsPath),
              child: Container(
                constraints: const BoxConstraints(minHeight: 118),
                padding: const EdgeInsets.symmetric(
                  horizontal: 22,
                  vertical: 24,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(22),
                  // Dickerer Rahmen (2 statt 1).
                  border: Border.all(
                    color: colorScheme.outlineVariant,
                    width: 2,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      FluentIcons.data_usage_24_filled,
                      size: 44,
                      color: colorScheme.primary,
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              // Label kürzt zuerst, die Hörzeit
                              // bleibt immer voll sichtbar.
                              Flexible(
                                child: Text(
                                  context.l10n!.statisticsThisMonth,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: AppType.sizeHeadlineSmall,
                                    fontWeight: FontWeight.w600,
                                    color: muted,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Text(
                                listeningTime,
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: AppType.sizeDisplay,
                                  height: 1.1,
                                  fontWeight: FontWeight.w800,
                                  color: colorScheme.onSurface,
                                ),
                              ),
                            ],
                          ),
                          if (topTitle.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Icon(
                                  FluentIcons.music_note_1_24_regular,
                                  size: 28,
                                  color: muted,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    topTitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: AppType.sizeHeadlineSmall,
                                      fontWeight: FontWeight.w600,
                                      color: muted,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      FluentIcons.chevron_right_24_regular,
                      size: 30,
                      color: muted,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Sport-Modus-Button oben rechts (v5.3.0): Basketball-Icon,
/// endlos dezent drehend und springend. Ein Tipp startet den
/// Sport-Modus wie bisher über [startSportMode] – inklusive
/// Playlist-Auswahl/Hinweis, falls noch keine Sport-Playlist
/// gesetzt ist (Logik unverändert in sport_mode.dart).
class _SportModeButton extends StatefulWidget {
  const _SportModeButton();

  @override
  State<_SportModeButton> createState() => _SportModeButtonState();
}

class _SportModeButtonState extends State<_SportModeButton>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  // Eine volle Drehung pro Durchlauf, zwei kleine Sprünge darin:
  // langsam und klein genug, um dezent zu bleiben.
  late final AnimationController _controller;

  bool _animationsEnabled = true;
  bool _appInForeground = true;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3200),
    );
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Systemeinstellung «Animationen reduzieren» respektieren.
    _animationsEnabled = !MediaQuery.disableAnimationsOf(context);
    _syncAnimation();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Im Hintergrund nicht weiter animieren (Akku/Performance).
    _appInForeground = state == AppLifecycleState.resumed;
    _syncAnimation();
  }

  void _syncAnimation() {
    if (_animationsEnabled && _appInForeground) {
      if (!_controller.isAnimating) _controller.repeat();
    } else {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: context.l10n!.sportMode,
      // 48x48 Tippfläche, Icon selbst bleibt klein.
      constraints: const BoxConstraints.tightFor(width: 48, height: 48),
      padding: EdgeInsets.zero,
      splashColor: accentGreen.withValues(alpha: 0.16),
      highlightColor: accentGreen.withValues(alpha: 0.08),
      onPressed: () => startSportMode(context),
      // Nur das Icon wird pro Frame neu gebaut (AnimatedBuilder),
      // RepaintBoundary isoliert das Neuzeichnen auf diese Fläche.
      icon: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            final t = _controller.value;
            // Endlos drehen: 0..2π pro Durchlauf.
            final angle = t * 2 * math.pi;
            // Springen: zwei Hüpfbögen pro Drehung, max. 5 px hoch.
            final hop = math.sin(math.pi * ((t * 2) % 1));
            return Transform.translate(
              offset: Offset(0, -5 * hop),
              child: Transform.rotate(angle: angle, child: child),
            );
          },
          child: Icon(
            Icons.sports_basketball,
            // primary ist im Light-Mode dunkler (Kontrast).
            color: Theme.of(context).colorScheme.primary,
            size: 28,
          ),
        ),
      ),
    );
  }
}

/// Playlists nebeneinander, horizontal swipebar mit Snap
/// (v5.3.0 Punkt 17): Karten eng beieinander, die mittlere
/// Karte ist am groessten, Nachbarn kleiner/dunkler/tiefer.
/// Scale, Opacity und Offset folgen kontinuierlich der
/// Scroll-Position (PageController.page als double).
///
/// Kein setState pro Scroll-Frame: jede Karte haengt per
/// AnimatedBuilder direkt am Controller und baut pro Frame
/// nur Transform/Opacity neu; Cube und Titel bleiben als
/// gleiches child-Widget stehen (kein Neuaufbau der Seite).
class _ScalingPlaylistCarousel extends StatefulWidget {
  const _ScalingPlaylistCarousel({
    required this.playlists,
    required this.itemCount,
    required this.height,
  });

  final List<dynamic> playlists;
  final int itemCount;
  final double height;

  @override
  State<_ScalingPlaylistCarousel> createState() =>
      _ScalingPlaylistCarouselState();
}

class _ScalingPlaylistCarouselState extends State<_ScalingPlaylistCarousel> {
  /// Abstand zwischen zwei unskalierten Cubes; der Pitch
  /// (Kartenmitte zu Kartenmitte) ist Cube + dieser Wert.
  static const _cardGap = 10.0;
  static const _titleGap = 8.0;

  /// Obergrenze fuer Tablet/Desktop, damit die mittlere
  /// Karte dort nicht riesig wird und mehrere Karten
  /// nebeneinander sichtbar bleiben.
  static const _maxCubeSize = 200.0;

  PageController? _controller;
  double? _viewportFraction;

  double _titleHeight(TextScaler textScaler) => math.min(
    textScaler.scale(AppType.sizeListTitle) * 1.2,
    widget.height * 0.22,
  );

  /// Cube fuellt die verfuegbare Hoehe (abzueglich Titel,
  /// Abstand und 24 px Luft: 2 oben, bis 10 Offset der
  /// Nachbarkarten nach unten, Rest als Reserve, damit Titel
  /// und Schatten unten nicht abgeschnitten werden), ist aber
  /// hoechstens 46 % der Viewport-Breite, damit die Nachbarn
  /// anschnittweise sichtbar bleiben.
  double _cubeSize(double viewportWidth, TextScaler textScaler) {
    final byHeight =
        widget.height - _titleGap - _titleHeight(textScaler) - 24;
    return math.max(
      0.0,
      math.min(byHeight, math.min(viewportWidth * 0.46, _maxCubeSize)),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Viewport-Breite: Home-Padding ist horizontal je 10
    // (commonSingleChildScrollViewPadding). Die Fraction
    // wird aus dem gewuenschten Pitch abgeleitet statt
    // fix zu sein, damit die Karten auf jeder Breite
    // gleich eng stehen.
    final viewportWidth = math.max(
      1.0,
      MediaQuery.sizeOf(context).width - 20,
    );
    final pitch =
        _cubeSize(viewportWidth, MediaQuery.textScalerOf(context)) +
        _cardGap;
    final fraction = (pitch / viewportWidth).clamp(0.08, 0.75);
    final controller = _controller;
    if (controller == null) {
      _controller = PageController(viewportFraction: fraction);
      _viewportFraction = fraction;
    } else if ((_viewportFraction! - fraction).abs() > 0.01) {
      // Rotation/Resize: neuen Controller mit passender
      // Fraction, aktuelle Seite bleibt erhalten.
      final page = controller.hasClients
          ? (controller.page ?? 0).round()
          : 0;
      _controller = PageController(
        viewportFraction: fraction,
        initialPage: page.clamp(0, math.max(0, widget.itemCount - 1)),
      );
      _viewportFraction = fraction;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => controller.dispose(),
      );
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller!;
    return LayoutBuilder(
      builder: (context, constraints) {
        final textScaler = MediaQuery.textScalerOf(context);
        final cubeSize = _cubeSize(constraints.maxWidth, textScaler);
        final pitch = cubeSize + _cardGap;
        return PageView.builder(
          controller: controller,
          // v5.5: erste Playlist linksbündig, keine Gap/Mitte.
          padEnds: false,
          itemCount: widget.itemCount,
          // Schatten/Titel der Karten duerfen ueber die
          // Viewport-Kanten hinaus malen statt hart
          // abgeschnitten zu werden.
          clipBehavior: Clip.none,
          // Eine Karte Vorlauf, damit deren Artwork beim
          // schnellen Swipen schon dekodiert ist.
          // Snap auf die Kartenmitte, an den Enden weiches
          // Bouncing statt hartem Anschlag.
          physics: const PageScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          itemBuilder: (context, index) => _buildCard(
            context,
            controller,
            index,
            cubeSize: cubeSize,
            pitch: pitch,
            textScaler: textScaler,
          ),
        );
      },
    );
  }

  Widget _buildCard(
    BuildContext context,
    PageController controller,
    int index, {
    required double cubeSize,
    required double pitch,
    required TextScaler textScaler,
  }) {
    final playlist = widget.playlists[index];
    // Cube und Titel einmal bauen; pro Scroll-Frame werden
    // nur Transform/Opacity um sie herum aktualisiert.
    final cube = RepaintBoundary(
      child: PlaylistCube(playlist, size: cubeSize),
    );
    final title = SizedBox(
      width: pitch - 8,
      height: _titleHeight(textScaler),
      child: Text(
        playlist['title']?.toString() ?? '',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        // Titel wird nicht mit skaliert, bleibt lesbar;
        // nur die Opacity der Karte nimmt aussen ab.
        // Themeabhaengig statt fix Weiss (Light-Mode).
        style: TextStyle(
          fontSize: AppType.sizeListTitle,
          height: 1.2,
          fontWeight: FontWeight.w700,
          color: Theme.of(context).colorScheme.onSurface,
        ),
      ),
    );
    return AnimatedBuilder(
      animation: controller,
      child: cube,
      builder: (context, child) {
        final page = controller.hasClients
            ? controller.page ?? index.toDouble()
            : index.toDouble();
        final distance = (page - index).abs();
        // near: Mitte -> direkter Nachbar, far: zweiter
        // Nachbar (auf breiten Screens sichtbar). Linear,
        // damit die Skalierung 1:1 am Finger haengt.
        final near = math.min(distance, 1.0);
        final far = math.min(math.max(distance - 1, 0.0), 1.0);
        final scale = 1.10 - 0.32 * near - 0.08 * far;
        final opacity = 1 - 0.40 * near - 0.15 * far;
        return Align(
          alignment: Alignment.topCenter,
          child: Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Transform.translate(
              offset: Offset(0, 10 * near + 6 * far),
              child: Opacity(
                opacity: opacity,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () =>
                      context.push('/home/playlist/${playlist['ytid']}'),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: pitch - 8,
                        height: cubeSize,
                        child: Center(
                          child: Transform.scale(
                            scale: scale,
                            child: child,
                          ),
                        ),
                      ),
                      const SizedBox(height: _titleGap),
                      title,
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
