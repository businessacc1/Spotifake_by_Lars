import 'package:material_ui/material_ui.dart';

/// Hintergrund hinter allen Tabs: dunkel-oliv mit gruenem Glow
/// (Mockup v7) im Dark-Mode, helles Off-White mit dezentem
/// Gruen-Glow im Light-Mode, damit dunkler Text dort lesbar
/// bleibt. Bewusst deckend, nicht transparent.
class GlassBackground extends StatelessWidget {
  const GlassBackground({super.key});

  @override
  Widget build(BuildContext context) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isLight
              ? const [
                  Color(0xFFF4F8EE),
                  Color(0xFFEDF3E4),
                  Color(0xFFE6EFE0),
                ]
              : const [
                  Color(0xFF141A0E),
                  Color(0xFF070A05),
                  Color(0xFF050705),
                ],
          stops: const [0.0, 0.55, 1.0],
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            top: -140,
            right: -90,
            child: _Glow(
              color: isLight
                  ? const Color(0x2602CD41)
                  : const Color(0x2E02CD41),
              size: 340,
            ),
          ),
          Positioned(
            top: 260,
            left: -150,
            child: _Glow(
              color: isLight
                  ? const Color(0x1F7FB069)
                  : const Color(0x1F4D7C0F),
              size: 320,
            ),
          ),
        ],
      ),
    );
  }
}

class _Glow extends StatelessWidget {
  const _Glow({required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: [color, const Color(0x00000000)]),
      ),
    );
  }
}
