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

/// A glassmorphism dialog container with Liquid Glass styling.
class GlassDialog extends StatelessWidget {
  const GlassDialog({
    super.key,
    required this.child,
    this.radius = 24,
    this.opacity = 1.0,
    this.padding = const EdgeInsets.all(24),
    this.maxWidth = 400,
  });

  final Widget child;
  final double radius;
  final double opacity;
  final EdgeInsetsGeometry padding;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    return Dialog(
      // Deckende Volltonfarbe auch auf der Dialog-Huelle selbst,
      // nicht nur im inneren Container.
      backgroundColor:
          isLight ? theme.colorScheme.surfaceContainerLow : ultraDarkElevated,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: maxWidth,
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            // Fully opaque and theme-aware: dialogs must not show the
            // page through them, and text stays readable in light
            // mode (A1).
            color: isLight
                ? theme.colorScheme.surfaceContainerLow
                : ultraDarkElevated,
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(
              color: isLight ? theme.colorScheme.outlineVariant : glassBorder,
            ),
          ),
          // Lange Inhalte scrollen statt zu ueberlaufen (A4).
          child: SingleChildScrollView(child: child),
        ),
      ),
    );
  }
}

/// A glassmorphism alert dialog with title, content, and actions.
class GlassAlertDialog extends StatelessWidget {
  const GlassAlertDialog({
    super.key,
    this.icon,
    this.iconColor,
    required this.title,
    this.content,
    required this.actions,
    this.radius = 24,
    this.opacity = 1.0,
  });

  final Widget? icon;
  final Color? iconColor;
  final String title;
  final Widget? content;
  final List<Widget> actions;
  final double radius;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return GlassDialog(
      radius: radius,
      opacity: opacity,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (icon != null) ...[
            Center(
              child: IconTheme(
                data: IconThemeData(
                  color: iconColor ?? accentGreen,
                  size: 32,
                ),
                child: icon!,
              ),
            ),
            const SizedBox(height: 16),
          ],
          Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colorScheme.onSurface,
              fontWeight: FontWeight.w600,
              fontSize: AppType.sizeTitleMedium,
            ),
            textAlign: TextAlign.center,
          ),
          if (content != null) ...[
            const SizedBox(height: 12),
            content!,
          ],
          const SizedBox(height: 24),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            runSpacing: 12,
            children: actions,
          ),
        ],
      ),
    );
  }
}

/// Pre-styled glass action buttons for dialogs.
class GlassDialogAction extends StatelessWidget {
  const GlassDialogAction.text({
    super.key,
    required this.label,
    required this.onPressed,
    this.isDestructive = false,
    this.isPrimary = false,
  }) : _variant = _DialogActionVariant.text;

  const GlassDialogAction.filled({
    super.key,
    required this.label,
    required this.onPressed,
    this.isDestructive = false,
    this.isPrimary = true,
  }) : _variant = _DialogActionVariant.filled;

  const GlassDialogAction.outlined({
    super.key,
    required this.label,
    required this.onPressed,
    this.isDestructive = false,
    this.isPrimary = false,
  }) : _variant = _DialogActionVariant.outlined;

  final String label;
  final VoidCallback? onPressed;
  final bool isDestructive;
  final bool isPrimary;
  final _DialogActionVariant _variant;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final destructiveColor = colorScheme.error;

    switch (_variant) {
      case _DialogActionVariant.filled:
        return LiquidGlassAccentCard(
          radius: 12,
          filled: true,
          color: isDestructive ? destructiveColor : null,
          // No container padding: the button padding (AppButtons) is
          // the whole pill, otherwise the action grows twice.
          padding: EdgeInsets.zero,
          child: TextButton(
            onPressed: onPressed,
            style: AppButtons.text(
              foregroundColor: isDestructive ? Colors.white : ultraDark,
            ),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        );
      case _DialogActionVariant.outlined:
        return LiquidGlassContainer(
          radius: 12,
          // Deckende Volltonfarbe, abgesetzt von der Dialogflaeche.
          color: colorScheme.surfaceContainerHigh,
          opacity: 1.0,
          padding: EdgeInsets.zero,
          child: TextButton(
            onPressed: onPressed,
            style: AppButtons.text(
              foregroundColor:
                  isDestructive ? destructiveColor : colorScheme.onSurface,
            ),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
          ),
        );
      case _DialogActionVariant.text:
        return TextButton(
          onPressed: onPressed,
          style: AppButtons.text(
            foregroundColor: isDestructive ? destructiveColor : accentGreen,
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        );
    }
  }
}

enum _DialogActionVariant { text, filled, outlined }