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

import 'package:audio_service/audio_service.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/constants/app_constants.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/screens/equalizer_page.dart';
import 'package:musify/screens/search_page.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/data_manager.dart';
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/services/local_sync_service.dart';
import 'package:musify/services/playlist_download_service.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/services/song_name_overrides.dart';
import 'package:musify/theme/app_themes.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/utilities/listening_stats_utils.dart';
import 'package:musify/utilities/platform_utils.dart';
import 'package:musify/utilities/sport_mode.dart';
import 'package:musify/widgets/confirmation_dialog.dart';
import 'package:musify/widgets/custom_bar.dart';
import 'package:musify/widgets/listening_spline_chart.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';
import 'package:musify/widgets/section_header.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final content = Theme(
      data: Theme.of(context).copyWith(
        sliderTheme: Theme.of(context).sliderTheme.copyWith(
          trackHeight: 8,
          thumbSize: WidgetStateProperty.all(const Size(10, 34)),
        ),
      ),
      child: Column(
        children: <Widget>[
          _buildPreferencesSection(context),
          _buildSportSection(context),
          // Reaktiv auf Offline-Umschalten in dieser Seite (A9).
          ValueListenableBuilder<bool>(
            valueListenable: offlineMode,
            builder: (_, isOffline, __) => isOffline
                ? const SizedBox.shrink()
                : _buildOnlineFeaturesSection(context),
          ),
          _buildEqualizerSection(context),
          _buildToolsSection(context),
          _buildStatisticsSection(context),
          const SizedBox(height: 20),
          const MiniPlayerBottomSpace(),
        ],
      ),
    );

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        title: Text(
          context.l10n!.settings,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      body: SingleChildScrollView(
        padding: commonSingleChildScrollViewPadding,
        child: isDesktopPlatform
            ? Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 880),
                  child: content,
                ),
              )
            : content,
      ),
    );
  }

  Widget _buildPreferencesSection(BuildContext context) {
    return Column(
      children: [
        SectionHeader(
          title: context.l10n!.preferences,
          icon: FluentIcons.options_24_filled,
        ),
        if (themeMode == ThemeMode.dark)
          CustomBar(
            context.l10n!.pureBlackTheme,
            FluentIcons.color_background_24_regular,
            clean: true,
            trailing: Switch(
              value: usePureBlackColor.value,
              onChanged: (value) => _togglePureBlack(context, value),
            ),
          ),
        ValueListenableBuilder<bool>(
          valueListenable: syncedLyricsEnabled,
          builder: (_, value, __) {
            return CustomBar(
              context.l10n!.syncedLyrics,
              FluentIcons.text_quote_24_regular,
              clean: true,
              trailing: Switch(
                value: value,
                onChanged: (value) => _toggleSyncedLyrics(context, value),
              ),
            );
          },
        ),
        ValueListenableBuilder<bool>(
          valueListenable: batterySaverEnabled,
          builder: (_, value, __) {
            return CustomBar(
              context.l10n!.batterySaver,
              FluentIcons.battery_saver_24_regular,
              clean: true,
              trailing: Switch(
                value: value,
                onChanged: (value) => _toggleBatterySaver(context, value),
              ),
            );
          },
        ),
        ValueListenableBuilder<bool>(
          valueListenable: wrappedEnabled,
          builder: (_, value, __) {
            return CustomBar(
              context.l10n!.listeningStats,
              FluentIcons.clock_24_regular,
              clean: true,
              trailing: Switch(
                value: value,
                onChanged: (value) => _toggleWrapped(context, value),
              ),
            );
          },
        ),
        ValueListenableBuilder<bool>(
          valueListenable: offlineMode,
          builder: (_, value, __) {
            return CustomBar(
              context.l10n!.offlineMode,
              FluentIcons.cloud_off_24_regular,
              clean: true,
              trailing: Switch(
                value: value,
                onChanged: (value) => _toggleOfflineMode(context, value),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildSportSection(BuildContext context) {
    return Column(
      children: [
        SectionHeader(
          title: context.l10n!.sportMode,
          icon: FluentIcons.trophy_24_filled,
        ),
        ValueListenableBuilder<String?>(
          valueListenable: sportPlaylistId,
          builder: (_, playlistId, __) {
            final title = sportPlaylistTitle(playlistId);
            return CustomBar(
              context.l10n!.sportPlaylist,
              FluentIcons.text_bullet_list_24_filled,
              clean: true,
              description: title ?? context.l10n!.sportNoneChosen,
              trailing: const Icon(
                FluentIcons.chevron_right_24_regular,
                size: 22,
              ),
              onTap: () async {
                final picked = await showSportPlaylistPicker(context);
                if (!context.mounted || picked == null) return;
                await saveSportPlaylist(picked);
                if (context.mounted) {
                  showToast(context, context.l10n!.sportPlaylistSaved);
                }
              },
            );
          },
        ),
        // App-Auswahl (v5.3.0 Punkt 15): Preset, keine App oder
        // eigene Eingabe. Reaktiv auf ID + eigene Eingabe, damit
        // Beschreibung und Start-Zeile sofort stimmen.
        ValueListenableBuilder<String>(
          valueListenable: sportAppId,
          builder: (_, __, ___) {
            return ValueListenableBuilder<String>(
              valueListenable: sportAppCustom,
              builder: (_, __, ___) {
                final appLabel = sportAppLabel(context);
                return Column(
                  children: [
                    CustomBar(
                      context.l10n!.sportApp,
                      FluentIcons.apps_list_24_filled,
                      clean: true,
                      description: appLabel,
                      trailing: const Icon(
                        FluentIcons.chevron_right_24_regular,
                        size: 22,
                      ),
                      onTap: () async {
                        final saved = await showSportAppPicker(context);
                        if (saved && context.mounted) {
                          showToast(context, context.l10n!.sportAppSaved);
                        }
                      },
                    ),
                    CustomBar(
                      context.l10n!.sportStart,
                      FluentIcons.play_circle_24_filled,
                      clean: true,
                      description: sportAppId.value == sportAppNoneId
                          ? context.l10n!.sportStartDescriptionNoApp
                          : context.l10n!.sportStartDescription(appLabel),
                      onTap: () => startSportMode(context),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ],
    );
  }

  Widget _buildStatisticsSection(BuildContext context) {
    // Live from listeningStatsService: rebuilds whenever the stats
    // change (revision) or a song is renamed/restored, so spline/year
    // total/top songs and the Wrapped entry never show a cached
    // snapshot or the original name of a renamed top song.
    return AnimatedBuilder(
      animation: Listenable.merge([
        listeningStatsService.revision,
        songNameOverrides,
      ]),
      builder: (context, _) {
        // Statistics count the calendar year from 1 January; only the
        // Wrapped entry below still points at the finished previous
        // year during January.
        final year = listeningStatsService.currentYear;
        final wrappedYear = listeningStatsService.year;
        final totalSeconds = listeningStatsService.totalSecondsForYear(year);
        final topSongs = listeningStatsService.topSongsForYear(
          year,
          limit: 3,
        );
        final minutes = listeningStatsDisplayMinutes(
          totalSeconds,
          hasQualifiedSongs: topSongs.isNotEmpty,
        );

        return Column(
          children: [
            SectionHeader(
              title: context.l10n!.statistics,
              icon: FluentIcons.data_usage_24_filled,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
              child: ListeningSplineChart(
                monthlyMinutes: listeningStatsService.monthlyListeningMinutes,
              ),
            ),
            CustomBar(
              context.l10n!.statisticsYearTotal(year.toString()),
              FluentIcons.clock_24_regular,
              clean: true,
              description: '$minutes ${context.l10n!.minutesListened}',
            ),
            CustomBar(
              context.l10n!.topSongs,
              FluentIcons.music_note_1_24_regular,
              clean: true,
              description: topSongs.isEmpty
                  ? null
                  : topSongs
                        .map(
                          (s) => displaySongTitle(
                            s['ytid'],
                            s['title']?.toString() ?? '',
                          ),
                        )
                        .where((t) => t.isNotEmpty)
                        .join(', '),
            ),
            // Wrapped lives only here (v5.3.0): always available with
            // live data, no annual-window gate and no entry on Home
            // anymore. In January it is the finished previous year.
            CustomBar(
              context.l10n!.wrappedOpen(wrappedYear.toString()),
              FluentIcons.sparkle_24_filled,
              clean: true,
              description: context.l10n!.statisticsDescription,
              trailing: const Icon(
                FluentIcons.chevron_right_24_regular,
                size: 22,
              ),
              onTap: () {
                listeningStatsService.recordListeningSessionProgress();
                context.push(NavigationManager.wrappedPath);
              },
            ),
          ],
        );
      },
    );
  }

  Widget _buildOnlineFeaturesSection(BuildContext context) {
    return Column(
      children: [
        SectionHeader(
          title: context.l10n!.playback,
          icon: FluentIcons.play_24_filled,
        ),
        ValueListenableBuilder<bool>(
          valueListenable: sponsorBlockSupport,
          builder: (_, value, __) {
            return CustomBar(
              'SponsorBlock',
              FluentIcons.cut_24_regular,
              clean: true,
              trailing: Switch(
                value: value,
                onChanged: (value) => _toggleSponsorBlock(context, value),
              ),
            );
          },
        ),
        ValueListenableBuilder<bool>(
          valueListenable: playNextSongAutomatically,
          builder: (_, value, __) {
            return CustomBar(
              context.l10n!.automaticSongPicker,
              FluentIcons.music_note_2_play_20_regular,
              clean: true,
              trailing: Switch(
                value: value,
                onChanged: (value) {
                  _toggleAutoPlayNext(context, value);
                  showToast(context, context.l10n!.settingChangedMsg);
                },
              ),
            );
          },
        ),
        ValueListenableBuilder<bool>(
          valueListenable: externalRecommendations,
          builder: (_, value, __) {
            return CustomBar(
              context.l10n!.externalRecommendations,
              FluentIcons.channel_share_24_regular,
              clean: true,
              trailing: Switch(
                value: value,
                onChanged: (value) =>
                    _toggleExternalRecommendations(context, value),
              ),
            );
          },
        ),
        ValueListenableBuilder<bool>(
          valueListenable: crossfadeEnabled,
          builder: (_, value, __) {
            return CustomBar(
              context.l10n!.crossfade,
              FluentIcons.arrow_flow_up_right_24_regular,
              clean: true,
              trailing: Switch(
                value: value,
                onChanged: (value) => _toggleCrossfade(context, value),
              ),
            );
          },
        ),
        ValueListenableBuilder<int>(
          valueListenable: crossfadeDurationSeconds,
          builder: (_, value, __) {
            return CustomBar(
              context.l10n!.crossfadeDuration,
              FluentIcons.timer_24_regular,
              clean: true,
              description: '${value.clamp(0, 12)}s',
              trailing: SizedBox(
                width: (MediaQuery.sizeOf(context).width * 0.38).clamp(104.0, 168.0),
                child: Slider(
                  value: value.toDouble().clamp(0, 12),
                  min: 0,
                  max: 12,
                  divisions: 12,
                  label: '${value.clamp(0, 12)}s',
                  onChanged: (v) =>
                      _changeCrossfadeDuration(context, v.round()),
                ),
              ),
            );
          },
        ),
        ValueListenableBuilder<int>(
          valueListenable: preloadCount,
          builder: (_, value, __) {
            return CustomBar(
              context.l10n!.preloadNextSongs,
              FluentIcons.arrow_download_24_regular,
              clean: true,
              description: '$value ${context.l10n!.songs}',
              trailing: SizedBox(
                width: (MediaQuery.sizeOf(context).width * 0.38).clamp(104.0, 168.0),
                child: Slider(
                  value: value.toDouble().clamp(1, 5),
                  min: 1,
                  max: 5,
                  divisions: 4,
                  label: '$value',
                  onChanged: (v) {
                    preloadCount.value = v.round();
                    addOrUpdateData<int>(
                      'settings',
                      'preloadCount',
                      v.round(),
                    );
                  },
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildEqualizerSection(BuildContext context) {
    return Column(
      children: [
        SectionHeader(
          title: context.l10n!.equalizer,
          icon: FluentIcons.data_bar_vertical_24_regular,
        ),
        const EqualizerSection(),
      ],
    );
  }


  void _showYouTubeImportDialog(BuildContext context) {
    final controller = TextEditingController();
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(dialogContext.l10n!.importYouTubePlaylist, maxLines: 1, overflow: TextOverflow.ellipsis),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(labelText: dialogContext.l10n!.youtubePlaylistLinkOrId),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text(dialogContext.l10n!.cancel)),
          FilledButton(
            onPressed: () async {
              final value = controller.text.trim();
              if (value.isEmpty) return;
              final result = await addUserPlaylist(value, dialogContext);
              if (dialogContext.mounted) {
                Navigator.pop(dialogContext);
                showToast(context, result);
              }
            },
            child: Text(dialogContext.l10n!.add),
          ),
        ],
      ),
    );
  }

  Widget _buildToolsSection(BuildContext context) {
    return Column(
      children: [
        SectionHeader(
          title: context.l10n!.tools,
          icon: FluentIcons.toolbox_24_filled,
        ),
        CustomBar(
          context.l10n!.deleteDownloads,
          FluentIcons.delete_24_regular,
          clean: true,
          onTap: () => _showConfirmationDialog(
            context: context,
            confirmationMessage: context.l10n!.deleteDownloadsQuestion,
            submitMessage: context.l10n!.delete,
            isDangerous: true,
            onSubmit: () async {
              try {
                await offlinePlaylistService.deleteAllDownloads();
                if (context.mounted) {
                  showToast(context, context.l10n!.downloadsDeleted);
                }
              } catch (e) {
                if (context.mounted) {
                  showToast(context, context.l10n!.error);
                }
              }
            },
          ),
        ),
        CustomBar(
          context.l10n!.importSpotifyPlaylist,
          FluentIcons.arrow_upload_24_regular,
          clean: true,
          onTap: () => context.push('/settings/import-spotify-playlist'),
        ),
        CustomBar(
          context.l10n!.importYouTubePlaylist,
          FluentIcons.arrow_upload_24_regular,
          clean: true,
          onTap: () => _showYouTubeImportDialog(context),
        ),
        CustomBar(
          context.l10n!.backupUserData,
          FluentIcons.cloud_sync_24_regular,
          clean: true,
          onTap: () => _backupUserData(context),
        ),
        CustomBar(
          context.l10n!.restoreUserData,
          FluentIcons.cloud_add_24_regular,
          clean: true,
          onTap: () async {
            var storageChanged = false;
            try {
              await LocalSyncService.instance.pauseForStorageRestore();
              if (!context.mounted) return;
              final result = await restoreData(
                context,
                onStorageChanged: (changed) => storageChanged = changed,
              );
              if (result.success) {
                reloadSettingsFromStorage();
                reloadSongLibraryStateFromStorage();
                reloadPlaylistLibraryStateFromStorage();
                reloadSearchHistoryFromStorage();
                listeningStatsService.reload();
                // Queue/player names + live EQ follow the restored
                // state, not just the settings/library notifiers.
                await propagateRestoredStateToPlayer();
                await audioHandler.setShuffleMode(
                  shuffleNotifier.value
                      ? AudioServiceShuffleMode.all
                      : AudioServiceShuffleMode.none,
                );
                await audioHandler.setRepeatMode(repeatNotifier.value);
                themeMode = getThemeMode(themeModeSetting);
                brightness = getBrightnessFromThemeMode(themeMode);
                if (context.mounted) {
                  await Musify.updateAppState(
                    context,
                    newThemeMode: themeMode,
                    newLocale: languageSetting,
                    newAccentColor: primaryColorSetting,
                    useSystemColor: useSystemColor.value,
                  );
                  NavigationManager.refreshRouter();
                }
              }
              if (context.mounted) {
                showToast(
                  context,
                  result.message,
                  icon: result.success
                      ? null
                      : FluentIcons.error_circle_24_regular,
                );
              }
            } catch (e, str) {
              logger.log('Error restoring data', error: e, stackTrace: str);
              if (context.mounted) {
                showToast(
                  context,
                  context.l10n!.error,
                  icon: FluentIcons.error_circle_24_regular,
                );
              }
            } finally {
              await LocalSyncService.instance.resumeAfterStorageRestore(
                storageChanged: storageChanged,
              );
            }
          },
        ),
      ],
    );
  }

  void _togglePureBlack(BuildContext context, bool value) {
    addOrUpdateData<bool>('settings', 'usePureBlackColor', value);
    usePureBlackColor.value = value;
    Musify.updateAppState(context);
    showToast(context, context.l10n!.settingChangedMsg);
  }

  void _toggleSyncedLyrics(BuildContext context, bool value) {
    addOrUpdateData<bool>('settings', 'syncedLyricsEnabled', value);
    syncedLyricsEnabled.value = value;
    showToast(context, context.l10n!.settingChangedMsg);
  }

  Future<void> _toggleWrapped(BuildContext context, bool value) async {
    if (!value) {
      audioHandler.resetListeningStatsSession(
        countCurrentTick: true,
        flushStats: false,
      );
      await listeningStatsService.flush();
    }

    await addOrUpdateData<bool>('settings', 'wrappedEnabled', value);
    wrappedEnabled.value = value;
    listeningStatsService.reload();
    if (value) {
      audioHandler.startListeningStatsSessionIfNeeded();
    }
    if (context.mounted) {
      showToast(context, context.l10n!.settingChangedMsg);
    }
  }

  void _toggleOfflineMode(BuildContext context, bool value) {
    addOrUpdateData<bool>('settings', 'offlineMode', value);
    offlineMode.value = value;

    // Trigger router refresh and notify about the change
    NavigationManager.refreshRouter();

    showToast(context, context.l10n!.settingChangedMsg);
  }

  void _toggleSponsorBlock(BuildContext context, bool value) {
    addOrUpdateData<bool>('settings', 'sponsorBlockSupport', value);
    sponsorBlockSupport.value = value;
    showToast(context, context.l10n!.settingChangedMsg);
  }

  void _toggleAutoPlayNext(BuildContext context, bool value) {
    addOrUpdateData<bool>('settings', 'playNextSongAutomatically', value);
    playNextSongAutomatically.value = value;
    showToast(context, context.l10n!.settingChangedMsg);
  }

  void _toggleExternalRecommendations(BuildContext context, bool value) {
    addOrUpdateData<bool>('settings', 'externalRecommendations', value);
    externalRecommendations.value = value;
    showToast(context, context.l10n!.settingChangedMsg);
  }

  void _toggleCrossfade(BuildContext context, bool value) {
    addOrUpdateData<bool>('settings', 'crossfadeEnabled', value);
    crossfadeEnabled.value = value;
    showToast(context, context.l10n!.settingChangedMsg);
  }

  void _toggleBatterySaver(BuildContext context, bool value) {
    addOrUpdateData<bool>('settings', 'batterySaverEnabled', value);
    batterySaverEnabled.value = value;
    showToast(context, context.l10n!.settingChangedMsg);
  }

  void _changeCrossfadeDuration(BuildContext context, int value) {
    addOrUpdateData<int>('settings', 'crossfadeDurationSeconds', value);
    crossfadeDurationSeconds.value = value;
  }

  void _showConfirmationDialog({
    required BuildContext context,
    required String confirmationMessage,
    required VoidCallback onSubmit,
    String? submitMessage,
    bool isDangerous = false,
  }) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return ConfirmationDialog(
          submitMessage: submitMessage ?? context.l10n!.clear,
          confirmationMessage: confirmationMessage,
          isDangerous: isDangerous,
          onCancel: () => Navigator.of(context).pop(),
          onSubmit: () {
            Navigator.of(context).pop();
            onSubmit();
          },
        );
      },
    );
  }

  Future<void> _backupUserData(BuildContext context) async {
    try {
      final result = await backupData(context);
      if (context.mounted) {
        showToast(
          context,
          result.message,
          icon: result.success ? null : FluentIcons.error_circle_24_regular,
        );
      }
    } catch (e, stackTrace) {
      logger.log('Error backing up data', error: e, stackTrace: stackTrace);
      if (context.mounted) {
        showToast(
          context,
          context.l10n!.error,
          icon: FluentIcons.error_circle_24_regular,
        );
      }
    }
  }
}
