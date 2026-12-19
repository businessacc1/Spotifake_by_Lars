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

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/theme/app_typography.dart';

// 🎨 Spotifree Liquid Glass Redesign Theme v4.0.0
// Theme always follows the system setting.
ThemeMode themeMode = ThemeMode.system;
Brightness brightness = getBrightnessFromThemeMode(themeMode);

// Search-spezifische Theme-Einstellungen
const searchFieldBackground = Color(0x1A000000);
const searchIconColor = Colors.white70;
const placeholderTextColor = Colors.white54;

// Spotifree Liquid Glass Redesign Color Palette v4.0.0
// Ultra-Dark Background: #09090B (matte black)
// Accent Color: Vivid Chartreuse Green #CCFF00 (derived from logo)
// Liquid Glass: white with 0.04-0.09 opacity for backdrop effects

const _ultraDark = Color(0xFF09090B);
const accentGreen = Color(0xFF02CD41);
const deepDark = Color(0xFF070A05);
const ultraDarkElevated = Color(0xFF171E11);
const warmAmber = Color(0xFF2A332A);
const deepViolet = Color(0xFF4C1D95);
const glassBorder = Color(0x40FFFFFF);
const glassShadowTop = Color(0x35FFFFFF);
const glassShadowBottom = Color(0x66000000);
const nightBlue = Color(0xFF1B2A4A); // Vivid Chartreuse Green
const _glassWhite = Color(0x24FFFFFF);
const _glassWhiteHover = Color(0x33FFFFFF);

// Hilfsfunktion: Extrahiere Brightness aus ThemeMode
Brightness getBrightnessFromThemeMode(ThemeMode themeMode) {
  return themeMode == ThemeMode.light ? Brightness.light : Brightness.dark;
}

/// Pure black für dunkle Modi - verwendet wenn das Theme komplett dunkel ist
const bool isPureBlack = true;

// Schriftarten: siehe AppType in app_typography.dart (eine Quelle fuer
// die ganze App; ohne gebuendelte Font-Dateien Systemschrift-Fallback).

/// Creates a ColorScheme with liquid glass surface colors for dark mode.
ColorScheme liquidGlassColorScheme(ColorScheme scheme, Brightness brightness) {
  final isDark = brightness == Brightness.dark;

  // Use deep dark as base, with ambient light colors for variety
  final surfaceColor = isDark ? deepDark : Color(0xFFFFFFFF);
  final surfaceDimColor = isDark ? Color(0xFF1A1A2E) : Color(0xFFE8E8E8);
  final surfaceContainerLowestColor =
      isDark ? Color(0xFF0A0A12) : Color(0xFFFFFFFF);
  final surfaceContainerLowColor =
      isDark ? ultraDarkElevated : Color(0xFFF5F5F5);
  final surfaceContainerColor =
      isDark ? Color(0xFF16161E) : Color(0xFFFFFFFF);
  final surfaceContainerHighColor =
      isDark ? Color(0xFF2A2A3A) : Color(0xFFF0F0F0);
  final surfaceContainerHighestColor =
      isDark ? Color(0xFF3A3A4A) : Color(0xFFE0E0E0);

  return ColorScheme(
    brightness: brightness,
    // Light: dunkleres Gruen, damit Text/Icons auf Weiss lesbar
    // sind (accentGreen allein hat dort zu wenig Kontrast).
    // Auf dem hellen Gruen (dark) steht Schwarz, auf dem
    // dunkleren Gruen (light) Weiss. Container sind deckende
    // Volltonfarben, nie Alpha (Pop-up-Innenflaechen).
    primary: isDark ? accentGreen : Color(0xFF007A1F),
    onPrimary: isDark ? Colors.black : Colors.white,
    primaryContainer: isDark ? Color(0xFF173D1E) : Color(0xFFD7F5DE),
    onPrimaryContainer: isDark ? Colors.white : Color(0xFF063D14),
    secondary: isDark ? accentGreen : Color(0xFF006064),
    onSecondary: isDark ? Colors.black : Colors.white,
    secondaryContainer: isDark ? warmAmber : Color(0xFFE0F7FA),
    onSecondaryContainer: isDark ? Colors.white : Colors.black,
    tertiary: isDark ? accentGreen : Color(0xFF007A1F),
    onTertiary: isDark ? Colors.black : Colors.white,
    tertiaryContainer: isDark ? Color(0xFF173D1E) : Color(0xFFD7F5DE),
    onTertiaryContainer: isDark ? Colors.white : Color(0xFF063D14),
    error: Colors.red,
    onError: Colors.white,
    errorContainer: isDark ? Color(0xFF4A1717) : Color(0xFFFFE0E0),
    onErrorContainer: isDark ? Colors.white : Color(0xFF5F0D0D),
    surface: surfaceColor,
    onSurface: isDark ? Colors.white : Colors.black,
    // Explizit setzen: die Defaults passen nicht zu beiden
    // Themes und machten Sekundaertext im Light-Mode unlesbar.
    onSurfaceVariant: isDark ? Color(0xFFC9D1C0) : Color(0xFF44483F),
    outlineVariant: isDark ? Color(0xFF3A4536) : Color(0xFFD8DCD2),
    surfaceDim: surfaceDimColor,
    surfaceContainerLowest: surfaceContainerLowestColor,
    surfaceContainerLow: surfaceContainerLowColor,
    surfaceContainer: surfaceContainerColor,
    surfaceContainerHigh: surfaceContainerHighColor,
    surfaceContainerHighest: surfaceContainerHighestColor,
    outline: isDark ? Colors.white70 : Colors.black87,
    inverseSurface: isDark ? deepViolet : nightBlue,
    onInverseSurface: Colors.white,
    inversePrimary: isDark ? accentGreen : Color(0xFF00B300),
    shadow: glassShadowBottom,
  );
}

/// Applies liquid glass decoration for containers with backdrop filter
/// Unterstützt verschiedene Radius-Stärken für unterschiedliche UI-Komponenten
BoxDecoration _liquidGlassDecoration({
  required Color color,
  required double borderRadius,
  bool withBorder = true,
  bool withShadow = true,
  bool withInnerShadow = true,
  double opacity = 0.14,
  // Spezielle Optionen für unterschiedliche Komponenten
  bool isCard = false,
  bool isNavBar = false,
}) {
  final baseColor = color.withValues(alpha: opacity);

  return BoxDecoration(
    color: baseColor,
    borderRadius: BorderRadius.circular(borderRadius),
    border: withBorder
        ? Border.fromBorderSide(
            BorderSide(
              color: glassBorder,
              width: isNavBar ? 1 : 1,
),
          )
        : null,
    boxShadow: withShadow
        ? [
            // Bottom shadow for lift effect
            BoxShadow(
              color: glassShadowBottom,
              blurRadius: isCard ? 20 : 24,
              offset: Offset(0, isCard ? 6 : 8),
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

/// Spezielle Liquid Glass Dekoration für Home Screen Cards
/// Große abgerundete Ecken (Radius 28), sanfter Schatten, leichtes Glow
BoxDecoration _homeScreenCardDecoration(Color color) {
  return BoxDecoration(
    color: color.withValues(alpha: 0.14),
    borderRadius: BorderRadius.circular(28),
    border: Border.fromBorderSide(
      BorderSide(
        color: glassBorder,
        width: 1,
      ),
    ),
    boxShadow: [
      // Sanfter Bottom-Schatten
      BoxShadow(
        color: glassShadowBottom,
        blurRadius: 20,
        offset: const Offset(0, 6),
      ),
      // Inneres leichtes Glow
      BoxShadow(
        color: glassShadowTop,
        offset: const Offset(0, 1),
        blurRadius: 1,
        spreadRadius: 0,
      ),
    ],
  );
}

/// Liquid Glass Dekoration für Cover-Bilder mit Titel-Overlay
BoxDecoration _coverImageDecoration({required double borderRadius}) {
  return BoxDecoration(
    borderRadius: BorderRadius.circular(borderRadius),
    // Glas-Overlay für Titel unterhalb des Covers
    
  );
}

/// Applies liquid glass decoration for navigation bars
BoxDecoration _navigationBarDecoration({
  required bool isLight,
  required ColorScheme effectiveColorScheme,
}) {
  final bgColor = isLight
      ? effectiveColorScheme.surface
      : ultraDarkElevated;

  return BoxDecoration(
    color: bgColor.withValues(alpha: 0.9),
    borderRadius: const BorderRadius.vertical(
      top: Radius.circular(20),
    ),
  );
}

ThemeMode getThemeMode(int themeModeIndex) {
  const themeModes = ThemeMode.values;
  if (themeModeIndex >= 0 && themeModeIndex < themeModes.length) {
    return themeModes[themeModeIndex];
  }
  return ThemeMode.system;
}

ThemeData getAppTheme(ColorScheme colorScheme) {
  final base = colorScheme.brightness == Brightness.light
      ? ThemeData.light()
      : ThemeData.dark();

  final isLight = colorScheme.brightness == Brightness.light;
  final effectiveColorScheme = liquidGlassColorScheme(colorScheme, brightness);

  final bgColor = isLight
      ? effectiveColorScheme.surface
      : deepDark;

  final cardBgColor = isLight
      ? effectiveColorScheme.surfaceContainerLow
      : ultraDarkElevated;

  // Pop-up-Oberflaeche (Dialoge, Bottom Sheets, Snackbars/Toasts,
  // Popup-Menues, Tooltips): immer komplett deckende Volltonfarbe,
  // nie Glas/Alpha, damit Text ueber jedem Inhalt lesbar bleibt.
  // surfaceContainerLow ist im Liquid-Glass-Scheme deckend
  // (dunkel: ultraDarkElevated, hell: 0xFFF5F5F5).
  final popupSurfaceColor = effectiveColorScheme.surfaceContainerLow;
  final popupOnSurfaceColor = effectiveColorScheme.onSurface;

  return ThemeData(
    scaffoldBackgroundColor: bgColor,
    colorScheme: effectiveColorScheme,
    cardColor: cardBgColor,
    cardTheme: base.cardTheme.copyWith(
      elevation: 0,
      color: cardBgColor,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    appBarTheme: base.appBarTheme.copyWith(
      backgroundColor: Colors.transparent,
      foregroundColor: effectiveColorScheme.primary,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: AppType.titleLarge.copyWith(
        color: effectiveColorScheme.onSurface,
      ),
            // duplicate actionsIconTheme removed
              // color removed
              // size removed
      toolbarHeight: 64,
      iconTheme: IconThemeData(
        color: effectiveColorScheme.onSurfaceVariant,
        size: 24,
      ),
      actionsIconTheme: IconThemeData(
        color: effectiveColorScheme.onSurfaceVariant,
        size: 24,
      ),
    ),
    listTileTheme: base.listTileTheme.copyWith(
      textColor: effectiveColorScheme.primary,
      iconColor: effectiveColorScheme.primary,
      titleTextStyle: AppType.listTitle.copyWith(
        color: effectiveColorScheme.onSurface,
      ),
      subtitleTextStyle: AppType.bodySmall.copyWith(
        color: effectiveColorScheme.onSurfaceVariant,
      ),
    ),
    sliderTheme: base.sliderTheme.copyWith(
      year2023: false,
      trackHeight: 6,
      activeTrackColor: accentGreen,
      inactiveTrackColor: const Color(0x33FFFFFF),
      thumbColor: accentGreen,
      thumbSize: WidgetStateProperty.all(const Size(6, 30)),
    ),
    bottomSheetTheme: base.bottomSheetTheme.copyWith(
      backgroundColor: popupSurfaceColor,
      modalBackgroundColor: popupSurfaceColor,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      modalElevation: 8,
      dragHandleColor: effectiveColorScheme.onSurfaceVariant,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    inputDecorationTheme: base.inputDecorationTheme.copyWith(
      filled: true,
      isDense: true,
      fillColor: isLight
          ? effectiveColorScheme.surfaceContainerHighest
          : ultraDarkElevated,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      contentPadding: const EdgeInsets.fromLTRB(18, 14, 20, 14),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(
              color: glassBorder,
              width: 1,
),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(
              color: accentGreen,
              width: 1.5,
),
          ),
          errorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(
              color: Colors.red,
              width: 1,
),
          ),
          focusedErrorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(
              color: Colors.red,
              width: 1.5,
),
          ),
          hintStyle: AppType.input.copyWith(
            color: effectiveColorScheme.onSurfaceVariant,
          ),
          labelStyle: AppType.body.copyWith(
            color: effectiveColorScheme.onSurfaceVariant,
          ),
    ),
    dialogTheme: base.dialogTheme.copyWith(
      backgroundColor: popupSurfaceColor,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      titleTextStyle: AppType.titleMedium.copyWith(
        color: effectiveColorScheme.onSurface,
      ),
      contentTextStyle: AppType.body.copyWith(
        color: effectiveColorScheme.onSurfaceVariant,
      ),
    ),
    // One compact button size app-wide (see AppButtons): no button is
    // taller than 40dp by padding alone.
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        textStyle: AppType.button,
        padding: AppButtons.padding,
        minimumSize: AppButtons.minimumSize,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        textStyle: AppType.button,
        padding: AppButtons.padding,
        minimumSize: AppButtons.minimumSize,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        textStyle: AppType.button,
        padding: AppButtons.padding,
        minimumSize: AppButtons.minimumSize,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        textStyle: AppType.button,
        padding: AppButtons.padding,
        minimumSize: AppButtons.minimumSize,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      labelStyle: AppType.chip.copyWith(
        color: effectiveColorScheme.onSurface,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    ),
    navigationBarTheme: base.navigationBarTheme.copyWith(
      // Schwebende Nav-Pille: transparenter Hintergrund fuer den
      // Glassmorphism-Effekt (BackdropFilter in bottom_navigation_page.dart).
      backgroundColor: (isLight
              ? effectiveColorScheme.surface
              : ultraDarkElevated)
          .withValues(alpha: 0.9),
      elevation: 0,
      height: 64,
      indicatorColor: effectiveColorScheme.primary.withValues(alpha: 0.18),
      surfaceTintColor: Colors.transparent,
      iconTheme: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return const IconThemeData(color: accentGreen, size: 26);
        }
        return IconThemeData(
          color: effectiveColorScheme.onSurfaceVariant,
          size: 24,
        );
      }),
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return TextStyle(
            color: effectiveColorScheme.onSurface,
            fontSize: AppType.sizeCaption,
            fontWeight: FontWeight.w600,
          );
        }
        return TextStyle(
          color: effectiveColorScheme.onSurfaceVariant,
          fontSize: AppType.sizeCaption,
          fontWeight: FontWeight.w500,
        );
      }),
    ),
        // Bottom Navigation mit Liquid Glass Style: glaskapsel-Design
        // mit halbtransparentem Hintergrund und Akzentgrün für selected Items
        bottomNavigationBarTheme: BottomNavigationBarThemeData(
          backgroundColor: Colors.transparent,
          elevation: 0,
          type: BottomNavigationBarType.fixed,
// height removed
          selectedItemColor: accentGreen,
          unselectedItemColor: Colors.white54,
        ),
    navigationRailTheme: base.navigationRailTheme.copyWith(
      backgroundColor: bgColor,
      elevation: 0,
      indicatorColor: effectiveColorScheme.primaryContainer,
      selectedIconTheme: IconThemeData(
        color: effectiveColorScheme.onPrimaryContainer,
        size: 24,
      ),
      unselectedIconTheme: IconThemeData(
        color: effectiveColorScheme.onSurfaceVariant,
        size: 24,
      ),
      selectedLabelTextStyle: TextStyle(
        color: effectiveColorScheme.onSurface,
        fontSize: AppType.sizeCaption,
        fontWeight: FontWeight.w600,
      ),
      unselectedLabelTextStyle: TextStyle(
        color: effectiveColorScheme.onSurfaceVariant,
        fontSize: AppType.sizeCaption,
        fontWeight: FontWeight.w500,
      ),
    ),
    popupMenuTheme: base.popupMenuTheme.copyWith(
      textStyle: AppType.body.copyWith(
        color: popupOnSurfaceColor,
      ),
      labelTextStyle: WidgetStatePropertyAll(
        AppType.body.copyWith(color: popupOnSurfaceColor),
      ),
      iconColor: effectiveColorScheme.primary,
      // Deckend und passend zur Textfarbe (vorher: hell das
      // Original-Scheme, dunkel Pure-Black, Text aber immer
      // onSurface des Liquid-Glass-Schemes).
      color: popupSurfaceColor,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    // Menues (MenuAnchor/DropdownMenu) und Tooltips ebenfalls
    // deckend, falls sie irgendwo zum Einsatz kommen.
    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(popupSurfaceColor),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        elevation: const WidgetStatePropertyAll(8),
      ),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: popupSurfaceColor,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: effectiveColorScheme.outlineVariant),
      ),
      textStyle: AppType.bodySmall.copyWith(color: popupOnSurfaceColor),
    ),
    bannerTheme: MaterialBannerThemeData(
      backgroundColor: popupSurfaceColor,
      surfaceTintColor: Colors.transparent,
      contentTextStyle: AppType.body.copyWith(color: popupOnSurfaceColor),
    ),
    dividerTheme: base.dividerTheme.copyWith(
      color: effectiveColorScheme.outlineVariant,
      thickness: 1,
    ),
    snackBarTheme: SnackBarThemeData(
      // Deckende Volltonfarbe statt secondaryContainer (im dunklen
      // Scheme warmAmber mit Alpha 0.3, also durchscheinend).
      backgroundColor: popupSurfaceColor,
      closeIconColor: popupOnSurfaceColor,
      contentTextStyle: AppType.body.copyWith(
        color: popupOnSurfaceColor,
        fontWeight: FontWeight.w500,
      ),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: effectiveColorScheme.outlineVariant,
          width: 1,
        ),
      ),
      elevation: 8,
      actionTextColor: effectiveColorScheme.primary,
      actionBackgroundColor: Colors.transparent,
    ),
    visualDensity: VisualDensity.adaptivePlatformDensity,
    useMaterial3: true,
    // Explicit TextTheme on the AppType scale (app_typography.dart),
    // so Theme text styles and hard-coded tokens never drift apart.
    // Sizes stay close to the Material defaults the layouts were built
    // with; only the weights/families are unified.
    textTheme: TextTheme(
      displayLarge: AppType.display,
      displayMedium: AppType.screenTitle,
      displaySmall: AppType.displaySmall,
      headlineLarge: AppType.titleLarge,
      headlineMedium: AppType.titleMedium,
      headlineSmall: AppType.headlineSmall,
      titleLarge: AppType.titleLarge.copyWith(fontWeight: FontWeight.w600),
      titleMedium: AppType.titleSmall.copyWith(fontWeight: FontWeight.w500),
      titleSmall: AppType.listTitle,
      bodyLarge: AppType.input,
      bodyMedium: AppType.body,
      bodySmall: AppType.caption,
      labelLarge: AppType.button,
      labelMedium: AppType.chipSmall.copyWith(fontWeight: FontWeight.w500),
      labelSmall: AppType.overlineSmall,
    ).apply(
      displayColor: effectiveColorScheme.onSurface,
      bodyColor: effectiveColorScheme.onSurface,
    ),
  );
}
