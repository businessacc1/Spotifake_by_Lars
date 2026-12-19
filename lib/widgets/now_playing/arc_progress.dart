import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart';
import 'package:musify/models/position_data.dart';
import 'package:musify/utilities/formatter.dart';

/// Halbkreis-Fortschrittsbogen (Mockup v7): grosser Radius, Zentrum
/// unter dem Play-Button. Tippen/Ziehen = Seek.
///
/// Geometrie (v5.2, Bogen weiter unten, nichts wird abgeschnitten):
/// Der Bogen sitzt tiefer in seiner Flaeche als frueher (Zentrum war
/// `height + 70`, Bogenoberkante ragte ueber die Flaeche hinaus und
/// wurde abgeschnitten). Jetzt gilt mit Bogenbreite `w`:
/// - Startwinkel 1.18*pi, Sweep 0.64*pi (unveraendert).
/// - Radius so begrenzt, dass auch der Punkt (Radius 13) an den
///   Bogenenden seitlich in der Flaeche bleibt:
///   `r = min(0.58*w, (w/2 - 14) / |cos(1.18*pi)|)`, |cos| ~ 0.844.
/// - Zentrum bei `y = r + 14`: Bogenoberkante 14dp unter der
///   Flaechenoberkante, Punkt (13) und Strich (8) passen hinein.
/// - Flaechenhoehe = Bogenende-Y + 14, also
///   `r + 14 + r*sin(1.18*pi) + 14` mit sin(1.18*pi) ~ -0.535.
/// Damit ist der sichtbare Bogen vollstaendig in der Flaeche und
/// sitzt tiefer; die Zeitangaben stehen direkt darunter.
const double _arcStart = math.pi * 1.18;
const double _arcSweep = math.pi * 0.64;
const double _arcMargin = 14;

double _arcRadius(double width) {
  final byWidth = width * 0.58;
  final byDot = (width / 2 - _arcMargin) / 0.844;
  // Tiny widths (split screen) must not yield a negative radius.
  return math.max(0, math.min(byWidth, byDot));
}

Offset _arcCenter(double width) =>
    Offset(width / 2, _arcRadius(width) + _arcMargin);

double _arcHeight(double width) {
  final radius = _arcRadius(width);
  return radius + _arcMargin + radius * math.sin(_arcStart) + _arcMargin;
}

class ArcProgress extends StatelessWidget {
  const ArcProgress({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<PositionData>(
      stream: audioHandler.positionDataStream,
      initialData: audioHandler.currentPositionData,
      builder: (context, snapshot) {
        final data = snapshot.data ??
            PositionData(Duration.zero, Duration.zero, Duration.zero);
        final duration = data.duration.inSeconds;
        final fraction = duration > 0
            ? (data.position.inSeconds / duration).clamp(0.0, 1.0)
            : 0.0;

        void seekAt(Offset local, Size size) {
          if (duration <= 0) return;
          final center = _arcCenter(size.width);
          var angle = math.atan2(local.dy - center.dy, local.dx - center.dx);
          if (angle < 0) angle += 2 * math.pi;
          // Rechts unterhalb des Zentrums = Bogenende (100%), nicht Anfang.
          if (angle < math.pi / 2) angle += 2 * math.pi;
          final f = ((angle - _arcStart) / _arcSweep).clamp(0.0, 1.0);
          audioHandler.seek(Duration(seconds: (f * duration).round()));
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final size = Size(width, _arcHeight(width));
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (d) => seekAt(d.localPosition, size),
                  onHorizontalDragUpdate: (d) =>
                      seekAt(d.localPosition, size),
                  child: CustomPaint(
                    size: size,
                    painter: _ArcPainter(fraction: fraction),
                  ),
                );
              },
            ),
            // Zeiten eng unter den Bogenenden (14dp statt 26):
            // Der Titel/Bogen-Cluster sitzt tiefer und ragt in
            // die Play-Zeile; mit 14dp endet der Zeit-Text bei
            // ca. x=48 und bleibt seitlich klar vor den
            // Vor/Zurueck-Buttons (ab ca. x=57), keine Kollision.
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                      formatDuration(data.position.inSeconds),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        color: Colors.white70,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      formatDuration(duration),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        fontSize: 14,
                        color: Colors.white70,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ArcPainter extends CustomPainter {
  const _ArcPainter({required this.fraction});

  final double fraction;

  @override
  void paint(Canvas canvas, Size size) {
    final center = _arcCenter(size.width);
    final radius = _arcRadius(size.width);
    final rect = Rect.fromCircle(center: center, radius: radius);
    // Sichtbarer Bogen: von links oben nach rechts oben, Zentrum darunter.
    const start = _arcStart;
    const sweep = _arcSweep;

    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 16
      ..strokeCap = StrokeCap.round
      ..color = const Color(0x40FFFFFF);
    canvas.drawArc(rect, start, sweep, false, track);

    final progress = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 16
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF02CD41);
    canvas.drawArc(rect, start, sweep * fraction, false, progress);

    // Moving dot at the current playback position.
    final angle = start + sweep * fraction;
    final dotCenter = Offset(
      center.dx + radius * math.cos(angle),
      center.dy + radius * math.sin(angle),
    );
    canvas.drawCircle(
      dotCenter,
      13,
      Paint()..color = const Color(0xFF02CD41),
    );
    canvas.drawCircle(dotCenter, 6, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_ArcPainter oldDelegate) =>
      oldDelegate.fraction != fraction;
}
