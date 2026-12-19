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

/// A glassmorphism loading indicator with Liquid Glass styling.
class GlassLoadingIndicator extends StatelessWidget {
  const GlassLoadingIndicator({
    super.key,
    this.size = 28,
    this.strokeWidth = 3,
    this.color = accentGreen,
    this.backgroundColor,
    this.opacity = 0.06,
    this.radius = 16,
    this.padding = const EdgeInsets.all(20),
  });

  final double size;
  final double strokeWidth;
  final Color color;
  final Color? backgroundColor;
  final double opacity;
  final double radius;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final effectiveBackgroundColor = backgroundColor ?? glassBorder;

    return LiquidGlassContainer(
      radius: radius,
      opacity: opacity,
      padding: padding,
      child: SizedBox(
        width: size,
        height: size,
        child: CircularProgressIndicator(
          strokeWidth: strokeWidth,
          valueColor: AlwaysStoppedAnimation<Color>(color),
          backgroundColor: effectiveBackgroundColor,
        ),
      ),
    );
  }
}

/// A loading overlay for full-screen loading. The card is a
/// pop-up surface: fully opaque solid color, never transparent.
class GlassLoadingOverlay extends StatelessWidget {
  const GlassLoadingOverlay({
    super.key,
    this.message,
    this.showMessage = true,
    this.indicatorSize = 48,
    this.indicatorStrokeWidth = 4,
    this.opacity = 1.0,
    this.radius = 24,
    this.barrierColor = Colors.black54,
  });

  final String? message;
  final bool showMessage;
  final double indicatorSize;
  final double indicatorStrokeWidth;
  final double opacity;
  final double radius;
  final Color barrierColor;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Stack(
      children: [
        ModalBarrier(color: barrierColor, dismissible: false),
        Center(
          child: LiquidGlassContainer(
            radius: radius,
            opacity: opacity < 1.0 ? 1.0 : opacity,
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: indicatorSize,
                  height: indicatorSize,
                  child: CircularProgressIndicator(
                    strokeWidth: indicatorStrokeWidth,
                    valueColor: const AlwaysStoppedAnimation<Color>(accentGreen),
                    backgroundColor: glassBorder,
                  ),
                ),
                if (showMessage && message != null) ...[
                  const SizedBox(height: 20),
                  Text(
                    message!,
                    style: TextStyle(
                      color: colorScheme.onSurface,
                      fontWeight: FontWeight.w500,
                      fontSize: AppType.sizeTitleSmall,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Shows the loading overlay.
  static void show(
    BuildContext context, {
    String? message,
    bool showMessage = true,
    Color barrierColor = Colors.black54,
  }) {
    showDialog(
      context: context,
      barrierDismissible: false,
      barrierColor: barrierColor,
      builder: (context) => GlassLoadingOverlay(
        message: message,
        showMessage: showMessage,
        barrierColor: barrierColor,
      ),
    );
  }

  /// Hides the loading overlay.
  static void hide(BuildContext context) {
    Navigator.of(context, rootNavigator: true).pop();
  }
}

/// A glassmorphism shimmer loading placeholder for content.
class GlassShimmerPlaceholder extends StatefulWidget {
  const GlassShimmerPlaceholder({
    super.key,
    required this.child,
    this.isLoading = true,
    this.baseColor,
    this.highlightColor,
    this.opacity = 0.06,
    this.radius = 12,
  });

  final Widget child;
  final bool isLoading;
  final Color? baseColor;
  final Color? highlightColor;
  final double opacity;
  final double radius;

  @override
  State<GlassShimmerPlaceholder> createState() => _GlassShimmerPlaceholderState();
}

class _GlassShimmerPlaceholderState extends State<GlassShimmerPlaceholder>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _animation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 1500),
      vsync: this,
    )..repeat(reverse: true);
    _animation = Tween<double>(begin: 0.4, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isLoading) return widget.child;

    final baseColor = widget.baseColor ?? glassWhite;
    final highlightColor = widget.highlightColor ?? glassWhite.withValues(alpha: 0.3);

    return LiquidGlassContainer(
      radius: widget.radius,
      opacity: widget.opacity,
      child: AnimatedBuilder(
        animation: _animation,
        builder: (context, child) {
          return ShaderMask(
            shaderCallback: (bounds) {
              return LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [
                  baseColor.withValues(alpha: _animation.value * 0.5),
                  highlightColor.withValues(alpha: _animation.value),
                  baseColor.withValues(alpha: _animation.value * 0.5),
                ],
                stops: const [0.0, 0.5, 1.0],
                transform: GradientRotation(_controller.value * 3.14159),
              ).createShader(bounds);
            },
            blendMode: BlendMode.srcATop,
            child: widget.child,
          );
        },
      ),
    );
  }
}

/// A glassmorphism skeleton loader for lists and cards.
class GlassSkeletonLoader extends StatelessWidget {
  const GlassSkeletonLoader({
    super.key,
    this.width = double.infinity,
    this.height = 16,
    this.radius = 8,
    this.opacity = 0.06,
    this.animationDuration = const Duration(milliseconds: 1200),
  });

  final double width;
  final double height;
  final double radius;
  final double opacity;
  final Duration animationDuration;

  @override
  Widget build(BuildContext context) {
    return LiquidGlassContainer(
      radius: radius,
      opacity: opacity,
      child: _SkeletonAnimation(
        width: width,
        height: height,
        animationDuration: animationDuration,
      ),
    );
  }
}

class _SkeletonAnimation extends StatefulWidget {
  const _SkeletonAnimation({
    required this.width,
    required this.height,
    required this.animationDuration,
  });

  final double width;
  final double height;
  final Duration animationDuration;

  @override
  State<_SkeletonAnimation> createState() => _SkeletonAnimationState();
}

class _SkeletonAnimationState extends State<_SkeletonAnimation>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: widget.animationDuration,
      vsync: this,
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            gradient: LinearGradient(
              begin: Alignment(-1.0 + _controller.value * 2, 0),
              end: Alignment(1.0 + _controller.value * 2, 0),
              colors: [
                glassWhite.withValues(alpha: 0.04),
                glassWhite.withValues(alpha: 0.1),
                glassWhite.withValues(alpha: 0.04),
              ],
              stops: const [0.0, 0.5, 1.0],
            ),
          ),
        );
      },
    );
  }
}

/// A glassmorphism circular progress indicator for inline use.
class GlassCircularProgress extends StatelessWidget {
  const GlassCircularProgress({
    super.key,
    this.size = 20,
    this.strokeWidth = 2.5,
    this.color = accentGreen,
    this.backgroundColor,
    this.value,
  });

  final double size;
  final double strokeWidth;
  final Color color;
  final Color? backgroundColor;
  final double? value;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CircularProgressIndicator(
        strokeWidth: strokeWidth,
        valueColor: AlwaysStoppedAnimation<Color>(color),
        backgroundColor: backgroundColor ?? glassBorder,
        value: value,
      ),
    );
  }
}

/// A glassmorphism linear progress indicator.
class GlassLinearProgress extends StatelessWidget {
  const GlassLinearProgress({
    super.key,
    this.height = 4,
    this.color = accentGreen,
    this.backgroundColor,
    this.value,
    this.borderRadius = 2,
  });

  final double height;
  final Color color;
  final Color? backgroundColor;
  final double? value;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: LinearProgressIndicator(
        minHeight: height,
        valueColor: AlwaysStoppedAnimation<Color>(color),
        backgroundColor: backgroundColor ?? glassBorder,
        value: value,
        borderRadius: BorderRadius.circular(borderRadius),
      ),
    );
  }
}