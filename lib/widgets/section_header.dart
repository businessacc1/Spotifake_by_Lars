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
import 'package:musify/theme/app_typography.dart';

/// Prominent section heading used across settings, home, library and
/// artist screens: large, bold, accent green, with clear space above so
/// sections read as separate blocks without needing boxes around them.
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.icon,
    this.actionButton,
  });
  final String title;
  final IconData? icon;
  final Widget? actionButton;

  static const _accentDark = Color(0xFF02CD41);
  // Auf hellem Grund hat das helle Gruen zu wenig Kontrast.
  static const _accentLight = Color(0xFF007A1F);

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).brightness == Brightness.light
        ? _accentLight
        : _accentDark;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 28, 4, 12),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 24, color: accent),
            const SizedBox(width: 10),
          ],
          Expanded(
            // Einzeilig lesbar statt abgeschnitten (v5.3.0 Punkt 19):
            // bei 360dp/grosser Schrift skaliert die Ueberschrift
            // leicht herunter, statt per Ellipsis Text zu verlieren.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                title,
                maxLines: 1,
                softWrap: false,
                style: TextStyle(
                  color: accent,
                  fontSize: AppType.sizeTitleMedium,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.2,
                  height: 1.15,
                ),
              ),
            ),
          ),
          if (actionButton != null) actionButton!,
        ],
      ),
    );
  }
}
