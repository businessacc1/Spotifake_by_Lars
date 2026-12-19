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
class GlassSnackBar extends SnackBar {
  const GlassSnackBar({super.content = const SizedBox(),
    super.key,
    required this.message,
    this.actionLabel,
    this.onActionPressed,
    this.icon,
    this.duration = const Duration(seconds: 4),
    this.behavior = SnackBarBehavior.floating,
    this.margin = const EdgeInsets.all(16),
    this.borderRadius = 16,
    this.opacity = 1.0,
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

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return SnackBar(
      content: LiquidGlassContainer(
        radius: borderRadius,
        // Komplett deckende Volltonfarbe: Pop-ups sind nie
        // transparent, Text bleibt ueber jedem Inhalt lesbar.
        opacity: opacity < 1.0 ? 1.0 : opacity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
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
            if (actionLabel != null && onActionPressed != null) ...[
              const SizedBox(width: 12),
              Flexible(
                child: LiquidGlassAccentCard(
                radius: 8,
                filled: true,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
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
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: AppType.sizeBodySmall),
                  ),
                ),
                ),
              ),
            ],
          ],
        ),
      ),
      behavior: behavior,
      margin: margin,
      duration: duration,
      // Nur die SnackBar-Huelle ist transparent; die sichtbare
      // Flaeche ist der deckende Container im Content.
      backgroundColor: Colors.transparent,
      elevation: 0,
      dismissDirection: DismissDirection.horizontal,
    );
  }

  /// Shows the snackbar.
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
  }) {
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
      ),
    );
  }
}

/// A toast-like snackbar (no action, auto-dismiss), fully opaque.
class GlassToast extends SnackBar {
  const GlassToast({super.content = const SizedBox(),
    super.key,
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

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return SnackBar(
      content: LiquidGlassContainer(
        radius: borderRadius,
        opacity: opacity < 1.0 ? 1.0 : opacity,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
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
            Flexible(
              child: Text(
                message,
                style: TextStyle(color: colorScheme.onSurface),
              ),
            ),
          ],
        ),
      ),
      behavior: SnackBarBehavior.floating,
      margin: const EdgeInsets.all(16),
      duration: duration,
      // Nur die SnackBar-Huelle ist transparent; die sichtbare
      // Flaeche ist der deckende Container im Content.
      backgroundColor: Colors.transparent,
      elevation: 0,
      dismissDirection: DismissDirection.horizontal,
    );
  }

  /// Shows the toast.
  static void show(
    BuildContext context, {
    required String message,
    Widget? icon,
    Duration duration = const Duration(seconds: 3),
    double borderRadius = 16,
    double opacity = 1.0,
  }) {
    ScaffoldMessenger.of(context).showSnackBar(
      GlassToast(
        message: message,
        icon: icon,
        duration: duration,
        borderRadius: borderRadius,
        opacity: opacity,
      ),
    );
  }
}

/// A success-themed opaque snackbar.
class GlassSuccessSnackBar extends GlassSnackBar {
  const GlassSuccessSnackBar({
    super.key,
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
    ScaffoldMessenger.of(context).showSnackBar(
      GlassSuccessSnackBar(
        message: message,
        actionLabel: actionLabel,
        onActionPressed: onActionPressed,
        duration: duration,
      ),
    );
  }
}

/// An error-themed opaque snackbar.
class GlassErrorSnackBar extends GlassSnackBar {
  const GlassErrorSnackBar({
    super.key,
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
    ScaffoldMessenger.of(context).showSnackBar(
      GlassErrorSnackBar(
        message: message,
        actionLabel: actionLabel,
        onActionPressed: onActionPressed,
        duration: duration,
      ),
    );
  }
}

/// An info-themed opaque snackbar.
class GlassInfoSnackBar extends GlassSnackBar {
  const GlassInfoSnackBar({
    super.key,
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
    ScaffoldMessenger.of(context).showSnackBar(
      GlassInfoSnackBar(
        message: message,
        actionLabel: actionLabel,
        onActionPressed: onActionPressed,
        duration: duration,
      ),
    );
  }
}