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

/// Liquid Glass Redesign Theme Utilities
/// Shared across screens and widgets for consistent glassmorphism effects

// Ultra-Dark Background: #09090B
const Color ultraDark = Color(0xFF09090B);
const Color ultraDarkElevated = Color(0xFF171E11);

// Lime Accent: #02CD41
const Color accentGreen = Color(0xFF02CD41);

// Glass Colors
const Color glassWhite = Color(0x24FFFFFF);      // 0.14 opacity
const Color glassWhiteHover = Color(0x33FFFFFF); // 0.20 opacity
const Color glassBorder = Color(0x40FFFFFF);     // 0.25 opacity
const Color glassShadowTop = Color(0x35FFFFFF);  // 0.21 opacity
const Color glassShadowBottom = Color(0x66000000); // 0.40 opacity

// Ambient Light Blobs
const Color deepViolet = Color(0xFF4C1D95);
const Color nightBlue = Color(0xFF1E3A8A);
const Color warmAmber = Color(0xFF2A332A);

/// Creates a liquid glass decoration for cards and containers
BoxDecoration liquidGlassDecoration({
  required Color color,
  required double borderRadius,
  bool withBorder = true,
  bool withShadow = true,
  bool withInnerShadow = true,
  double opacity = 0.15,
}) {
  final baseColor = color.withValues(alpha: opacity);

  return BoxDecoration(
    color: baseColor,
    borderRadius: BorderRadius.circular(borderRadius),
    border: withBorder
        ? Border.fromBorderSide(
            BorderSide(
              color: glassBorder,
              width: 1,
            ),
          )
        : null,
    boxShadow: withShadow
        ? [
            // Bottom shadow for lift effect
            BoxShadow(
              color: glassShadowBottom,
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
            // Top inner light glow
            if (withInnerShadow)
              BoxShadow(
                color: glassShadowTop,
                offset: const Offset(0, 1),
                blurRadius: 1,
                spreadRadius: 0,
              ),
          ]
        : null,
  );
}

/// Liquid glass decoration for cards (radius 20-28)
BoxDecoration liquidGlassCardDecoration({
  Color? color,
  double radius = 24,
  bool withBorder = true,
  bool withShadow = true,
  bool withInnerShadow = true,
  double opacity = 0.15,
}) {
  return liquidGlassDecoration(
    color: color ?? ultraDarkElevated,
    borderRadius: radius,
    withBorder: withBorder,
    withShadow: withShadow,
    withInnerShadow: withInnerShadow,
    opacity: opacity,
  );
}

/// Liquid glass decoration for navigation bars (radius 20)
BoxDecoration liquidGlassNavBarDecoration({
  required ColorScheme colorScheme,
  required bool isLight,
  double opacity = 0.92,
}) {
  final bgColor = isLight
      ? colorScheme.surface
      : ultraDarkElevated;

  return BoxDecoration(
    color: bgColor.withValues(alpha: opacity),
    borderRadius: const BorderRadius.vertical(
      top: Radius.circular(20),
    ),
  );
}

/// Liquid glass decoration for search bars (radius 30)
BoxDecoration liquidGlassSearchBarDecoration({
  required ColorScheme colorScheme,
  required bool isLight,
  double opacity = 0.16,
}) {
  final bgColor = isLight
      ? colorScheme.surfaceContainerHigh
      : ultraDarkElevated;

  return BoxDecoration(
    color: bgColor.withValues(alpha: opacity),
    borderRadius: BorderRadius.circular(30),
    border: Border.fromBorderSide(
      BorderSide(
        color: glassBorder,
        width: 1,
      ),
    ),
    boxShadow: [
      BoxShadow(
        color: glassShadowBottom,
        blurRadius: 16,
        offset: const Offset(0, 4),
      ),
      BoxShadow(
        color: glassShadowTop,
        offset: const Offset(0, 1),
        blurRadius: 1,
        spreadRadius: 0,
      ),
    ],
  );
}

/// Liquid glass decoration for cover images (radius 28)
BoxDecoration liquidGlassCoverDecoration({
  double radius = 28,
}) {
  return BoxDecoration(
    borderRadius: BorderRadius.circular(radius),
    boxShadow: [
      BoxShadow(
        color: glassShadowBottom,
        blurRadius: 32,
        offset: const Offset(0, 12),
      ),
    ],
  );
}

/// Decoration for bottom sheets and dialogs (radius 28).
/// Pop-ups are always fully opaque solid color, never glass.
BoxDecoration liquidGlassBottomSheetDecoration({
  required ColorScheme colorScheme,
  required bool isLight,
  double radius = 28,
}) {
  final bgColor = isLight
      ? colorScheme.surfaceContainerLow
      : ultraDarkElevated;

  return BoxDecoration(
    color: bgColor.withValues(alpha: 1.0),
    borderRadius: BorderRadius.vertical(top: Radius.circular(radius)),
    border: Border.fromBorderSide(
      BorderSide(
        color: glassBorder,
        width: 1,
      ),
    ),
    boxShadow: [
      BoxShadow(
        color: glassShadowBottom,
        blurRadius: 32,
        offset: const Offset(0, -8),
      ),
    ],
  );
}

/// Decoration for snackbars/toasts: fully opaque solid color.
BoxDecoration liquidGlassSnackBarDecoration({
  required ColorScheme colorScheme,
  required bool isLight,
  double radius = 16,
}) {
  final bgColor = isLight
      ? colorScheme.surfaceContainerLow
      : ultraDarkElevated;

  return BoxDecoration(
    color: bgColor.withValues(alpha: 1.0),
    borderRadius: BorderRadius.circular(radius),
    border: Border.fromBorderSide(
      BorderSide(
        color: glassBorder,
        width: 1,
      ),
    ),
    boxShadow: [
      BoxShadow(
        color: glassShadowBottom,
        blurRadius: 24,
        offset: const Offset(0, 8),
      ),
    ],
  );
}

/// Decoration for menus/dropdowns: fully opaque solid color.
BoxDecoration liquidGlassMenuDecoration({
  required ColorScheme colorScheme,
  required bool isLight,
  double radius = 16,
}) {
  final bgColor = isLight
      ? colorScheme.surfaceContainerLow
      : ultraDarkElevated;

  return BoxDecoration(
    color: bgColor.withValues(alpha: 1.0),
    borderRadius: BorderRadius.circular(radius),
    border: Border.fromBorderSide(
      BorderSide(
        color: glassBorder,
        width: 1,
      ),
    ),
    boxShadow: [
      BoxShadow(
        color: glassShadowBottom,
        blurRadius: 24,
        offset: const Offset(0, 8),
      ),
    ],
  );
}

/// Liquid glass decoration for loading/empty state cards
BoxDecoration liquidGlassStateCardDecoration({
  required ColorScheme colorScheme,
  required bool isLight,
  double radius = 24,
  double opacity = 0.16,
}) {
  final bgColor = isLight
      ? colorScheme.surfaceContainerHigh
      : ultraDarkElevated;

  return BoxDecoration(
    color: bgColor.withValues(alpha: opacity),
    borderRadius: BorderRadius.circular(radius),
    border: Border.fromBorderSide(
      BorderSide(
        color: glassBorder,
        width: 1,
      ),
    ),
    boxShadow: [
      BoxShadow(
        color: glassShadowBottom,
        blurRadius: 16,
        offset: const Offset(0, 4),
      ),
      BoxShadow(
        color: glassShadowTop,
        offset: const Offset(0, 1),
        blurRadius: 1,
        spreadRadius: 0,
      ),
    ],
  );
}

/// Glassmorphism container widget for easy reuse
class LiquidGlassContainer extends StatelessWidget {
  const LiquidGlassContainer({
    super.key,
    required this.child,
    this.color,
    this.radius = 24,
    this.withBorder = true,
    this.withShadow = true,
    this.withInnerShadow = true,
    this.opacity = 0.15,
    this.padding,
    this.margin,
    this.onTap,
  });

  final Widget child;
  final Color? color;
  final double radius;
  final bool withBorder;
  final bool withShadow;
  final bool withInnerShadow;
  final double opacity;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;

    final container = Container(
      padding: padding,
      margin: margin,
      decoration: liquidGlassCardDecoration(
        color: color ?? (isLight ? theme.colorScheme.surfaceContainerLow : ultraDarkElevated),
        radius: radius,
        withBorder: withBorder,
        withShadow: withShadow,
        withInnerShadow: withInnerShadow,
        opacity: opacity,
      ),
      child: child,
    );

    if (onTap != null) {
      return InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(radius),
        child: container,
      );
    }

    return container;
  }
}

/// Glassmorphism card with accent border for active/selected states
class LiquidGlassAccentCard extends StatelessWidget {
  const LiquidGlassAccentCard({
    super.key,
    required this.child,
    this.isActive = false,
    this.filled = false,
    this.color,
    this.radius = 24,
    this.padding,
    this.margin,
    this.onTap,
  });

  final Widget child;
  final bool isActive;

  /// Voll gefuellt (Accent-Gruen oder [color]) statt fast
  /// transparent: fuer Filled-Buttons mit dunklem Text (A2).
  final bool filled;
  final Color? color;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;

    return Container(
      padding: padding,
      margin: margin,
      decoration: BoxDecoration(
        color: filled
            ? (color ?? accentGreen)
            : (color ?? (isLight ? theme.colorScheme.surfaceContainerLow : ultraDarkElevated))
                .withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(radius),
        border: Border.fromBorderSide(
          BorderSide(
            color: filled
                ? (color ?? accentGreen)
                : isActive
                ? accentGreen
                : glassBorder,
            width: isActive ? 2 : 1,
          ),
        ),
        boxShadow: [
          BoxShadow(
            color: glassShadowBottom,
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
          if (isActive)
            BoxShadow(
              color: accentGreen.withValues(alpha: 0.3),
              blurRadius: 16,
              offset: const Offset(0, 0),
            ),
          BoxShadow(
            color: glassShadowTop,
            offset: const Offset(0, 1),
            blurRadius: 1,
            spreadRadius: 0,
          ),
        ],
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(radius),
        child: child,
      ),
    );
  }
}