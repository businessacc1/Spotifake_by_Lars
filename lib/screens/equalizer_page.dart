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

import 'dart:async';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/constants/app_constants.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/theme/app_typography.dart';
import 'package:musify/utilities/platform_utils.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';

/// Standalone page wrapper around [EqualizerSection]. The settings page
/// embeds the section directly; this stays for any direct navigation.
class EqualizerPage extends StatelessWidget {
  const EqualizerPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        title: Text(
          context.l10n!.equalizer,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      body: const SingleChildScrollView(
        padding: commonSingleChildScrollViewPadding,
        child: Column(
          children: [EqualizerSection(), MiniPlayerBottomSpace()],
        ),
      ),
    );
  }
}

/// Compact equalizer controls for the settings list: enable switch,
/// one row of presets, one slider row per band. Nothing else.
///
/// Renders purely from the persisted values ([equalizerEnabled],
/// [equalizerBandGains], [equalizerBandMetadata]), so it is always
/// adjustable - also with no song loaded and offline. Changes are
/// stored in Hive immediately and applied to the live Android effect
/// by the audio handler as soon as one exists.
class EqualizerSection extends StatefulWidget {
  const EqualizerSection({super.key});

  @override
  State<EqualizerSection> createState() => _EqualizerSectionState();
}

class _EqualizerSectionState extends State<EqualizerSection> {
  bool _enabled = equalizerEnabled.value;
  List<double> _gains = _paddedGains();
  String? _activePreset;
  Timer? _persistTimer;
  bool _persistPending = false;

  static const List<String> _presetIds = [
    'balanced',
    'bassBoost',
    'vocal',
    'trebleBoost',
  ];

  static List<double> _paddedGains() {
    final metadata = equalizerBandMetadata.value;
    final saved = equalizerBandGains.value;
    return List<double>.generate(
      metadata.bandCount,
      (i) => (i < saved.length ? saved[i] : 0.0).clamp(
        metadata.minDecibels,
        metadata.maxDecibels,
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _activePreset = _matchingPreset(_gains);
    // The real band layout is known once a song has played; adapt
    // the rows if it differs from the cached/fallback layout.
    equalizerBandMetadata.addListener(_onMetadataChanged);
    // A backup restore (or sync) rewrites the persisted EQ values
    // while this section may already be built: follow the notifiers
    // instead of showing the pre-restore switch/slider state.
    equalizerEnabled.addListener(_onEnabledChanged);
    equalizerBandGains.addListener(_onGainsChanged);
    // Refresh the cached layout if a song is already playing.
    unawaited(audioHandler.getEqualizerParameters());
  }

  @override
  void dispose() {
    // A slider value that was only debounced so far must not be lost
    // when the section leaves the tree before the timer fires.
    _persistTimer?.cancel();
    if (_persistPending) {
      _persistPending = false;
      unawaited(audioHandler.setEqualizerBandGains(List.of(_gains)));
    }
    equalizerBandMetadata.removeListener(_onMetadataChanged);
    equalizerEnabled.removeListener(_onEnabledChanged);
    equalizerBandGains.removeListener(_onGainsChanged);
    super.dispose();
  }

  void _onMetadataChanged() {
    if (!mounted) return;
    setState(() {
      _gains = _paddedGains();
      _activePreset = _matchingPreset(_gains);
    });
  }

  void _onEnabledChanged() {
    if (!mounted || _enabled == equalizerEnabled.value) return;
    setState(() => _enabled = equalizerEnabled.value);
  }

  void _onGainsChanged() {
    if (!mounted) return;
    final gains = _paddedGains();
    // Echo of our own persist: already shown. Anything else is an
    // external change (restore/sync) and wins over a pending drag
    // persist, which would otherwise overwrite it 300 ms later.
    if (_gainsEqual(gains, _gains)) return;
    _persistTimer?.cancel();
    _persistPending = false;
    setState(() {
      _gains = gains;
      _activePreset = _matchingPreset(_gains);
    });
  }

  bool _gainsEqual(List<double> a, List<double> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if ((a[i] - b[i]).abs() > 0.001) return false;
    }
    return true;
  }

  String? _matchingPreset(List<double> gains) {
    for (final preset in _presetIds) {
      if (_gainsEqual(gains, _presetGains(preset))) return preset;
    }
    return null;
  }

  /// Persists the current slider gains (full list, so bands adjusted
  /// in quick succession cannot overwrite each other via a stale
  /// single-band write). Debounced during a drag, immediate at its end.
  void _schedulePersistGains({bool immediate = false}) {
    _persistTimer?.cancel();
    if (immediate) {
      _persistPending = false;
      unawaited(audioHandler.setEqualizerBandGains(List.of(_gains)));
      return;
    }
    _persistPending = true;
    _persistTimer = Timer(const Duration(milliseconds: 300), () {
      _persistPending = false;
      unawaited(audioHandler.setEqualizerBandGains(List.of(_gains)));
    });
  }

  String _presetName(BuildContext context, String presetId) {
    switch (presetId) {
      case 'bassBoost':
        return context.l10n!.equalizerPresetBassBoost;
      case 'vocal':
        return context.l10n!.equalizerPresetVocal;
      case 'trebleBoost':
        return context.l10n!.equalizerPresetTrebleBoost;
      default:
        return context.l10n!.equalizerPresetBalanced;
    }
  }

  List<double> _presetGains(String preset) {
    final metadata = equalizerBandMetadata.value;
    final bandCount = metadata.bandCount;
    return List<double>.generate(bandCount, (i) {
      final position = bandCount > 1 ? i / (bandCount - 1) : 0.0;
      final gain = switch (preset) {
        'bassBoost' => position < 0.33
            ? 8.0
            : position < 0.66
            ? 3.0
            : -2.0,
        'vocal' => position < 0.2
            ? 2.0
            : position < 0.5
            ? 6.0
            : position < 0.8
            ? 4.0
            : 1.0,
        'trebleBoost' => position < 0.33
            ? -2.0
            : position < 0.66
            ? 2.0
            : 8.0,
        _ => 0.0,
      };
      return gain.clamp(metadata.minDecibels, metadata.maxDecibels);
    });
  }

  void _applyPreset(String preset) {
    final gains = _presetGains(preset);
    _persistTimer?.cancel();
    _persistPending = false;
    setState(() {
      _gains = gains;
      _activePreset = preset;
      // A preset the user picks must be audible: applying gains to a
      // disabled equalizer changed nothing they could hear.
      _enabled = true;
    });
    unawaited(() async {
      await audioHandler.setEqualizerBandGains(gains);
      await audioHandler.setEqualizerEnabled(true);
    }());
  }

  void _resetBands() {
    _persistTimer?.cancel();
    _persistPending = false;
    setState(() {
      _gains = List<double>.filled(_gains.length, 0);
      _activePreset = _matchingPreset(_gains);
    });
    unawaited(audioHandler.resetEqualizerBands());
  }

  String _formatFrequency(double hz) {
    if (hz >= 1000) {
      return hz >= 10000
          ? '${(hz / 1000).toStringAsFixed(0)} kHz'
          : '${(hz / 1000).toStringAsFixed(1)} kHz';
    }
    return '${hz.round()} Hz';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    if (!isAndroidPlatform) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        child: Text(
          context.l10n!.equalizerAndroidOnly,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    final metadata = equalizerBandMetadata.value;
    final min = metadata.minDecibels;
    final max = metadata.maxDecibels;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  context.l10n!.equalizerEnable,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: AppType.sizeListTitle,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(
                  FluentIcons.arrow_clockwise_24_regular,
                  size: 20,
                ),
                tooltip: context.l10n!.equalizerResetBands,
                visualDensity: VisualDensity.compact,
                onPressed: _resetBands,
              ),
              Switch(
                value: _enabled,
                onChanged: (value) {
                  setState(() => _enabled = value);
                  unawaited(audioHandler.setEqualizerEnabled(value));
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        // Single preset row, horizontally scrollable: never wraps
        // into extra lines on narrow screens.
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              for (final presetId in _presetIds) ...[
                ChoiceChip(
                  label: Text(
                    _presetName(context, presetId),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  selected: _activePreset == presetId,
                  showCheckmark: false,
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  backgroundColor: colorScheme.surfaceContainerHighest
                      .withValues(alpha: 0.45),
                  selectedColor: const Color(0xFF02CD41),
                  side: BorderSide(
                    color: _activePreset == presetId
                        ? Colors.transparent
                        : colorScheme.outline.withValues(alpha: 0.25),
                  ),
                  labelStyle: TextStyle(
                    fontSize: AppType.sizeBodySmall,
                    fontWeight: FontWeight.w600,
                    color: _activePreset == presetId
                        ? Colors.black
                        : colorScheme.onSurface,
                  ),
                  onSelected: (_) => _applyPreset(presetId),
                ),
                const SizedBox(width: 8),
              ],
            ],
          ),
        ),
        const SizedBox(height: 4),
        // Slider theme pinned compact so the taller settings sliders
        // do not blow these rows up.
        SliderTheme(
          data: Theme.of(context).sliderTheme.copyWith(
            trackHeight: 4,
            thumbSize: WidgetStateProperty.all(const Size(10, 24)),
          ),
          child: Column(
            children: List.generate(metadata.bandCount, (index) {
              final gain = index < _gains.length ? _gains[index] : 0.0;
              final safeGain = max > min ? gain.clamp(min, max) : min;

              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Row(
                  children: [
                    SizedBox(
                      width: 56,
                      child: Text(
                        _formatFrequency(metadata.frequencies[index]),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: AppType.sizeBodySmall,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Slider(
                        value: safeGain,
                        min: min,
                        max: max,
                        divisions: max > min
                            ? ((max - min) * 2).round().clamp(1, 200)
                            : null,
                        label: '${safeGain.toStringAsFixed(1)} dB',
                        onChanged: max > min
                            ? (value) {
                                setState(() {
                                  if (index < _gains.length) {
                                    _gains[index] = value;
                                  }
                                  _activePreset = null;
                                });
                                // Persist during the drag (debounced),
                                // not only on release: leaving the page
                                // or the app dying mid-drag must not
                                // lose the value shown.
                                _schedulePersistGains();
                              }
                            : null,
                        onChangeEnd: (_) =>
                            _schedulePersistGains(immediate: true),
                      ),
                    ),
                    SizedBox(
                      width: 54,
                      child: Text(
                        '${safeGain.toStringAsFixed(1)} dB',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: AppType.sizeCaption,
                          fontWeight: FontWeight.w600,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
          ),
        ),
      ],
    );
  }
}
