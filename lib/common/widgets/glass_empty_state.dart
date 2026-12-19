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
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/theme/app_typography.dart';
import 'package:musify/theme/liquid_glass.dart';

/// A glassmorphism empty state widget with Liquid Glass styling.
class GlassEmptyState extends StatelessWidget {
  const GlassEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.action,
    this.opacity = 0.06,
    this.radius = 24,
    this.padding = const EdgeInsets.all(32),
    this.iconSize = 56,
    this.iconColor,
    this.showAnimation = true,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? action;
  final double opacity;
  final double radius;
  final EdgeInsetsGeometry padding;
  final double iconSize;
  final Color? iconColor;
  final bool showAnimation;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final effectiveIconColor = iconColor ?? accentGreen;

    return Center(
      child: LiquidGlassContainer(
        radius: radius,
        opacity: opacity,
        padding: padding,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _AnimatedIcon(
              icon: icon,
              size: iconSize,
              color: effectiveIconColor,
              enabled: showAnimation,
            ),
            const SizedBox(height: 20),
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
            if (subtitle != null) ...[
              const SizedBox(height: 10),
              Text(
                subtitle!,
                style: TextStyle(
                  color: colorScheme.onSurfaceVariant,
                  fontSize: AppType.sizeListTitle,
                  height: 1.4,
                ),
                textAlign: TextAlign.center,
              ),
            ],
            if (action != null) ...[
              const SizedBox(height: 24),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}

class _AnimatedIcon extends StatefulWidget {
  const _AnimatedIcon({
    required this.icon,
    required this.size,
    required this.color,
    this.enabled = true,
  });

  final IconData icon;
  final double size;
  final Color color;
  final bool enabled;

  @override
  State<_AnimatedIcon> createState() => _AnimatedIconState();
}

class _AnimatedIconState extends State<_AnimatedIcon>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _scaleAnimation;
  late Animation<double> _opacityAnimation;

  @override
  void initState() {
    super.initState();
    if (widget.enabled) {
      _controller = AnimationController(
        duration: const Duration(milliseconds: 1200),
        vsync: this,
      )..repeat(reverse: true);
      _scaleAnimation = Tween<double>(begin: 0.95, end: 1.05).animate(
        CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
      );
      _opacityAnimation = Tween<double>(begin: 0.7, end: 1.0).animate(
        CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
      );
    }
  }

  @override
  void dispose() {
    if (widget.enabled) _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) {
      return Icon(widget.icon, size: widget.size, color: widget.color);
    }

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return Transform.scale(
          scale: _scaleAnimation.value,
          child: Opacity(
            opacity: _opacityAnimation.value,
            child: Icon(widget.icon, size: widget.size, color: widget.color),
          ),
        );
      },
    );
  }
}

/// Pre-defined empty state variants for common scenarios.
class GlassEmptyStateVariants {
  /// No music/library content found.
  static Widget noMusic({
    required BuildContext context,
    VoidCallback? onAction,
    String? actionLabel,
  }) {
    return GlassEmptyState(
      icon: FluentIcons.music_note_2_24_regular,
      title: context.l10n!.noMusicFound,
      subtitle: context.l10n!.noMusicFoundDescription,
      action: onAction != null
          ? LiquidGlassAccentCard(
              radius: 12,
              filled: true,
              padding: EdgeInsets.zero, // button padding is the pill (AppButtons)
              child: TextButton(
                onPressed: onAction,
                style: AppButtons.text(foregroundColor: ultraDark),
                child: Text(
                  actionLabel ?? context.l10n!.addMusic,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            )
          : null,
    );
  }

  /// No search results.
  static Widget noSearchResults({
    required BuildContext context,
    String? query,
    VoidCallback? onClearSearch,
  }) {
    return GlassEmptyState(
      icon: FluentIcons.search_24_regular,
      title: context.l10n!.noResultsFound,
      subtitle: query != null
          ? context.l10n!.noResultsForQuery(query)
          : context.l10n!.tryDifferentSearchTerms,
      action: onClearSearch != null
          ? LiquidGlassContainer(
              radius: 12,
              opacity: 0.06,
              padding: EdgeInsets.zero, // button padding is the pill (AppButtons)
              child: TextButton(
                onPressed: onClearSearch,
                style: AppButtons.text(),
                child: Text(
                  context.l10n!.clearSearch,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
              ),
            )
          : null,
    );
  }

  /// No internet connection.
  static Widget noConnection({
    required BuildContext context,
    VoidCallback? onRetry,
  }) {
    return GlassEmptyState(
      icon: FluentIcons.wifi_off_24_regular,
      title: context.l10n!.noInternetConnection,
      subtitle: context.l10n!.checkConnectionAndRetry,
      action: onRetry != null
          ? LiquidGlassAccentCard(
              radius: 12,
              filled: true,
              padding: EdgeInsets.zero, // button padding is the pill (AppButtons)
              child: TextButton(
                onPressed: onRetry,
                style: AppButtons.text(foregroundColor: ultraDark),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(FluentIcons.arrow_clockwise_24_regular, size: 18),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        context.l10n!.retry,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            )
          : null,
    );
  }

  /// No playlists created.
  static Widget noPlaylists({
    required BuildContext context,
    VoidCallback? onCreate,
  }) {
    return GlassEmptyState(
      icon: Icons.music_note,
      title: context.l10n!.noPlaylists,
      subtitle: context.l10n!.createYourFirstPlaylist,
      action: onCreate != null
          ? LiquidGlassAccentCard(
              radius: 12,
              filled: true,
              padding: EdgeInsets.zero, // button padding is the pill (AppButtons)
              child: TextButton(
                onPressed: onCreate,
                style: AppButtons.text(foregroundColor: ultraDark),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(FluentIcons.add_24_regular, size: 18),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        context.l10n!.createPlaylist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            )
          : null,
    );
  }

  /// No downloads/offline content.
  static Widget noDownloads({
    required BuildContext context,
    VoidCallback? onDownload,
  }) {
    return GlassEmptyState(
      icon: Icons.music_note,
      title: context.l10n!.noDownloads,
      subtitle: context.l10n!.downloadMusicForOfflineListening,
      action: onDownload != null
          ? LiquidGlassAccentCard(
              radius: 12,
              filled: true,
              padding: EdgeInsets.zero, // button padding is the pill (AppButtons)
              child: TextButton(
                onPressed: onDownload,
                style: AppButtons.text(foregroundColor: ultraDark),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.music_note, size: 18),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        context.l10n!.downloadMusic,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            )
          : null,
    );
  }

  /// Generic error state.
  static Widget error({
    required BuildContext context,
    String? message,
    VoidCallback? onRetry,
  }) {
    return GlassEmptyState(
      icon: FluentIcons.error_circle_24_regular,
      title: context.l10n!.somethingWentWrong,
      subtitle: message ?? context.l10n!.tryAgainLater,
      iconColor: Theme.of(context).colorScheme.error,
      action: onRetry != null
          ? LiquidGlassAccentCard(
              radius: 12,
              filled: true,
              padding: EdgeInsets.zero, // button padding is the pill (AppButtons)
              child: TextButton(
                onPressed: onRetry,
                style: AppButtons.text(foregroundColor: ultraDark),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(FluentIcons.arrow_clockwise_24_regular, size: 18),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        context.l10n!.retry,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            )
          : null,
    );
  }

}
