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

import 'package:cached_network_image/cached_network_image.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/services/song_name_overrides.dart';
import 'package:musify/theme/liquid_glass.dart';
import 'package:musify/utilities/platform_utils.dart';
import 'package:musify/utilities/recap_share.dart';
import 'package:musify/utilities/wrapped_utils.dart';
import 'package:musify/widgets/listening_spline_chart.dart';
import 'package:musify/widgets/no_artwork_cube.dart';

/// Stats store original names; Wrapped shows the user-chosen name.
String _displayTitle(Map song) =>
    displaySongTitle(song['ytid'], song['title']?.toString() ?? '');

String _displayArtist(Map song) =>
    displaySongArtist(song['ytid'], song['artist']?.toString() ?? '');

/// The yearly Wrapped, shown as full-screen story cards.
class WrappedPage extends StatefulWidget {
  const WrappedPage({super.key});

  @override
  State<WrappedPage> createState() => _WrappedPageState();
}

class _WrappedPageState extends State<WrappedPage> {
  final _pageController = PageController();
  // Must match the number of cards in _buildStories.
  final List<GlobalKey> _cardKeys = List.generate(8, (_) => GlobalKey());
  int _index = 0;
  Timer? _liveTimer;

  @override
  void initState() {
    super.initState();
    // Fold the running playback session into the stats so the first
    // summary already includes the song playing right now.
    _checkpoint();
    // Live while Wrapped is open: without a timer the summary froze
    // at open time during playback, and a long song's listening time
    // was only checkpointed on pause/track change. Every 10 s the
    // running session is folded in (revision rebuilds the cards) and
    // flushed to disk.
    _liveTimer = Timer.periodic(
      const Duration(seconds: 10),
      (_) => _checkpoint(),
    );
  }

  void _checkpoint() {
    listeningStatsService.recordListeningSessionProgress();
    unawaited(
      listeningStatsService.flush().catchError((Object _) {}),
    );
  }

  @override
  void dispose() {
    _liveTimer?.cancel();
    _checkpoint();
    _pageController.dispose();
    super.dispose();
  }

  void _goTo(int index) {
    if (index < 0) return;
    if (index >= _cardKeys.length) {
      Navigator.of(context).pop();
      return;
    }
    _pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    // Always current: the summary is rebuilt live from
    // listeningStatsService whenever the stats change (revision), not
    // cached from when the page was opened.
    return Scaffold(
      backgroundColor: ultraDark,
      body: SafeArea(
        // Rebuild on stats changes and on rename/restore: stats store
        // original names, Wrapped shows the user-chosen ones.
        child: ListenableBuilder(
          listenable: Listenable.merge([
            listeningStatsService.revision,
            songNameOverrides,
          ]),
          builder: (context, _) {
            final summary = buildWrappedSummary(
              listeningStatsService.yearMonths,
              listeningStatsService.year,
            );
            return summary.isEmpty
                ? _buildMessage(context, context.l10n!.wrappedNoPlays)
                : _buildStories(context, summary);
          },
        ),
      ),
    );
  }

  Widget _buildMessage(BuildContext context, String message) {
    return Stack(
      children: [
        Center(
            child: LiquidGlassContainer(
              radius: 24,
            padding: const EdgeInsets.all(32),
              margin: const EdgeInsets.all(24),
            child: Text(
              message,
              textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
        const Align(alignment: Alignment.topRight, child: _CloseButton()),
      ],
    );
  }

  Widget _buildStories(BuildContext context, WrappedSummary summary) {
    final cards = [
      _IntroCard(summary: summary),
      _MinutesCard(summary: summary),
      _MonthlySplineCard(summary: summary),
      _TopArtistCard(summary: summary),
      _TopSongsCard(summary: summary),
      _RepeatSongCard(summary: summary),
      _MonthsCard(summary: summary),
      _SummaryCard(summary: summary),
    ];

    final size = MediaQuery.sizeOf(context);
    final isMobile = size.width < 600;
    final cardPadding = isMobile
        ? const EdgeInsets.fromLTRB(12, 12, 12, 0)
        : const EdgeInsets.fromLTRB(24, 16, 24, 0);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 4, 0),
          child: Row(
            children: [
              for (var i = 0; i < cards.length; i++)
                Expanded(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 300),
                    height: i == _index ? 5 : 3,
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    decoration: BoxDecoration(
                      color: i < _index
                            ? accentGreen
                          : i == _index
                            ? accentGreen
                            : Colors.white.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
              const _CloseButton(),
            ],
          ),
        ),
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (details) {
              final width = context.size?.width ?? 0;
              final isBack =
                  (details.localPosition.dx < width / 3) !=
                  (Directionality.of(context) == TextDirection.rtl);
              _goTo(isBack ? _index - 1 : _index + 1);
            },
            child: PageView.builder(
              controller: _pageController,
              itemCount: cards.length,
              onPageChanged: (index) {
                listeningStatsService.recordListeningSessionProgress();
                setState(() => _index = index);
              },
              itemBuilder: (context, index) => Padding(
                padding: cardPadding,
                child: RepaintBoundary(
                  key: _cardKeys[index],
                  child: _StoryCard(
                    year: summary.year,
                    index: index,
                    isActive: index == _index,
                    reduceMotion: MediaQuery.disableAnimationsOf(context),
                    borderRadius: isMobile ? 20.0 : 32.0,
                    child: cards[index],
                  ),
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
            child: LiquidGlassContainer(
              radius: 28,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              child: FilledButton.icon(
                onPressed: !isDesktopPlatform
                    ? () => shareRecapImage(
                        context,
                        key: _cardKeys[_index],
                        fileName:
                            'musify-${summary.year}-wrapped-${_index + 1}.png',
                      )
                    : null,
                icon: const Icon(FluentIcons.share_24_regular),
                label: Text(context.l10n!.shareRecap),
                style: FilledButton.styleFrom(
                  backgroundColor: accentGreen,
                  foregroundColor: ultraDark,
                ),
              ),
          ),
        ),
      ],
    );
  }
}

class _CloseButton extends StatelessWidget {
  const _CloseButton();

  @override
  Widget build(BuildContext context) {
    return LiquidGlassContainer(
      radius: 20,
      padding: const EdgeInsets.all(8),
      child: IconButton(
        tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
        icon: const Icon(FluentIcons.dismiss_24_regular),
        onPressed: () => Navigator.of(context).pop(),
      ),
    );
  }
}

class _StoryCard extends StatelessWidget {
  const _StoryCard({
    required this.year,
    required this.index,
    required this.isActive,
    required this.reduceMotion,
    required this.child,
    this.borderRadius = 28,
  });

  final int year;
  final int index;
  final bool isActive;
  final bool reduceMotion;
  final Widget child;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final accentShape = _storyAccentShapes[index % _storyAccentShapes.length];
    final animationDuration = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 420);

    return LiquidGlassContainer(
      radius: borderRadius,
      opacity: isActive ? 0.09 : 0.06,
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: Colors.white),
        child: IconTheme.merge(
          data: const IconThemeData(color: Colors.white),
          child: Stack(
            children: [
              Positioned(
                top: -76,
                right: -54,
                child: Transform.rotate(
                  angle: index.isEven ? -0.16 : 0.13,
                  child: SizedBox.square(
                    dimension: 220,
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        shape: accentShape,
                        color: accentGreen.withValues(alpha: 0.08),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                bottom: 60,
                left: -32,
                child: Transform.rotate(
                  angle: 0.24,
                  child: SizedBox.square(
                    dimension: 86,
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        shape:
                            _storyAccentShapes[(index + 2) %
                                _storyAccentShapes.length],
                        color: accentGreen.withValues(alpha: 0.05),
                      ),
                    ),
                  ),
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Align(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 640),
                        child: SizedBox(
                          width: double.infinity,
                          child: AnimatedSlide(
                            offset: isActive
                                ? Offset.zero
                                : const Offset(0, 0.018),
                            duration: animationDuration,
                            curve: Curves.easeOutCubic,
                            child: AnimatedScale(
                              scale: isActive ? 1 : 0.985,
                              duration: animationDuration,
                              curve: Curves.easeOutBack,
                              child: child,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      ClipOval(
                        child: Image.asset(
                          'assets/icons/spotifree_logo.jpg',
                          width: 18,
                          height: 18,
                          fit: BoxFit.cover,
                        ),
                      ),
                      const SizedBox(width: 6),
                      const Text(
                        'Spotifree',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '$year',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.75),
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.1,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

const _labelStyle = TextStyle(
  fontSize: 13,
  fontWeight: FontWeight.w800,
  letterSpacing: 1.1,
);
const _displayFontFamily = 'paytoneOne';
const _headlineStyle = TextStyle(
  fontFamily: _displayFontFamily,
  fontSize: 42,
  fontWeight: FontWeight.w400,
  height: 1.08,
  letterSpacing: -0.5,
);
const _displayNumberStyle = TextStyle(
  fontFamily: _displayFontFamily,
  fontWeight: FontWeight.w400,
  height: 1,
);
const _topSongArtworkShape = CircleBorder();
const _repeatArtworkShape = RoundedRectangleBorder(
  borderRadius: BorderRadius.all(Radius.circular(28)),
);
const _summaryArtworkShape = CircleBorder();
const _storyAccentShapes = <ShapeBorder>[
  CircleBorder(),
  RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(56))),
  BeveledRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(48))),
  StadiumBorder(),
];

class _IntroCard extends StatelessWidget {
  const _IntroCard({required this.summary});

  final WrappedSummary summary;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        FittedBox(
          child: Text(
            '${summary.year}',
            style: _displayNumberStyle.copyWith(fontSize: 120),
          ),
        ),
        const Text('Wrapped', style: _headlineStyle),
        const SizedBox(height: 16),
        Text(
          context.l10n!.wrappedIntro,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Colors.white.withAlpha(205),
            fontSize: 16,
            height: 1.35,
          ),
        ),
      ],
    );
  }
}

class _MinutesCard extends StatelessWidget {
  const _MinutesCard({required this.summary});

  final WrappedSummary summary;

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context).toString();
    final topMonth = summary.topMonth;

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          context.l10n!.wrappedListenedFor,
          style: _labelStyle,
          textAlign: TextAlign.center,
        ),
        FittedBox(
          child: Text(
            NumberFormat.decimalPattern(locale).format(summary.totalMinutes),
            style: _displayNumberStyle.copyWith(fontSize: 100),
          ),
        ),
        Text(
          context.l10n!.minutesListened,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700),
        ),
        if (topMonth != null) ...[
          const SizedBox(height: 28),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(FluentIcons.sparkle_24_filled, size: 18),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  context.l10n!.wrappedTopMonth(
                    DateFormat.MMMM(locale)
                        .format(DateTime(summary.year, topMonth)),
                  ),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Listening minutes per month of the Wrapped year: the same spline
/// chart the settings statistics show, plus the exact minutes of every
/// month with recorded listening time.
class _MonthlySplineCard extends StatelessWidget {
  const _MonthlySplineCard({required this.summary});

  final WrappedSummary summary;

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context).toString();
    final monthFormat = DateFormat.MMMM(locale);
    final shortMonthFormat = DateFormat.MMM(locale);
    final activeMonths = [
      for (var month = 1; month <= 12; month++)
        if (summary.monthlyMinutes[month - 1] > 0) month,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Text(context.l10n!.statistics, style: _labelStyle),
        ),
        const SizedBox(height: 16),
        ListeningSplineChart(
          monthlyMinutes: [
            for (var month = 1; month <= 12; month++)
              (
                label: shortMonthFormat.format(DateTime(summary.year, month)),
                minutes: summary.monthlyMinutes[month - 1],
              ),
          ],
        ),
        const SizedBox(height: 16),
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              children: [
                for (final month in activeMonths)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            monthFormat.format(DateTime(summary.year, month)),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Text(
                          '${summary.monthlyMinutes[month - 1]} '
                          '${context.l10n!.minutesListened}',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _TopArtistCard extends StatelessWidget {
  const _TopArtistCard({required this.summary});

  final WrappedSummary summary;

  @override
  Widget build(BuildContext context) {
    final artists = summary.topArtists;
    if (artists.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Center(child: Text(context.l10n!.wrappedTopArtist, style: _labelStyle)),
        const SizedBox(height: 8),
        Text(
          artists.first.name,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: _headlineStyle.copyWith(fontSize: 48),
        ),
        const SizedBox(height: 16),
        Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(FluentIcons.sparkle_24_filled, size: 18),
              const SizedBox(width: 8),
              Text(
                context.l10n!.wrappedPlays(artists.first.plays),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        for (var i = 1; i < artists.length; i++)
          _RankRow(
            rank: i + 1,
            title: artists[i].name,
            subtitle: context.l10n!.wrappedPlays(artists[i].plays),
          ),
      ],
    );
  }
}

class _TopSongsCard extends StatelessWidget {
  const _TopSongsCard({required this.summary});

  final WrappedSummary summary;

  @override
  Widget build(BuildContext context) {
    final songs = summary.topSongs;
    if (songs.isEmpty) return const SizedBox.shrink();
    final top = songs.first;
    final otherSongs = songs.skip(1).take(4).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Center(child: Text(context.l10n!.wrappedTopSongs, style: _labelStyle)),
        const SizedBox(height: 16),
        Center(
          child: _Artwork(
            song: top.song,
            size: 148,
            shape: _topSongArtworkShape,
            rotation: -0.035,
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _displayTitle(top.song),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 28,
                    fontFamily: _displayFontFamily,
                    fontWeight: FontWeight.w400,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${_displayArtist(top.song)} · ${context.l10n!.wrappedPlays(top.plays)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (otherSongs.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  for (var i = 0; i < otherSongs.length; i++)
                    _RankRow(
                      rank: i + 2,
                      title: _displayTitle(otherSongs[i].song),
                      subtitle:
                          '${_displayArtist(otherSongs[i].song)} · '
                          '${context.l10n!.wrappedPlays(otherSongs[i].plays)}',
                      song: otherSongs[i].song,
                    ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _RepeatSongCard extends StatelessWidget {
  const _RepeatSongCard({required this.summary});

  final WrappedSummary summary;

  @override
  Widget build(BuildContext context) {
    final top = summary.topSongs.first;
    final monthCount = summary.topSongMonthCount;
    final numberFormat = NumberFormat.decimalPattern(
      Localizations.localeOf(context).toString(),
    );
    final repeatLevel = switch (summary.repeatLevel) {
      WrappedRepeatLevel.takeover => context.l10n!.wrappedRepeatLevelTakeover,
      WrappedRepeatLevel.clearFavorite =>
        context.l10n!.wrappedRepeatLevelClearFavorite,
      WrappedRepeatLevel.neckAndNeck =>
        context.l10n!.wrappedRepeatLevelNeckAndNeck,
      WrappedRepeatLevel.soloFavorite =>
        context.l10n!.wrappedRepeatLevelSoloFavorite,
    };

    return Column(
      children: [
        Center(
          child: LiquidGlassContainer(
            radius: 16,
            opacity: 0.06,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(FluentIcons.arrow_repeat_all_24_filled, size: 15),
                const SizedBox(width: 7),
                Text(
                  context.l10n!.wrappedRepeatSong,
                  style: _labelStyle.copyWith(
                    color: Colors.white,
                    fontSize: 11,
                    letterSpacing: 0.6,
                  ),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 18),
                Row(
                  children: [
                    SizedBox.square(
                      dimension: 116,
                      child: Stack(
                        alignment: Alignment.center,
                        clipBehavior: Clip.none,
                        children: [
                          _Artwork(
                            song: top.song,
                            size: 94,
                            shape: _repeatArtworkShape,
                            rotation: 0.035,
                          ),
                          Positioned(
                            top: 3,
                            right: 3,
                            child: Transform.rotate(
                              angle: 0.18,
                              child: Icon(
                                FluentIcons.sparkle_24_filled,
                                size: 20,
                                color: accentGreen,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _displayTitle(top.song),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: _headlineStyle.copyWith(fontSize: 27),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            _displayArtist(top.song),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            context.l10n!.wrappedPlays(top.plays),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: _displayFontFamily,
                              fontSize: 17,
                              height: 1.1,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                Center(
                  child: LiquidGlassAccentCard(
                    radius: 20,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 9,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        LiquidGlassContainer(
                          radius: 15,
                          opacity: 0.15,
                          padding: const EdgeInsets.all(6),
                          child: Icon(
                            FluentIcons.arrow_repeat_all_24_filled,
                            size: 17,
                            color: accentGreen,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            repeatLevel,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (summary.topSongs.length > 1)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      context.l10n!.wrappedRepeatPlayComparison(
                        numberFormat.format(summary.topSongs[0].plays),
                        numberFormat.format(summary.topSongs[1].plays),
                      ),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: Text(
                    context.l10n!.wrappedRepeatDataNote,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.7),
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      LiquidGlassContainer(
                        radius: 16,
                        opacity: 0.1,
                        padding: const EdgeInsets.all(6),
                        child: Icon(
                          FluentIcons.trophy_24_filled,
                          size: 17,
                          color: accentGreen,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          monthCount > 0
                              ? context.l10n!.wrappedRepeatSongMonths(
                                  monthCount,
                                )
                              : context.l10n!.wrappedRepeatSongNoMonths,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _MonthsCard extends StatelessWidget {
  const _MonthsCard({required this.summary});

  final WrappedSummary summary;

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context).toString();
    final months = summary.topSongByMonth.keys.toList()..sort();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Text(context.l10n!.wrappedSongOfTheMonth, style: _labelStyle),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 440;
              final columnCount = isWide ? 4 : 3;

              return GridView.builder(
                padding: const EdgeInsets.symmetric(vertical: 6),
                itemCount: months.length,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columnCount,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                  childAspectRatio: isWide ? 0.92 : 0.7,
                ),
                itemBuilder: (context, index) {
                  final month = months[index];
                  final song = summary.topSongByMonth[month]!.song;

                  return LayoutBuilder(
                    builder: (context, tileConstraints) {
                      final artworkSize = (tileConstraints.maxWidth * 0.68)
                          .clamp(48.0, 88.0);

                      return Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          _Artwork(
                            song: song,
                            size: artworkSize,
                            shape: switch (month % 3) {
                              0 => _summaryArtworkShape,
                              1 => _topSongArtworkShape,
                              _ => _repeatArtworkShape,
                            },
                            rotation: month.isEven ? -0.025 : 0.025,
                          ),
                          const SizedBox(height: 5),
                          Text(
                            DateFormat.MMM(locale)
                                .format(DateTime(summary.year, month)),
                            style: _labelStyle.copyWith(
                              color: Colors.white,
                              fontSize: 11,
                              letterSpacing: 0.4,
                            ),
                          ),
                          Text(
                            _displayTitle(song),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              height: 1.15,
                            ),
                          ),
                        ],
                      );
                    },
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.summary});

  final WrappedSummary summary;

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context).toString();

    Widget column(String title, List<String> items) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: _labelStyle.copyWith(fontSize: 11)),
          const SizedBox(height: 8),
          for (var i = 0; i < items.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                '${i + 1}. ${items[i]}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
    );

    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    if (summary.topSongs.isNotEmpty)
                      _Artwork(
                        song: summary.topSongs.first.song,
                        size: 112,
                        shape: _summaryArtworkShape,
                        rotation: -0.025,
                      ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            context.l10n!.minutesListened,
                            style: _labelStyle,
                          ),
                          FittedBox(
                            alignment: AlignmentDirectional.centerStart,
                            fit: BoxFit.scaleDown,
                            child: Text(
                              NumberFormat.decimalPattern(locale)
                                  .format(summary.totalMinutes),
                              style: _displayNumberStyle.copyWith(fontSize: 54),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Divider(color: Colors.white.withAlpha(42), height: 1),
                const SizedBox(height: 16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    column(context.l10n!.wrappedTopArtists, [
                      for (final artist in summary.topArtists) artist.name,
                    ]),
                    const SizedBox(width: 16),
                    column(context.l10n!.wrappedTopSongs, [
                      for (final song in summary.topSongs)
                        _displayTitle(song.song),
                    ]),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _RankRow extends StatelessWidget {
  const _RankRow({
    required this.rank,
    required this.title,
    this.subtitle,
    this.song,
  });

  final int rank;
  final String title;
  final String? subtitle;
  final Map<String, dynamic>? song;

  @override
  Widget build(BuildContext context) {
    final song = this.song;
    final artworkIndex = rank;
    final artworkShape = switch (artworkIndex % 3) {
      0 => _summaryArtworkShape,
      1 => _topSongArtworkShape,
      _ => _repeatArtworkShape,
    };

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: 34,
            child: LiquidGlassContainer(
              radius: 16,
              opacity: 0.08,
              padding: const EdgeInsets.all(4),
              child: Center(
                child: Text(
                  '#$rank',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          if (song != null) ...[
            _Artwork(
              song: song,
              size: 42,
              shape: artworkShape,
              rotation: artworkIndex.isEven ? -0.02 : 0.02,
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Artwork extends StatelessWidget {
  const _Artwork({
    required this.song,
    required this.size,
    this.shape,
    this.rotation = 0,
  });

  final Map<String, dynamic> song;
  final double size;
  final ShapeBorder? shape;
  final double rotation;

  @override
  Widget build(BuildContext context) {
    final placeholder = NullArtworkWidget(
      size: size,
      iconSize: size / 2.5,
      borderRadius: size / 5,
    );
    final imageUrl = song['image']?.toString();
    final Widget artwork;
    if (imageUrl == null || imageUrl.trim().isEmpty) {
      artwork = placeholder;
    } else {
      // YouTube's 4:3 thumbnails letterbox a 16:9 frame: zoom past the black
      // bands so the cover fills the square.
      final isLetterboxed =
          imageUrl.contains('ytimg.com') &&
          imageUrl.contains('default.jpg') &&
          !imageUrl.contains('maxresdefault');
      artwork = CachedNetworkImage(
        imageUrl: imageUrl,
        width: size,
        height: size,
        imageBuilder: (_, provider) => Transform.scale(
          scale: isLetterboxed ? 4 / 3 : 1,
          child: Image(
            image: provider,
            width: size,
            height: size,
            fit: BoxFit.cover,
          ),
        ),
        placeholder: (_, _) => SizedBox.square(dimension: size),
        errorWidget: (_, _, _) => placeholder,
      );
    }

    final shape = this.shape;
    if (shape != null) {
      return Transform.rotate(
        angle: rotation,
        child: SizedBox.square(
          dimension: size,
          child: LiquidGlassContainer(
            radius: size / 3,
            opacity: 0.1,
            padding: EdgeInsets.all(size * 0.055),
            child: ClipPath(
              clipper: ShapeBorderClipper(shape: shape),
              child: SizedBox.square(dimension: size * 0.89, child: artwork),
            ),
          ),
        ),
      );
    }

    return LiquidGlassContainer(
      radius: size / 5,
      opacity: 0.08,
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size / 5),
        child: artwork,
      ),
    );
  }
}
