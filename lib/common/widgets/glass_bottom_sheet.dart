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

/// A glassmorphism bottom sheet with Liquid Glass styling.
class GlassBottomSheet extends StatelessWidget {
  const GlassBottomSheet({
    super.key,
    required this.child,
    this.radius = 28,
    this.opacity = 1.0,
    this.padding = const EdgeInsets.all(24),
    this.enableDrag = true,
    this.isDismissible = true,
    this.showDragHandle = true,
  });

  final Widget child;
  final double radius;
  final double opacity;
  final EdgeInsetsGeometry padding;
  final bool enableDrag;
  final bool isDismissible;
  final bool showDragHandle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    // Themeabhaengig deckend, damit Text im Light-Mode lesbar
    // bleibt (A1).
    final background =
        isLight ? theme.colorScheme.surfaceContainerLow : ultraDarkElevated;
    return Container(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(radius)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.vertical(top: Radius.circular(radius)),
        child: Container(
          color: background,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showDragHandle) const _DragHandle(),
              Flexible(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * 0.85,
                  ),
                  child: SingleChildScrollView(
                    padding: padding,
                    child: child,
                  ),
                ),
              ),
              // Safe area padding for bottom
              SizedBox(height: MediaQuery.of(context).padding.bottom),
            ],
          ),
        ),
      ),
    );
  }

  /// Shows the bottom sheet.
  static Future<T?> show<T>({
    required BuildContext context,
    required Widget child,
    double radius = 28,
    double opacity = 1.0,
    EdgeInsetsGeometry padding = const EdgeInsets.all(24),
    bool enableDrag = true,
    bool isDismissible = true,
    bool showDragHandle = true,
    Color? barrierColor,
  }) {
    final theme = Theme.of(context);
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      // Deckende Volltonfarbe auch auf der Sheet-Huelle selbst.
      backgroundColor: theme.brightness == Brightness.light
          ? theme.colorScheme.surfaceContainerLow
          : ultraDarkElevated,
      barrierColor: barrierColor ?? Colors.black54,
      enableDrag: enableDrag,
      isDismissible: isDismissible,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(radius)),
      ),
      builder: (context) => GlassBottomSheet(
        radius: radius,
        opacity: opacity,
        padding: padding,
        enableDrag: enableDrag,
        isDismissible: isDismissible,
        showDragHandle: showDragHandle,
        child: child,
      ),
    );
  }
}

class _DragHandle extends StatelessWidget {
  const _DragHandle();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Center(
        child: LiquidGlassContainer(
          radius: 3,
          color: colorScheme.surfaceContainerHigh,
          opacity: 1.0,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Container(
            width: 36,
            height: 5,
            decoration: BoxDecoration(
              color: colorScheme.onSurfaceVariant,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        ),
      ),
    );
  }
}

/// A glassmorphism action sheet with a list of actions.
class GlassActionSheet extends StatelessWidget {
  const GlassActionSheet({
    super.key,
    this.title,
    this.icon,
    required this.actions,
    this.cancelAction,
    this.radius = 28,
    this.opacity = 1.0,
  });

  final String? title;
  final Widget? icon;
  final List<GlassActionSheetAction> actions;
  final GlassActionSheetAction? cancelAction;
  final double radius;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return GlassBottomSheet(
      radius: radius,
      opacity: opacity,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null || icon != null) ...[
            if (icon != null) ...[
              Center(
                child: IconTheme(
                  data: IconThemeData(color: accentGreen, size: 32),
                  child: icon!,
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (title != null)
              Text(
                title!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colorScheme.onSurface,
                  fontWeight: FontWeight.w600,
                  fontSize: AppType.sizeTitleMedium,
                ),
                textAlign: TextAlign.center,
              ),
            const SizedBox(height: 16),
          ],
          ...actions.map((action) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: action,
              )),
          if (cancelAction != null) ...[
            const SizedBox(height: 8),
            cancelAction!,
          ],
        ],
      ),
    );
  }
}

/// An action button for [GlassActionSheet].
class GlassActionSheetAction extends StatelessWidget {
  const GlassActionSheetAction.primary({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.isDestructive = false,
  }) : _variant = _ActionSheetActionVariant.primary;

  const GlassActionSheetAction.secondary({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
      this.isDestructive = false,
  }) : _variant = _ActionSheetActionVariant.secondary;

  final String label;
  final VoidCallback? onPressed;
  final Widget? icon;
  final bool isDestructive;
  final _ActionSheetActionVariant _variant;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final destructiveColor = colorScheme.error;

    switch (_variant) {
      case _ActionSheetActionVariant.primary:
        return LiquidGlassAccentCard(
          radius: 16,
          filled: true,
          color: isDestructive ? destructiveColor : null,
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onPressed,
              borderRadius: BorderRadius.circular(16),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon != null) ...[
                      IconTheme(
                        data: IconThemeData(
                          color: isDestructive ? Colors.white : ultraDark,
                          size: 20,
                        ),
                        child: icon!,
                      ),
                      const SizedBox(width: 12),
                    ],
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: isDestructive ? Colors.white : ultraDark,
                          fontWeight: FontWeight.w600,
                          fontSize: AppType.sizeTitleSmall,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      case _ActionSheetActionVariant.secondary:
        return LiquidGlassContainer(
          radius: 16,
          // Deckende Volltonfarbe, abgesetzt von der Sheetflaeche.
          color: colorScheme.surfaceContainerHigh,
          opacity: 1.0,
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onPressed,
              borderRadius: BorderRadius.circular(16),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon != null) ...[
                      IconTheme(
                        data: IconThemeData(
                          color: colorScheme.onSurface,
                          size: 20,
                        ),
                        child: icon!,
                      ),
                      const SizedBox(width: 12),
                    ],
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colorScheme.onSurface,
                          fontWeight: FontWeight.w500,
                          fontSize: AppType.sizeTitleSmall,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
    }
  }
}

enum _ActionSheetActionVariant { primary, secondary }