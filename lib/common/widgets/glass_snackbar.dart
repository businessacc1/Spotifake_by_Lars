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
import 'package:musify/theme/liquid_glass.dart';

/// A snackbar with a fully opaque solid surface.
///
/// Bewusst KEINE SnackBar-Unterklasse: SnackBar ist ein
/// StatefulWidget, ein build()-Override in einer Unterklasse wird
/// nie aufgerufen. Die alte Fassung uebergab deshalb
/// `content: SizedBox()` an die echte SnackBar und zeigte nur eine
/// leere Box ohne Text. Stattdessen baut [buildSnackBar] eine echte
/// SnackBar, deren content die sichtbare Box samt Meldungstext ist.
class GlassSnackBar {
  const GlassSnackBar({
    required this.message,
    this.actionLabel,
    this.onActionPressed,
    this.icon,
    this.duration = const Duration(seconds: 4),
    this.behavior = SnackBarBehavior.floating,
    this.margin = const EdgeInsets.all(16),
    this.borderRadius = 16,
    this.opacity = 1.0,
    this.contentPadding =
        const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
  });

  final String message;
  final String? actionLabel;
  final VoidCallback? onActionPressed;
  final Widget? icon;
  final Duration duration;
  final SnackBarBehavior behavior;
  final EdgeInsetsGeometry margin;
  final double borderRadius;
  final double opacity;
  final EdgeInsetsGeometry contentPadding;

  /// Die echte SnackBar mit Meldungstext als content.
  SnackBar buildSnackBar(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final hasAction = actionLabel != null &&
        actionLabel!.trim().isNotEmpty &&
        onActionPressed != null;

    return SnackBar(
      // Builder: frischer Context unter dem ScaffoldMessenger fuer
      // hideCurrentSnackBar, auch wenn der Aufrufer-Context (z. B.
      // ein Dialog) bis zum Tippen schon geschlossen ist.
      content: Builder(
        builder: (context) => LiquidGlassContainer(
          radius: borderRadius,
          // Komplett deckende Volltonfarbe: Pop-ups sind nie
          // transparent, Text bleibt ueber jedem Inhalt lesbar.
          opacity: opacity < 1.0 ? 1.0 : opacity,
          padding: contentPadding,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                IconTheme(
                  data: IconThemeData(color: accentGreen, size: 20),
                  child: icon!,
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(color: colorScheme.onSurface),
                ),
              ),
              if (hasAction) ...[
                const SizedBox(width: 12),
                Flexible(
                  child: LiquidGlassAccentCard(
                    radius: 8,
                    filled: true,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    child: TextButton(
                      onPressed: () {
                        onActionPressed!();
                        ScaffoldMessenger.of(context).hideCurrentSnackBar();
                      },
                      style: TextButton.styleFrom(
                        foregroundColor: ultraDark,
                        padding: EdgeInsets.zero,
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Text(
                        actionLabel!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: AppType.sizeBodySmall,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      behavior: behavior,
      margin: margin,
      duration: duration,
      // Kein zusaetzliches SnackBar-Padding: die sichtbare Box ist
      // der Container im Content, sie bringt ihr Padding selbst mit.
      padding: EdgeInsets.zero,
      // Nur die SnackBar-Huelle ist transparent; die sichtbare
      // Flaeche ist der deckende Container im Content.
      backgroundColor: Colors.transparent,
      elevation: 0,
      dismissDirection: DismissDirection.horizontal,
    );
  }

  /// Shows the snackbar. Leere Meldung = gar keine Snackbar,
  /// nie eine leere Box.
  static void show(
    BuildContext context, {
    required String message,
    String? actionLabel,
    VoidCallback? onActionPressed,
    Widget? icon,
    Duration duration = const Duration(seconds: 4),
    SnackBarBehavior behavior = SnackBarBehavior.floating,
    EdgeInsetsGeometry margin = const EdgeInsets.all(16),
    double borderRadius = 16,
    double opacity = 1.0,
    EdgeInsetsGeometry contentPadding =
        const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
  }) {
    if (message.trim().isEmpty) return;
    ScaffoldMessenger.of(context).showSnackBar(
      GlassSnackBar(
        message: message,
        actionLabel: actionLabel,
        onActionPressed: onActionPressed,
        icon: icon,
        duration: duration,
        behavior: behavior,
        margin: margin,
        borderRadius: borderRadius,
        opacity: opacity,
        contentPadding: contentPadding,
      ).buildSnackBar(context),
    );
  }
}

/// A toast-like snackbar (no action, auto-dismiss), fully opaque.
class GlassToast {
  const GlassToast({
    required this.message,
    this.icon,
    this.duration = const Duration(seconds: 3),
    this.borderRadius = 16,
    this.opacity = 1.0,
  });

  final String message;
  final Widget? icon;
  final Duration duration;
  final double borderRadius;
  final double opacity;

  /// Shows the toast. Leere Meldung = gar keine Snackbar.
  static void show(
    BuildContext context, {
    required String message,
    Widget? icon,
    Duration duration = const Duration(seconds: 3),
    double borderRadius = 16,
    double opacity = 1.0,
  }) {
    GlassSnackBar.show(
      context,
      message: message,
      icon: icon,
      duration: duration,
      borderRadius: borderRadius,
      opacity: opacity,
      contentPadding:
          const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
    );
  }
}

/// A success-themed opaque snackbar.
class GlassSuccessSnackBar extends GlassSnackBar {
  const GlassSuccessSnackBar({
    required super.message,
    super.actionLabel,
    super.onActionPressed,
    super.duration,
    super.behavior,
    super.margin,
    super.borderRadius,
    super.opacity,
  }) : super(
          icon: const Icon(Icons.check_circle_rounded, size: 20),
        );

  static void show(
    BuildContext context, {
    required String message,
    String? actionLabel,
    VoidCallback? onActionPressed,
    Duration duration = const Duration(seconds: 4),
  }) {
    GlassSnackBar.show(
      context,
      message: message,
      actionLabel: actionLabel,
      onActionPressed: onActionPressed,
      icon: const Icon(Icons.check_circle_rounded, size: 20),
      duration: duration,
    );
  }
}

/// An error-themed opaque snackbar.
class GlassErrorSnackBar extends GlassSnackBar {
  const GlassErrorSnackBar({
    required super.message,
    super.actionLabel,
    super.onActionPressed,
    super.duration,
    super.behavior,
    super.margin,
    super.borderRadius,
    super.opacity,
  }) : super(
          icon: const Icon(Icons.error_rounded, size: 20),
        );

  static void show(
    BuildContext context, {
    required String message,
    String? actionLabel,
    VoidCallback? onActionPressed,
    Duration duration = const Duration(seconds: 5),
  }) {
    GlassSnackBar.show(
      context,
      message: message,
      actionLabel: actionLabel,
      onActionPressed: onActionPressed,
      icon: const Icon(Icons.error_rounded, size: 20),
      duration: duration,
    );
  }
}

/// An info-themed opaque snackbar.
class GlassInfoSnackBar extends GlassSnackBar {
  const GlassInfoSnackBar({
    required super.message,
    super.actionLabel,
    super.onActionPressed,
    super.duration,
    super.behavior,
    super.margin,
    super.borderRadius,
    super.opacity,
  }) : super(
          icon: const Icon(Icons.info_rounded, size: 20),
        );

  static void show(
    BuildContext context, {
    required String message,
    String? actionLabel,
    VoidCallback? onActionPressed,
    Duration duration = const Duration(seconds: 4),
  }) {
    GlassSnackBar.show(
      context,
      message: message,
      actionLabel: actionLabel,
      onActionPressed: onActionPressed,
      icon: const Icon(Icons.info_rounded, size: 20),
      duration: duration,
    );
  }
}
