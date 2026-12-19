import 'package:material_ui/material_ui.dart';
import 'package:musify/theme/app_themes.dart';

/// Now Playing Screen für Spotifree v4.0.0
/// Liquid Glass Design mit großem Cover, Glas-Panel und Play/Pause-Button in Akzentgrün
class NowPlayingScreen extends StatelessWidget {
  const NowPlayingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final effectiveColorScheme = liquidGlassColorScheme(
      Theme.of(context).colorScheme,
      Theme.of(context).brightness,
    );

    // Aktueller Song-Daten (Dummy)
    final currentSong = SongInfo(
      title: 'Blinding Lights',
      artist: 'The Weeknd',
      album: 'After Hours',
      durationCurrent: '3:42',
      durationTotal: '3:35',
      isPlaying: true,
      coverUrl:
          'https://picsum.photos/seed/music1/400/400',
    );

    return Scaffold(
      backgroundColor: effectiveColorScheme.surface,
      body: SafeArea(
        child: SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Oben: Großes Cover mit Liquid Glass Effekt
              _buildCoverArt(currentSong, effectiveColorScheme),

              const SizedBox(height: 24),

              // Glas-Panel mit Song-Info und Controls
              _buildGlassPanel(currentSong, effectiveColorScheme),

              const SizedBox(height: 32),

              // Progress Slider (Bogen-Form)
              _buildProgressSlider(currentSong, effectiveColorScheme),

              const SizedBox(height: 24),

              // Control Buttons: Shuffle, Repeat
              _buildControlButtons(currentSong, effectiveColorScheme),
            ],
          ),
        ),
      ),
    );
  }

  /// Großes Cover-Image oben
  Widget _buildCoverArt(SongInfo song, ColorScheme effectiveColorScheme) {
    return Container(
      width: double.infinity,
      height: 300,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.only(bottomLeft: Radius.circular(30), bottomRight: Radius.circular(30)),
        image: DecorationImage(
          fit: BoxFit.cover,
          image: NetworkImage(song.coverUrl),
        ),
        // Liquid Glass Overlay
        color: Colors.black.withValues(alpha: 0.4),
        ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          // Song-Titel unter dem Cover
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              song.title,
              style: TextStyle(
                fontFamily: 'Inter',
                fontWeight: FontWeight.w700,
                fontSize: 28,
                color: Colors.white,
              ),
            ),
          ),
          // Artist-Name
          Text(
            song.artist,
            style: TextStyle(
              fontFamily: 'Plus Jakarta Sans',
              fontSize: 14,
              color: Colors.white70,
            ),
          ),
        ],
      ),
    );
  }

  /// Glas-Panel mit Song-Info und Play/Pause-Button
  Widget _buildGlassPanel(SongInfo song, ColorScheme effectiveColorScheme) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: effectiveColorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(28),
        border: Border.fromBorderSide(
          BorderSide(color: glassBorder, width: 1),
        ),
        boxShadow: [
          BoxShadow(
            color: glassShadowBottom,
            blurRadius: 20,
            offset: const Offset(0, 6),
          ),
          BoxShadow(
            color: glassShadowTop,
            offset: const Offset(0, 1),
            blurRadius: 1,
            spreadRadius: 0,
          ),
        ],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // Cover-Kleinbild im Panel
          Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              // Clip zum runden Bild
              shape: BoxShape.circle,
              image: DecorationImage(
                fit: BoxFit.cover,
                image: NetworkImage(song.coverUrl),
              ),
            ),
          ),
          const SizedBox(width: 20),

          // Song-Info Text
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                song.title,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontWeight: FontWeight.w600,
                  fontSize: 18,
                  color: effectiveColorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                song.artist,
                style: TextStyle(
                  fontFamily: 'Plus Jakarta Sans',
                  fontSize: 12,
                  color: effectiveColorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),

          const Spacer(),

          // Play/Pause Button - das Highlight in Akzentgrün
          Container(
            decoration: BoxDecoration(
              color: song.isPlaying ? Colors.transparent : accentGreen,
              shape: BoxShape.circle,
              border: Border.fromBorderSide(
                BorderSide(
                  color: song.isPlaying ? accentGreen : Colors.white,
                  width: 2,
                ),
              ),
            ),
            child: CircleAvatar(
              radius: 28,
              backgroundColor: song.isPlaying ? accentGreen.withValues(alpha: 0.1) : accentGreen,
              child: IconButton(
                icon: Icon(
                  song.isPlaying ? Icons.pause : Icons.play_arrow,
                  color: song.isPlaying ? Colors.white : Colors.black87,
                  size: 32,
                ),
                onPressed: () {
                  // Play/Pause Action
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Progress Slider (Bogen-Form)
  Widget _buildProgressSlider(SongInfo song, ColorScheme effectiveColorScheme) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 32),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: LinearProgressIndicator(
          value: _getProgressValue(song),
          backgroundColor: glassBorder,
          color: accentGreen,
          minHeight: 6,
          borderRadius: BorderRadius.circular(3),
        ),
      ),
    );
  }

  /// Fortschritts-Wert berechnen
  double _getProgressValue(SongInfo song) {
    // Dummy-Wert: 3:42 von 3:35 = etwa 108% (wäre am Ende)
    // In der echten App würde dies auf Basis der Dauer berechnet
    return 0.8; // 80% Fortschritt
  }

  /// Control Buttons: Shuffle, Repeat
  Widget _buildControlButtons(SongInfo song, ColorScheme effectiveColorScheme) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        // Shuffle Button
        _buildControlIconButton(
          context: null, // Wird im echten Implementierung Kontext bereitgestellt
          icon: Icons.shuffle,
          color: song.isShuffling ? accentGreen : effectiveColorScheme.onSurfaceVariant,
          tooltip: 'Shuffle',
        ),
        const SizedBox(width: 24),

        // Repeat Button
        _buildControlIconButton(
          context: null,
          icon: Icons.repeat,
          color: song.isRepeating ? accentGreen : effectiveColorScheme.onSurfaceVariant,
          tooltip: 'Repeat',
        ),
      ],
    );
  }

  /// Control Icon Button bauen
  Widget _buildControlIconButton({
    required BuildContext? context,
    required IconData icon,
    required Color color,
    required String tooltip,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
        border: Border.fromBorderSide(
          BorderSide(color: color, width: 1),
        ),
      ),
      child: IconButton(
        icon: Icon(icon, color: color, size: 20),
        tooltip: tooltip,
        onPressed: () {
          // Action ausführen
        },
      ),
    );
  }
}

/// Song-Info-Datenmodell
class SongInfo {
  final String title;
  final String artist;
  final String album;
  final String durationCurrent;
  final String durationTotal;
  final bool isPlaying;
  final String coverUrl;
  final bool isShuffling;
  final bool isRepeating;

  const SongInfo({
    required this.title,
    required this.artist,
    required this.album,
    required this.durationCurrent,
    required this.durationTotal,
    required this.isPlaying,
    required this.coverUrl,
    this.isShuffling = false,
    this.isRepeating = false,
  });
}