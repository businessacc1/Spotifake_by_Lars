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
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:just_audio/just_audio.dart';
import 'package:musify/constants/clients.dart';
import 'package:musify/main.dart';
import 'package:musify/models/position_data.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/data_manager.dart';
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/services/local_files_service.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/map_utils.dart';
import 'package:musify/utilities/media_duration.dart';
import 'package:musify/utilities/mediaitem.dart';
import 'package:musify/utilities/platform_utils.dart';
import 'package:musify/utilities/queue_entry_utils.dart';
import 'package:rxdart/rxdart.dart';

class MusifyAudioHandler extends BaseAudioHandler {
  MusifyAudioHandler() {
    final androidEqualizer = isAndroidPlatform ? AndroidEqualizer() : null;
    _androidEqualizer = androidEqualizer;
    audioPlayer = AudioPlayer(
      handleInterruptions: isMobilePlatform,
      handleAudioSessionActivation: isMobilePlatform,
      audioPipeline: androidEqualizer == null
          ? null
          : AudioPipeline(androidAudioEffects: [androidEqualizer]),
      audioLoadConfiguration: const AudioLoadConfiguration(
        androidLoadControl: AndroidLoadControl(
          // Grosser Puffer, damit kurze Netzunterbrueche (WLAN-Wechsel,
          // Doze) nicht sofort zum Buffering-Hänger werden.
          maxBufferDuration: Duration(seconds: 180),
          bufferForPlaybackDuration: Duration(milliseconds: 500),
          bufferForPlaybackAfterRebufferDuration: Duration(seconds: 3),
        ),
      ),
    );

    _setupEventSubscriptions();
    _updatePlaybackState();

    if (isAndroidPlatform) {
      audioPlayer.setAndroidAudioAttributes(
        const AndroidAudioAttributes(
          contentType: AndroidAudioContentType.music,
          usage: AndroidAudioUsage.media,
        ),
      );
    }

    _initialize();
  }

  // Player and service collaborators.
  late final AndroidEqualizer? _androidEqualizer;
  late final AudioPlayer audioPlayer;
  bool _equalizerInitialized = false;
  // Persisted EQ values not yet confirmed on the live effect (changed
  // without a loaded source, or applying them failed). Re-applied on
  // the next playback start.
  bool _equalizerDirty = true;
  int _equalizerGeneration = 0;
  Future<bool>? _equalizerInitFuture;
  AudioSource? _equalizerInitSource;
  DateTime _equalizerRetryNotBefore = DateTime.fromMillisecondsSinceEpoch(0);

  // Queue contents and active positions.
  final List<Map> _queueList = [];
  final List<Map> _originalQueueList = [];
  final Map<String, Map> _originalQueueEntriesById = {};
  final List<Map> _historyList = [];
  final BehaviorSubject<List<Map>> _queueMapStream =
      BehaviorSubject<List<Map>>.seeded([]);
  final QueueEntryIdManager _queueEntryIds = QueueEntryIdManager();
  int _currentQueueIndex = 0;
  int _currentLoadingIndex = -1;
  int _currentLoadingTransitionId = -1;

  // Playback transition and state-update coordination.
  bool _isUpdatingState = false;
  bool _pendingPlaybackStateUpdate = false;
  bool _pendingForcedPlaybackStateUpdate = false;
  int _songTransitionCounter = 0;
  bool _queuePlayWhenReady = true;
  bool _completionEventPending = false;
  bool _completionHandlerLoadStarted = false;
  int _completionSequence = 0;
  int _handledCompletionSequence = 0;
  String? _lastError;
  void Function()? onLocalFileUnavailable;
  int _consecutiveErrors = 0;

  // Timers and sleep-timer state.
  Timer? _sleepTimer;
  Timer? _debounceTimer;
  bool sleepTimerExpired = false;
  bool sleepTimerEndOfSong = false;

  // Background stream preload state.
  int _activePreloadCount = 0;
  Timer? _preloadTimer;
  final Set<String> _preloadingYtIds = <String>{};
  // Zeitpunkt des Preloads: eine vor Stunden gecachte Stream-URL kann
  // abgelaufen sein, dann darf erneut vorgeladen werden.
  final Map<String, DateTime> _preloadedAt = <String, DateTime>{};

  // Fehler-Recovery (Netzwechsel/Doze): gleicher Song wird mit Backoff
  // und frischer Stream-URL neu geladen, statt sofort zu skippen bzw.
  // nach wenigen Fehlern komplett zu stoppen.
  Timer? _errorRetryTimer;
  Timer? _bufferingWatchdogTimer;
  int _sameSongRetryCount = 0;
  int _sameSongRetryIndex = -1;
  int _streamRecoveryAttempts = 0;
  int _streamRecoveryIndex = -1;
  DateTime? _lastStreamRecoveryAt;
  int _giveUpRetryCycles = 0;
  bool _pendingRecoverySeek = false;
  // Global error budget: per-song caps reset when the queue moves on
  // or a load merely succeeds, so a dead network could otherwise
  // cycle recovery -> skip -> load-ok -> error forever. Only
  // sustained healthy playback or an explicit user action resets it.
  Timer? _healthyPlaybackTimer;
  DateTime? _errorActionWindowStart;
  int _errorActionCount = 0;
  bool _interruptedWhilePlaying = false;

  // Crossfade state: a second, throwaway player overlaps the upcoming
  // song, then playback is handed back to the main player (seeking to
  // the overlap position). The main player is NEVER disposed: every
  // stream, the EQ pipeline and the audio session are bound to it.
  AudioPlayer? _crossfadePlayer;
  Timer? _crossfadeTimer;
  bool _crossfadeActive = false;
  bool _crossfadeHandingOver = false;
  int _crossfadeTargetIndex = -1;
  int _crossfadeFromIndex = -1;
  int _crossfadeGeneration = 0;
  double _crossfadeBaseVolume = 1;
  double _crossfadeProgress = 0;
  // One attempt per song instance: a failed crossfade must not retry
  // on every position tick and hammer stream resolution.
  String? _crossfadeAttemptKey;
  int _volumeGeneration = 0;
  bool _backgroundAddInFlight = false;
  bool _backgroundAddUrgentPending = false;
  bool _backgroundAddUrgentIsErrorRetry = false;
  Duration? _pendingHandoverPosition;
  String? _pendingHandoverYtid;
  AudioPlayer? _handoverLivePlayer;
  // Handover alignment: while the muted main player catches up to
  // the overlap position at boosted speed, the user's speed is kept
  // here (setSpeed updates it instead of the boosted main player).
  // _handoverSwapped marks that the synchronous swap already made
  // the main player audible, so volume changes go straight to it.
  double? _handoverUserSpeed;
  bool _handoverSwapped = false;
  // _playFromQueue cancels the crossfade as part of the handover
  // load itself; that one cancel must not stop the audible overlap.
  // Every other cancel during handover (skip/seek/stop/interruption)
  // stops it immediately instead of letting it play over the new song.
  bool _handoverOwnCancelPending = false;

  // Wiedergabe-Wiederaufnahme (v5.2 Zusatz): Queue, Index, Position,
  // Shuffle und Spielzustand werden persistent gespeichert und beim
  // App-Start wiederhergestellt. Auto-Play nur, wenn vorher gespielt
  // wurde; pausiert/gestoppt wird pausiert wiederhergestellt.
  static const String _resumeStateKey = 'playbackResumeState';
  static const int _resumeQueueLimit = 1000;
  Timer? _resumeSaveTimer;
  Timer? _resumePositionTimer;
  bool _resumeRestoreAttempted = false;
  Duration? _pendingResumePosition;
  String? _pendingResumeYtid;
  bool _preservePlayingOnStop = false;
  // Restore laeuft gerade: Saves wuerden die gespeicherte Position mit
  // dem noch nicht geladenen Player-Zustand ueberschreiben (C5).
  bool _restoreInProgress = false;
  // Restore ist fehlgeschlagen: Hive-Stand bleibt unangetastet, bis
  // der Nutzer selbst etwas erfolgreich startet oder die Queue ersetzt.
  bool _restoreFailedPreserve = false;
  // Erhoeht bei Queue-Replace/Stop/Clear, damit ein Restore nach
  // awaits erkennt, dass der Nutzer inzwischen eingegriffen hat (C7).
  int _queueGeneration = 0;
  bool? _restoreIntentOverride;

  // Playback, history, and timing limits.
  static const int _maxConsecutiveErrors = 3;
  static const int _maxHistorySize = 50;
  static const int _queueLookahead = 2;
  static const int _queueLookaheadBatterySaver = 1;

  int get _effectiveQueueLookahead => batterySaverEnabled.value
      ? _queueLookaheadBatterySaver
      : preloadCount.value.clamp(1, 5);
  static const int _maxConcurrentPreloads = 2;
  static const Duration _errorRetryDelay = Duration(seconds: 2);
  static const int _maxSameSongRetries = 2;
  static const int _maxStreamRecoveryAttempts = 5;
  static const int _maxGiveUpRetryCycles = 6;
  static const int _maxErrorActionsPerWindow = 15;
  static const Duration _errorActionWindow = Duration(minutes: 15);
  static const Duration _healthyPlaybackDuration = Duration(seconds: 30);
  static const Duration _bufferingWatchdogTimeout = Duration(seconds: 25);
  static const Duration _streamUrlFetchTimeout = Duration(seconds: 25);
  static const Duration _preloadedFreshness = Duration(minutes: 30);
  static const Duration _songTransitionTimeout = Duration(seconds: 30);
  static const Duration _debounceInterval = Duration(milliseconds: 150);
  static const Duration _positionDataThreshold = Duration(milliseconds: 250);
  static const Duration _playbackStateHeartbeat = Duration(seconds: 1);

  // Derived player streams.
  late final Stream<PositionData> _positionDataStream =
      Rx.combineLatest3<Duration, Duration, Duration?, PositionData>(
        audioPlayer.positionStream,
        audioPlayer.bufferedPositionStream,
        audioPlayer.durationStream,
        (position, bufferedPosition, duration) {
          _maybeStartCrossfade();
          return PositionData(
            position,
            bufferedPosition,
            duration ?? Duration.zero,
          );
        },
      ).distinct((prev, curr) {
        return (prev.position - curr.position).abs() < _positionDataThreshold &&
            prev.duration == curr.duration &&
            (prev.bufferedPosition - curr.bufferedPosition).abs() <
                _positionDataThreshold;
      }).asBroadcastStream();

  Stream<PositionData> get positionDataStream => _positionDataStream;

  Stream<double> get volumeStream => audioPlayer.volumeStream;
  double get volume =>
      _crossfadeActive ? _crossfadeBaseVolume : audioPlayer.volume;

  /// Current snapshot, for listeners that subscribe while paused and would
  /// otherwise see nothing until the next position event.
  PositionData get currentPositionData => PositionData(
    audioPlayer.position,
    audioPlayer.bufferedPosition,
    audioPlayer.duration ?? Duration.zero,
  );

  late final Stream<PlaybackState> _playbackStateStream = playbackState
      .distinct((prev, curr) {
        final prevPositionBucket =
            prev.updatePosition.inMilliseconds ~/
            _positionDataThreshold.inMilliseconds;
        final currPositionBucket =
            curr.updatePosition.inMilliseconds ~/
            _positionDataThreshold.inMilliseconds;
        return prev.playing == curr.playing &&
            prev.processingState == curr.processingState &&
            prev.queueIndex == curr.queueIndex &&
            prev.speed == curr.speed &&
            prevPositionBucket == currPositionBucket;
      })
      .asBroadcastStream();

  Stream<PlaybackState> get playbackStateStream => _playbackStateStream;
  Stream<List<Map>> get queueAsMapStream => _queueMapStream.stream;
  int get currentQueueIndex => _currentQueueIndex;
  bool get _hasCurrentQueueIndex =>
      _currentQueueIndex >= 0 && _currentQueueIndex < _queueList.length;

  Map? get currentSong =>
      _hasCurrentQueueIndex ? _queueList[_currentQueueIndex] : null;

  /// Snapshot of the current queue, in play order.
  List<Map> get queueSongs => List.unmodifiable(_queueList);

  bool get hasNext =>
      _hasCurrentQueueIndex && _currentQueueIndex < _queueList.length - 1;

  bool get shouldContinuePlayback =>
      _currentLoadingIndex >= 0 ? _queuePlayWhenReady : audioPlayer.playing;

  /// Musik laeuft oder laedt gerade wirklich (Sport-Modus C10).
  bool get hasActivePlayback =>
      audioPlayer.playing ||
      audioPlayer.processingState == ProcessingState.loading ||
      audioPlayer.processingState == ProcessingState.buffering;

  bool get hasPrevious => _currentQueueIndex > 0 || _historyList.isNotEmpty;

  bool get canSkipToNext =>
      _hasCurrentQueueIndex &&
      (hasNext ||
          repeatNotifier.value == AudioServiceRepeatMode.all ||
          (playNextSongAutomatically.value &&
              (audioPlayer.playing ||
                  audioPlayer.processingState ==
                      ProcessingState.completed) &&
              !offlineMode.value &&
              repeatNotifier.value == AudioServiceRepeatMode.none &&
              _currentLoadingIndex == -1));

  List<MediaControl> _controls(bool playing) {
    final hasMultipleTracks = _queueList.length > 1;

    return [
      if (hasMultipleTracks)
        MediaControl.skipToPrevious
      else
        MediaControl.rewind,
      if (playing) MediaControl.pause else MediaControl.play,
      MediaControl.stop,
      if (hasMultipleTracks)
        MediaControl.skipToNext
      else
        MediaControl.fastForward,
    ];
  }

  final _processingStateMap = {
    ProcessingState.idle: AudioProcessingState.idle,
    ProcessingState.loading: AudioProcessingState.loading,
    ProcessingState.buffering: AudioProcessingState.buffering,
    ProcessingState.ready: AudioProcessingState.ready,
    ProcessingState.completed: AudioProcessingState.completed,
  };

  void _logStreamError(String message, Object error, StackTrace stackTrace) {
    logger.log(message, error: error, stackTrace: stackTrace);
  }

  void _setupEventSubscriptions() {
    audioPlayer.playbackEventStream
        .throttleTime(const Duration(milliseconds: 100))
        .listen(
          (event) {
            _updatePlaybackState();
            _maybeStartCrossfade();
          },
          onError: (error, stackTrace) {
            // Mid-Song-Streamfehler (z. B. WLAN aus/an): nicht nur
            // loggen, sondern Recovery mit frischer URL anstossen.
            _logStreamError('Playback event stream error', error, stackTrace);
            _onStreamError(error);
          },
        );

    audioPlayer.processingStateStream.distinct().listen(
      _handleProcessingStateChange,
      onError: (error, stackTrace) {
        _logStreamError('Processing state stream error', error, stackTrace);
      },
    );

    audioPlayer.durationStream.listen(
      (duration) {
        if (_currentQueueIndex >= 0 &&
            _currentQueueIndex < _queueList.length &&
            duration != null &&
            _playerSourceMatchesCurrentSong()) {
          _updateCurrentMediaItemWithDuration(
            duration,
            preserveLongerKnown: _currentPlayerSourceIsClipped(),
          );
        }
      },
      onError: (error, stackTrace) {
        _logStreamError('Duration stream error', error, stackTrace);
      },
    );

    audioPlayer.playerStateStream.distinct().listen(
      (state) {
        listeningStatsService.handlePlayerStateForListeningStats(
          state,
          currentSong: currentSong,
        );
        if (state.processingState == ProcessingState.idle &&
            !state.playing &&
            _lastError != null) {
          Future.microtask(_handlePlaybackError);
        }
        _debouncedStateUpdate();
      },
      onError: (error, stackTrace) {
        _logStreamError('Player state stream error', error, stackTrace);
      },
    );

    Rx.combineLatest2(
          audioPlayer.currentIndexStream.distinct(),
          audioPlayer.sequenceStateStream.distinct(),
          (index, sequence) => {'index': index, 'sequence': sequence},
        )
        .throttleTime(const Duration(milliseconds: 100))
        .listen(
          (_) => _debouncedStateUpdate(),
          onError: (error, stackTrace) {
            _logStreamError('Current index stream error', error, stackTrace);
          },
        );
  }

  void _debouncedStateUpdate() {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(_debounceInterval, () {
      if (!_isUpdatingState) {
        _updatePlaybackState();
      }
    });
  }

  void _hydrateQueueEntryIds() {
    _queueEntryIds
      ..ensureIds(_queueList)
      ..ensureIds(_originalQueueList);
  }

  void _rebuildOriginalQueueEntryIndex() {
    _originalQueueEntriesById
      ..clear()
      ..addEntries(
        _originalQueueList.map(
          (song) => MapEntry(_queueEntryIds.ensureId(song), song),
        ),
      );
  }

  MediaItem _getMediaItemForQueue(Map song) {
    return mapToMediaItem(song).copyWith(id: _queueEntryIds.ensureId(song));
  }

  List<MediaItem> _buildQueueMediaItems() =>
      _queueList.map(_getMediaItemForQueue).toList(growable: false);

  bool _playerSourceMatchesCurrentSong() {
    if (!_hasCurrentQueueIndex) return false;

    final sourceTag = audioPlayer.sequenceState.currentSource?.tag;
    if (sourceTag is! MediaItem) return false;

    final sourceYtid = sourceTag.extras?['ytid']?.toString();
    final currentYtid = _queueList[_currentQueueIndex]['ytid']?.toString();
    if (sourceYtid != null &&
        sourceYtid.isNotEmpty &&
        currentYtid != null &&
        currentYtid.isNotEmpty) {
      return sourceYtid == currentYtid;
    }

    final currentId = _queueList[_currentQueueIndex]['id']?.toString();
    return currentId != null &&
        currentId.isNotEmpty &&
        sourceTag.id == currentId;
  }

  bool _currentPlayerSourceIsClipped() {
    // A clipped SponsorBlock child can report only its own duration. Keeping
    // the longer track metadata deliberately favors a stable full-track total
    // over briefly publishing a segment length in the system notification.
    return audioPlayer.sequenceState.currentSource is ClippingAudioSource;
  }

  bool _isCurrentMediaItemMatchingSong(
    MediaItem? currentItem,
    MediaItem currentQueueMediaItem,
    String? currentSongYtid,
  ) {
    if (currentItem == null) return false;

    if (currentItem.id == currentQueueMediaItem.id) {
      return true;
    }

    return currentSongYtid != null &&
        currentSongYtid.isNotEmpty &&
        currentItem.extras?['ytid']?.toString() == currentSongYtid;
  }

  void _updateCurrentMediaItemWithDuration(
    Duration duration, {
    bool preserveLongerKnown = false,
  }) {
    try {
      final queueIndex = _currentQueueIndex;
      if (queueIndex < 0 || queueIndex >= _queueList.length) return;

      final currentSong = _queueList[queueIndex];
      final currentMediaItem = _getMediaItemForQueue(currentSong);
      final currentSongYtid = currentSong['ytid']?.toString();
      final currentItem = mediaItem.valueOrNull;
      final isMatchingCurrentItem = _isCurrentMediaItemMatchingSong(
        currentItem,
        currentMediaItem,
        currentSongYtid,
      );

      final existingQueue = queue.valueOrNull;
      final queueItem =
          existingQueue != null && queueIndex < existingQueue.length
          ? existingQueue[queueIndex]
          : null;
      final storedDuration = readMediaDuration(currentSong['duration']);
      var stableDuration = storedDuration;
      if (isMatchingCurrentItem) {
        stableDuration = preferStableMediaDuration(
          stableDuration,
          currentItem?.duration,
          preserveLongerKnown: true,
        );
      }
      stableDuration = preferStableMediaDuration(
        stableDuration,
        queueItem?.duration,
        preserveLongerKnown: true,
      );
      stableDuration = preferStableMediaDuration(
        stableDuration,
        duration,
        preserveLongerKnown: preserveLongerKnown,
      );
      if (stableDuration == null) return;

      final durationSeconds = stableDuration.inSeconds;
      var queueMapChanged = false;
      if (!durationEquals(storedDuration, stableDuration)) {
        currentSong['duration'] = durationSeconds;
        queueMapChanged = true;
      }
      final queueEntryId = _queueEntryIds.ensureId(currentSong);
      final originalSong = _originalQueueEntriesById[queueEntryId];
      if (originalSong != null &&
          !durationEquals(
            readMediaDuration(originalSong['duration']),
            stableDuration,
          )) {
        originalSong['duration'] = durationSeconds;
      }

      var mediaItemChanged = false;
      if (currentItem != null &&
          isMatchingCurrentItem &&
          !durationEquals(currentItem.duration, stableDuration)) {
        mediaItem.add(currentItem.copyWith(duration: stableDuration));
        mediaItemChanged = true;
      } else if (!isMatchingCurrentItem) {
        mediaItem.add(currentMediaItem.copyWith(duration: stableDuration));
        mediaItemChanged = true;
      }

      listeningStatsService.updateListeningSessionDuration(
        currentSongYtid,
        stableDuration,
      );

      var publishedQueueChanged = false;
      if (existingQueue != null && queueItem != null) {
        if (!durationEquals(queueItem.duration, stableDuration)) {
          final updatedQueue = List<MediaItem>.from(existingQueue);
          updatedQueue[queueIndex] = queueItem.copyWith(
            duration: stableDuration,
          );
          queue.add(updatedQueue);
          publishedQueueChanged = true;
        }
      } else {
        final rebuiltQueue = _buildQueueMediaItems();
        if (queueIndex < rebuiltQueue.length) {
          rebuiltQueue[queueIndex] = rebuiltQueue[queueIndex].copyWith(
            duration: stableDuration,
          );
        }
        queue.add(rebuiltQueue);
        publishedQueueChanged = true;
      }

      if (queueMapChanged) {
        _queueMapStream.add(List.unmodifiable(_queueList));
      }
      if (mediaItemChanged || publishedQueueChanged) {
        _updatePlaybackState(force: true);
      }
    } catch (e, stackTrace) {
      logger.log(
        'Error updating media item with duration',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  void resetListeningStatsSession({
    bool countCurrentTick = false,
    bool flushStats = true,
  }) {
    listeningStatsService.finishListeningSession(
      countCurrentTick: countCurrentTick,
      flushStats: flushStats,
    );
  }

  void startListeningStatsSessionIfNeeded() {
    listeningStatsService.startListeningSessionIfNeeded(
      currentSong: currentSong,
      isPlaying:
          audioPlayer.playing &&
          audioPlayer.processingState == ProcessingState.ready,
    );
  }

  Future<void> _initialize() async {
    try {
      if (isMobilePlatform) {
        final session = await AudioSession.instance;
        await session.configure(const AudioSessionConfiguration.music());
        // Pause durch Unterbrechung (Anruf etc.) laeuft nicht ueber
        // pause(): Stand als pausiert sichern, sonst wuerde die
        // Wiederaufnahme nach einem App-Kill auto-playen (C4).
        // Ducking (leiser) ist keine Pause und wird ausgelassen.
        session.interruptionEventStream.listen(
          (event) {
            if (event.begin) {
              if (event.type != AudioInterruptionType.duck &&
                  _queueList.isNotEmpty) {
                unawaited(_cancelCrossfade());
                // Spielabsicht merken, damit nach der Unterbrechung
                // fortgesetzt wird statt dauerhaft pausiert zu bleiben.
                _interruptedWhilePlaying =
                    _queuePlayWhenReady || audioPlayer.playing;
                _queuePlayWhenReady = false;
                if (_currentLoadingIndex >= 0) {
                  _scheduleResumeSave();
                } else {
                  _saveResumeState(
                    wasPlayingOverride: false,
                    positionOverride: audioPlayer.position,
                  );
                }
              }
            } else {
              if (_interruptedWhilePlaying) {
                _interruptedWhilePlaying = false;
                _queuePlayWhenReady = true;
                // just_audio setzt meist selbst fort; falls nicht
                // (Quelle bereit, aber pausiert), hier nachhelfen.
                if (audioPlayer.audioSource != null &&
                    !audioPlayer.playing &&
                    audioPlayer.processingState == ProcessingState.ready) {
                  unawaited(
                    audioPlayer.play().catchError((
                      Object e,
                      StackTrace stackTrace,
                    ) {
                      logger.log(
                        'Error resuming after interruption',
                        error: e,
                        stackTrace: stackTrace,
                      );
                      _onStreamError(e);
                    }),
                  );
                }
              }
              _scheduleResumeSave();
            }
          },
          onError: (error, stackTrace) {
            _logStreamError('Interruption stream error', error, stackTrace);
          },
        );
        // Kopfhoerer abgezogen: Player pausiert intern, gleich sichern.
        session.becomingNoisyEventStream.listen(
          (_) {
            unawaited(_cancelCrossfade());
            if (_queueList.isNotEmpty) {
              // Kopfhoerer weg: bewusst NICHT automatisch fortsetzen.
              _interruptedWhilePlaying = false;
              _queuePlayWhenReady = false;
              if (_currentLoadingIndex >= 0) {
                _scheduleResumeSave();
              } else {
                _saveResumeState(
                  wasPlayingOverride: false,
                  positionOverride: audioPlayer.position,
                );
              }
            }
          },
          onError: (error, stackTrace) {
            _logStreamError('Becoming noisy stream error', error, stackTrace);
          },
        );
      }

      // Always set loop mode to off - we handle all repeating through _handleSongCompletion
      // This ensures ProcessingState.completed is always fired for song transitions
      await audioPlayer.setLoopMode(LoopMode.off);

      // Apply stored shuffle mode to audio player
      await audioPlayer.setShuffleModeEnabled(shuffleNotifier.value);

      // Initialize equalizer once at startup
      unawaited(_ensureEqualizerConfigured());
    } catch (e, stackTrace) {
      logger.log(
        'Error initializing audio session',
        error: e,
        stackTrace: stackTrace,
      );
    }

    // Position periodisch sichern, damit ein harter App-Kill nur
    // wenige Sekunden Wiedergabe verliert.
    _resumePositionTimer?.cancel();
    _resumePositionTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_queueList.isNotEmpty && audioPlayer.playing) {
        _saveResumeState();
      }
    });
    unawaited(_restoreResumeState());
  }

  // --- Wiedergabe-Wiederaufnahme -------------------------------------

  /// Nur primitive Werte persistieren (Hive-sicher, keine Bild-Bytes
  /// oder verschachtelten Objekte aus Song-Maps).
  Map<String, dynamic>? _sanitizeResumeSong(dynamic song) {
    if (song is! Map) return null;
    final ytid = song['ytid']?.toString().trim() ?? '';
    if (ytid.isEmpty) return null;
    final clean = <String, dynamic>{};
    for (final entry in song.entries) {
      final value = entry.value;
      if (value == null || value is String || value is num || value is bool) {
        clean[entry.key.toString()] = value;
      }
    }
    clean['ytid'] = ytid;
    clean['id'] ??= ytid;
    return clean;
  }

  List<Map<String, dynamic>> _sanitizeResumeSongs(dynamic raw) {
    if (raw is! List) return [];
    return raw
        .map(_sanitizeResumeSong)
        .whereType<Map<String, dynamic>>()
        .toList();
  }

  void _clearPendingResume() {
    _pendingResumePosition = null;
    _pendingResumeYtid = null;
    _pendingRecoverySeek = false;
  }

  /// Resume-State komplett loeschen (leere Queue, C2).
  Future<void> _clearResumeState() async {
    _resumeSaveTimer?.cancel();
    _resumeSaveTimer = null;
    _clearPendingResume();
    _restoreFailedPreserve = false;
    try {
      await Hive.box('userNoBackup').delete(_resumeStateKey);
    } catch (e, stackTrace) {
      logger.log(
        'Error clearing resume state',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  void _scheduleResumeSave() {
    _resumeSaveTimer?.cancel();
    _resumeSaveTimer = Timer(
      const Duration(milliseconds: 800),
      _saveResumeState,
    );
  }

  /// Speichert Queue + Index + Position + Shuffle + Spielzustand.
  /// [wasPlayingOverride]/[positionOverride] für Pause/Stop, wo der
  /// Player-Zustand zum Speicherzeitpunkt schon verändert ist.
  void _saveResumeState({bool? wasPlayingOverride, Duration? positionOverride}) {
    try {
      // Vor dem Restore-Versuch und waehrend/nach fehlgeschlagenem
      // Restore den gespeicherten Stand nie ueberschreiben (C5/C7).
      if (!_resumeRestoreAttempted ||
          _restoreInProgress ||
          _restoreFailedPreserve) {
        return;
      }
      // Leere Queue loescht den Resume-State, statt ihn zu behalten (C2).
      if (_queueList.isEmpty) {
        unawaited(_clearResumeState());
        return;
      }
      if (!_hasCurrentQueueIndex) return;
      // Idle/Completed ohne explizite Overrides ist kein gueltiger
      // Speicherstand (Position 0 nach Stop wuerde alles loeschen, C3).
      final processingState = audioPlayer.processingState;
      if ((processingState == ProcessingState.idle ||
              processingState == ProcessingState.completed) &&
          positionOverride == null &&
          wasPlayingOverride == null) {
        return;
      }
      // Während ein Song lädt, sind Position/Spielzustand noch die des
      // alten Songs: später erneut versuchen statt falsch zu sichern.
      if (_currentLoadingIndex >= 0 && positionOverride == null) {
        _scheduleResumeSave();
        return;
      }
      var songs = _queueList
          .map(_sanitizeResumeSong)
          .whereType<Map<String, dynamic>>()
          .toList();
      if (songs.isEmpty) {
        unawaited(_clearResumeState());
        return;
      }
      var index = _currentQueueIndex.clamp(0, songs.length - 1);
      // Sehr lange Queues als Fenster um den aktuellen Song sichern.
      if (songs.length > _resumeQueueLimit) {
        final start = (index - _resumeQueueLimit ~/ 2).clamp(
          0,
          songs.length - _resumeQueueLimit,
        );
        songs = songs.sublist(start, start + _resumeQueueLimit);
        index -= start;
      }
      var position = positionOverride ?? audioPlayer.position;
      var wasPlaying = wasPlayingOverride ?? audioPlayer.playing;
      final duration = audioPlayer.duration;
      // Am Songende nicht wiederherstellen (würde sofort weiter-
      // springen): von vorne, pausiert.
      if (duration != null &&
          duration > Duration.zero &&
          position >= duration - const Duration(seconds: 3)) {
        position = Duration.zero;
        wasPlaying = false;
      }
      if (position.isNegative) position = Duration.zero;
      final originalSongs = shuffleNotifier.value
          ? _originalQueueList
                .map(_sanitizeResumeSong)
                .whereType<Map<String, dynamic>>()
                .take(_resumeQueueLimit)
                .toList()
          : <Map<String, dynamic>>[];
      unawaited(
        addOrUpdateData<Map>('userNoBackup', _resumeStateKey, {
          'version': 1,
          'songs': songs,
          'originalSongs': originalSongs,
          'index': index,
          'positionMs': position.inMilliseconds,
          'wasPlaying': wasPlaying,
          'shuffle': shuffleNotifier.value,
          'savedAtMs': DateTime.now().millisecondsSinceEpoch,
        }).catchError((Object e, StackTrace stackTrace) {
          logger.log(
            'Error saving resume state',
            error: e,
            stackTrace: stackTrace,
          );
        }),
      );
    } catch (e, stackTrace) {
      logger.log(
        'Error saving resume state',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  /// Sofort sichern (App geht in den Hintergrund / wird geschlossen).
  /// Nach einem Stop (idle/completed) nicht sichern, sonst würde der
  /// in stop() gesicherte Stand mit Position 0 überschrieben.
  void persistPlaybackState() {
    final state = audioPlayer.processingState;
    if (state == ProcessingState.idle ||
        state == ProcessingState.completed) {
      return;
    }
    _saveResumeState();
  }

  /// Stellt die letzte Wiedergabe wieder her. Läuft genau einmal pro
  /// Prozess und nur, wenn der Nutzer noch nichts gestartet hat.
  /// Kaputte Daten werden verworfen, die App startet dann normal.
  Future<void> _restoreResumeState() async {
    if (_resumeRestoreAttempted) return;
    _resumeRestoreAttempted = true;
    _restoreInProgress = true;
    final generation = _queueGeneration;
    var queueInserted = false;
    bool userIntervened() =>
        generation != _queueGeneration ||
        _queueList.isNotEmpty ||
        audioPlayer.audioSource != null ||
        _currentLoadingIndex >= 0;
    try {
      if (userIntervened()) return;
      final raw = Hive.box('userNoBackup').get(_resumeStateKey);
      if (raw == null) return;
      if (raw is! Map) {
        await Hive.box('userNoBackup').delete(_resumeStateKey);
        return;
      }
      final songs = _sanitizeResumeSongs(raw['songs']);
      if (songs.isEmpty) {
        await Hive.box('userNoBackup').delete(_resumeStateKey);
        return;
      }
      // Nutzer hat inzwischen selbst etwas gestartet: nicht eingreifen.
      if (userIntervened()) return;

      final rawIndex = raw['index'];
      final index = (rawIndex is num ? rawIndex.toInt() : 0).clamp(
        0,
        songs.length - 1,
      );
      final rawPositionMs = raw['positionMs'];
      final position = Duration(
        milliseconds: rawPositionMs is num
            ? rawPositionMs.toInt().clamp(0, 24 * 60 * 60 * 1000)
            : 0,
      );
      final wasPlaying = raw['wasPlaying'] == true;
      _queuePlayWhenReady = _restoreIntentOverride ?? wasPlaying;
      final shuffle = raw['shuffle'] == true;
      final originalSongs = _sanitizeResumeSongs(raw['originalSongs']);

      shuffleNotifier.value = shuffle;
      unawaited(Hive.box('settings').put('shuffleEnabled', shuffle));
      await audioPlayer.setShuffleModeEnabled(shuffle);
      // Nach dem await erneut pruefen: Queue, Quelle und Ladezustand
      // koennen sich durch einen Nutzer-Start geaendert haben (C7).
      if (userIntervened()) return;

      _queueList
        ..clear()
        ..addAll(songs);
      _originalQueueList
        ..clear()
        ..addAll(shuffle ? originalSongs : <Map<String, dynamic>>[]);
      _rebuildOriginalQueueEntryIndex();
      _currentQueueIndex = index;
      _pendingResumePosition = position > Duration.zero ? position : null;
      _pendingResumeYtid = songs[index]['ytid']?.toString();
      _hydrateQueueEntryIds();
      queueInserted = true;
      // Kein Save-Timer aus dem Queue-Update: bei Ladefehler wuerde
      // er die gespeicherte Position mit 0 ueberschreiben (C5).
      _updateQueueMediaItems(scheduleResumeSave: false);
      await _playFromQueue(index, playWhenReady: _queuePlayWhenReady);
      if (audioPlayer.audioSource != null &&
          _currentQueueIndex == index &&
          generation == _queueGeneration) {
        _restoreFailedPreserve = false;
        _scheduleResumeSave();
      }
    } catch (e, stackTrace) {
      // Fehler isolieren: normaler Start ohne Wiederaufnahme.
      logger.log(
        'Error restoring resume state',
        error: e,
        stackTrace: stackTrace,
      );
      _clearPendingResume();
      if (queueInserted) _restoreFailedPreserve = true;
    } finally {
      _restoreInProgress = false;
      _restoreIntentOverride = null;
    }
  }

  // --- Equalizer -------------------------------------------------------
  //
  // The Android effect only exists once an audio source is loaded
  // (ExoPlayer creates its audio session then), so `parameters` cannot
  // be read before the first song. The persisted values in Hive /
  // [equalizerEnabled] / [equalizerBandGains] are therefore the source
  // of truth: every change is stored immediately (also with no song
  // loaded and offline) and pushed onto the live effect whenever one
  // is available, at the latest when playback starts.

  /// Pushes the persisted EQ values onto the live effect.
  ///
  /// [force] really reapplies, even when already initialized and
  /// clean: a new source/audio session (song change, stop/start,
  /// recovery reload) can reset the Android effect behind our back,
  /// and the previous early return made every force call a no-op
  /// after the first success.
  Future<bool> _ensureEqualizerConfigured({bool force = false}) async {
    if (_androidEqualizer == null) return false;

    // Bounded: reapply while a change landed mid-apply or the source
    // changed under an in-flight configure, but never loop on
    // failure (the retry gate / next playback start tries again).
    for (var attempt = 0; attempt < 3; attempt++) {
      if (_equalizerInitialized && !_equalizerDirty && !force) return true;

      // Without a loaded source there is no audio session yet; asking
      // the effect for its parameters would only hang until the timeout.
      if (audioPlayer.audioSource == null) return false;

      if (!force && DateTime.now().isBefore(_equalizerRetryNotBefore)) {
        return false;
      }

      final inFlight = _equalizerInitFuture;
      if (inFlight != null) {
        final inFlightSource = _equalizerInitSource;
        final result = await inFlight;
        if (!result) return false;
        final sourceChanged = inFlightSource != audioPlayer.audioSource;
        if (!_equalizerDirty && !(force && sourceChanged)) return result;
        // Dirty (change during apply) or force against a newer
        // source/session than the in-flight configure saw: reapply.
        force = true;
        continue;
      }

      _equalizerInitSource = audioPlayer.audioSource;
      _equalizerInitFuture = _configureEqualizer();
      try {
        final result = await _equalizerInitFuture!;
        if (!result) return false;
        if (!_equalizerDirty) return true;
        // A change landed while applying: push the newest values.
        force = true;
      } finally {
        _equalizerInitFuture = null;
        _equalizerInitSource = null;
      }
    }
    return _equalizerInitialized && !_equalizerDirty;
  }

  Future<bool> _configureEqualizer() async {
    final equalizer = _androidEqualizer;
    if (equalizer == null) return false;

    try {
      final params = await equalizer.parameters.timeout(
        const Duration(seconds: 3),
      );

      _cacheEqualizerBandMetadata(params);

      // Normalize the persisted gains to the real band count/range
      // (they may have been set against the fallback layout before
      // the first song) and apply them all.
      final gains = _normalizedEqualizerGains(
        equalizerBandGains.value,
        params.bands.length,
        params.minDecibels,
        params.maxDecibels,
      );
      if (!_equalizerGainsEqual(gains, equalizerBandGains.value)) {
        _persistEqualizerGains(gains);
      }
      final generation = _equalizerGeneration;
      final enabled = equalizerEnabled.value;
      for (var i = 0; i < params.bands.length; i++) {
        await params.bands[i].setGain(gains[i]);
      }

      await equalizer.setEnabled(enabled);
      _equalizerInitialized = true;
      // A change that landed while applying stays dirty and is
      // pushed by the next _applyEqualizerIfPossible / playback start.
      if (_equalizerGeneration == generation) {
        _equalizerDirty = false;
      }
      _equalizerRetryNotBefore = DateTime.fromMillisecondsSinceEpoch(0);
      return true;
    } catch (e, stackTrace) {
      _equalizerRetryNotBefore = DateTime.now().add(
        const Duration(seconds: 10),
      );
      logger.log(
        'Equalizer initialization deferred',
        error: e,
        stackTrace: stackTrace,
      );
      return false;
    }
  }

  void _cacheEqualizerBandMetadata(AndroidEqualizerParameters params) {
    final metadata = EqualizerBandMetadata(
      frequencies: params.bands.map((band) => band.centerFrequency).toList(),
      minDecibels: params.minDecibels,
      maxDecibels: params.maxDecibels,
    );
    final current = equalizerBandMetadata.value;
    final unchanged =
        current.minDecibels == metadata.minDecibels &&
        current.maxDecibels == metadata.maxDecibels &&
        current.frequencies.length == metadata.frequencies.length &&
        List.generate(
          metadata.frequencies.length,
          (i) => current.frequencies[i] == metadata.frequencies[i],
        ).every((equal) => equal);
    if (unchanged) return;

    equalizerBandMetadata.value = metadata;
    unawaited(
      addOrUpdateData<List<double>>(
        'settings',
        'equalizerBandFrequencies',
        metadata.frequencies,
      ),
    );
    unawaited(
      addOrUpdateData<double>(
        'settings',
        'equalizerMinDecibels',
        metadata.minDecibels,
      ),
    );
    unawaited(
      addOrUpdateData<double>(
        'settings',
        'equalizerMaxDecibels',
        metadata.maxDecibels,
      ),
    );
  }

  List<double> _normalizedEqualizerGains(
    List<double> gains,
    int bandCount,
    double minDecibels,
    double maxDecibels,
  ) {
    return List<double>.generate(
      bandCount,
      (i) => (i < gains.length ? gains[i] : 0.0).clamp(
        minDecibels,
        maxDecibels,
      ),
    );
  }

  bool _equalizerGainsEqual(List<double> a, List<double> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void _persistEqualizerGains(List<double> gains) {
    equalizerBandGains.value = List<double>.of(gains);
    _equalizerGeneration++;
    unawaited(
      addOrUpdateData<List<double>>('settings', 'equalizerBandGains', gains),
    );
  }

  /// Live effect parameters, or null while no source is loaded. The UI
  /// does not depend on this; it renders from the persisted values and
  /// [equalizerBandMetadata] and only uses this to refresh the cached
  /// band layout when a song is already playing.
  Future<AndroidEqualizerParameters?> getEqualizerParameters() async {
    final equalizer = _androidEqualizer;
    if (equalizer == null || audioPlayer.audioSource == null) return null;

    final initialized = await _ensureEqualizerConfigured(force: true);
    if (!initialized) return null;
    try {
      final params = await equalizer.parameters.timeout(
        const Duration(seconds: 2),
      );
      _cacheEqualizerBandMetadata(params);
      return params;
    } catch (e, stackTrace) {
      logger.log(
        'Failed to get equalizer parameters',
        error: e,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  Future<void> setEqualizerEnabled(bool enabled) async {
    // Persist first: toggling must work without a loaded song too.
    equalizerEnabled.value = enabled;
    _equalizerGeneration++;
    unawaited(addOrUpdateData<bool>('settings', 'equalizerEnabled', enabled));
    _equalizerDirty = true;
    await _applyEqualizerIfPossible();
  }

  Future<void> setEqualizerBandGain(int index, double gain) async {
    if (index < 0) return;
    final metadata = equalizerBandMetadata.value;
    final gains = _normalizedEqualizerGains(
      equalizerBandGains.value,
      index >= metadata.bandCount ? index + 1 : metadata.bandCount,
      metadata.minDecibels,
      metadata.maxDecibels,
    );
    gains[index] = gain.clamp(metadata.minDecibels, metadata.maxDecibels);
    await setEqualizerBandGains(gains);
  }

  Future<void> setEqualizerBandGains(List<double> gains) async {
    final metadata = equalizerBandMetadata.value;
    _persistEqualizerGains(
      _normalizedEqualizerGains(
        gains,
        metadata.bandCount,
        metadata.minDecibels,
        metadata.maxDecibels,
      ),
    );
    _equalizerDirty = true;
    await _applyEqualizerIfPossible();
  }

  Future<void> resetEqualizerBands() async {
    await setEqualizerBandGains(
      List<double>.filled(equalizerBandMetadata.value.bandCount, 0),
    );
  }

  /// Pushes the persisted values onto the live effect if one exists;
  /// otherwise they stay dirty and are applied on playback start.
  Future<void> _applyEqualizerIfPossible() async {
    if (_androidEqualizer == null || audioPlayer.audioSource == null) {
      return;
    }
    // _ensureEqualizerConfigured(force: true) reapplies and loops
    // (bounded) while changes land during the apply.
    await _ensureEqualizerConfigured(force: true);
  }

  bool _hasSignificantPositionChange(
    Duration currentPosition,
    Duration lastUpdatePosition,
    DateTime lastUpdateTime,
    DateTime now,
    double speed,
  ) {
    final expectedPosition =
        lastUpdatePosition + (now.difference(lastUpdateTime)) * speed;
    return (currentPosition - expectedPosition).abs() >
        const Duration(milliseconds: 500);
  }

  void _updatePlaybackState({bool force = false}) {
    if (_isUpdatingState) {
      _pendingPlaybackStateUpdate = true;
      _pendingForcedPlaybackStateUpdate |= force;
      return;
    }

    _isUpdatingState = true;

    try {
      final now = DateTime.now();
      final currentPosition = audioPlayer.position;
      final playerProcessingState = audioPlayer.processingState;
      final isPlaying =
          audioPlayer.playing &&
          playerProcessingState != ProcessingState.completed;
      final currentState = playbackState.valueOrNull;
      final newProcessingState =
          _processingStateMap[playerProcessingState] ??
          AudioProcessingState.idle;
      final bufferedPosition = audioPlayer.bufferedPosition;

      final shouldEmitProgressTick =
          currentState != null &&
          isPlaying &&
          now.difference(currentState.updateTime) >= _playbackStateHeartbeat;
      final hasBufferedPositionChange =
          currentState == null ||
          (bufferedPosition - currentState.bufferedPosition).abs() >=
              const Duration(seconds: 1);

      final shouldUpdate =
          currentState == null ||
          currentState.playing != isPlaying ||
          currentState.processingState != newProcessingState ||
          currentState.queueIndex != _currentQueueIndex ||
          currentState.speed != audioPlayer.speed ||
          shouldEmitProgressTick ||
          hasBufferedPositionChange ||
          (_hasSignificantPositionChange(
            currentPosition,
            currentState.updatePosition,
            currentState.updateTime,
            now,
            currentState.speed,
          ));

      if (force || shouldUpdate) {
        playbackState.add(
          PlaybackState(
            controls: _controls(isPlaying),
            systemActions: const {
              MediaAction.seek,
              MediaAction.seekForward,
              MediaAction.seekBackward,
            },
            androidCompactActionIndices: const [0, 1, 3],
            processingState: newProcessingState,
            playing: isPlaying,
            updatePosition: currentPosition,
            bufferedPosition: bufferedPosition,
            speed: audioPlayer.speed,
            queueIndex:
                _currentQueueIndex >= 0 &&
                    _currentQueueIndex < _queueList.length
                ? _currentQueueIndex
                : null,
            updateTime: now,
          ),
        );
      }
    } catch (e, stackTrace) {
      logger.log(
        'Error updating playback state',
        error: e,
        stackTrace: stackTrace,
      );
    } finally {
      _isUpdatingState = false;
      if (_pendingPlaybackStateUpdate) {
        final forcePendingUpdate = _pendingForcedPlaybackStateUpdate;
        _pendingPlaybackStateUpdate = false;
        _pendingForcedPlaybackStateUpdate = false;
        _updatePlaybackState(force: forcePendingUpdate);
      }
    }
  }

  void _handleProcessingStateChange(ProcessingState state) {
    try {
      if (state == ProcessingState.buffering) {
        _startBufferingWatchdog();
      } else {
        _bufferingWatchdogTimer?.cancel();
        _bufferingWatchdogTimer = null;
      }
      if (state == ProcessingState.completed) {
        if (sleepTimerEndOfSong) {
          sleepTimerExpired = true;
          sleepTimerEndOfSong = false;
          stop();
          sleepTimerNotifier.value = null;
          return;
        }

        listeningStatsService.finishListeningSession(
          countCurrentTick: true,
          wasPlaying: true,
        );

        // Queue-Ende: pausiert von vorne sichern, sonst wuerde die
        // Wiederaufnahme am Songende mit Auto-Play starten (C4).
        // Laedt danach doch ein Song (Autoplay-Empfehlung), ueber-
        // schreibt dessen erfolgreicher Start diesen Stand.
        if (repeatNotifier.value != AudioServiceRepeatMode.one &&
            repeatNotifier.value != AudioServiceRepeatMode.all &&
            !hasNext) {
          _saveResumeState(
            wasPlayingOverride: false,
            positionOverride: Duration.zero,
          );
        }

        // A running crossfade owns this transition: its finish step
        // advances exactly once. Handling completion here as well
        // would skip a song (double advance).
        if (_crossfadeActive || _crossfadeHandingOver) return;

        if (!sleepTimerExpired && !_completionEventPending) {
          _completionEventPending = true;
          final sequence = ++_completionSequence;
          final completedIndex = _currentQueueIndex;
          final completedTransition = _songTransitionCounter;

          Future.microtask(() async {
            try {
              // Drop the event if a load already superseded it
              // (user skip, crossfade handover, error retry): the
              // index/transition no longer describe the song that
              // completed, and advancing again would skip a song.
              if (!sleepTimerExpired &&
                  _completionEventPending &&
                  sequence > _handledCompletionSequence &&
                  completedIndex == _currentQueueIndex &&
                  completedTransition == _songTransitionCounter &&
                  !_crossfadeActive &&
                  !_crossfadeHandingOver) {
                _handledCompletionSequence = sequence;
                await _handleSongCompletion();
              }
            } finally {
              if (sequence == _completionSequence) {
                _completionEventPending = false;
                _completionHandlerLoadStarted = false;
              }
            }
          });
        }
      } else if (state == ProcessingState.ready) {
        if (audioPlayer.playing) _startHealthyPlaybackTimer();

        // Clear the expired flag so future song completions are not
        // blocked after a sleep timer fired in a previous session.
        // Do NOT touch sleepTimerEndOfSong here — 'ready' fires not
        // only for new songs but also on buffering recovery within the
        // same song, which would cancel an active "end of song" timer.
        sleepTimerExpired = false;
      }
    } catch (e, stackTrace) {
      logger.log(
        'Error handling processing state change',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  bool _canRetryPlayback(int index) =>
      (index >= 0 && index + 1 < _queueList.length) ||
      (repeatNotifier.value == AudioServiceRepeatMode.all &&
          _queueList.isNotEmpty) ||
      (playNextSongAutomatically.value && !offlineMode.value);

  void _cancelErrorRetryTimer() {
    _errorRetryTimer?.cancel();
    _errorRetryTimer = null;
  }

  bool get _errorHandlingScheduled => _errorRetryTimer?.isActive ?? false;

  void _resetErrorBudget() {
    _errorActionWindowStart = null;
    _errorActionCount = 0;
  }

  void _resetPlaybackErrorCaps() {
    _consecutiveErrors = 0;
    _giveUpRetryCycles = 0;
    _sameSongRetryCount = 0;
    _sameSongRetryIndex = -1;
    _streamRecoveryAttempts = 0;
    _streamRecoveryIndex = -1;
    _resetErrorBudget();
  }

  /// Caps reset only after a song actually played healthily for a
  /// while, not when its source merely loaded: a stream that loads
  /// and dies seconds later must not refill the recovery budget.
  void _startHealthyPlaybackTimer() {
    _healthyPlaybackTimer?.cancel();
    final index = _currentQueueIndex;
    final transition = _songTransitionCounter;
    _healthyPlaybackTimer = Timer(_healthyPlaybackDuration, () {
      _healthyPlaybackTimer = null;
      if (audioPlayer.playing &&
          audioPlayer.processingState == ProcessingState.ready &&
          index == _currentQueueIndex &&
          transition == _songTransitionCounter) {
        _resetPlaybackErrorCaps();
      }
    });
  }

  void _cancelHealthyPlaybackTimer() {
    _healthyPlaybackTimer?.cancel();
    _healthyPlaybackTimer = null;
  }

  /// Plant eine Fehler-Aktion mit Guards gegen Nutzer-Eingriffe
  /// (Skip/Pause/Stop/Queue-Replace) waehrend der Wartezeit.
  /// Returns false when the global error budget is exhausted; then
  /// playback pauses in place instead of looping forever.
  bool _scheduleErrorAction(Duration delay, void Function() action) {
    final now = DateTime.now();
    if (_errorActionWindowStart == null ||
        now.difference(_errorActionWindowStart!) > _errorActionWindow) {
      _errorActionWindowStart = now;
      _errorActionCount = 0;
    }
    _errorActionCount++;
    if (_errorActionCount > _maxErrorActionsPerWindow) {
      logger.log(
        'Error budget exhausted ($_maxErrorActionsPerWindow actions '
        'in ${_errorActionWindow.inMinutes}min), pausing in place',
      );
      _cancelErrorRetryTimer();
      _queuePlayWhenReady = false;
      _updatePlaybackState(force: true);
      return false;
    }
    _cancelErrorRetryTimer();
    final generation = _queueGeneration;
    final transition = _songTransitionCounter;
    _errorRetryTimer = Timer(delay, () {
      _errorRetryTimer = null;
      // Kein Index-Vergleich: _playFromQueue stellt den Index nach
      // einem Ladefehler auf den vorherigen Song zurueck, ein
      // legitimer Retry wuerde sonst verworfen. Nutzer-Skips laufen
      // ueber den Transition-Counter, Pause/Stop/Queue-Mutationen
      // canceln den Timer explizit.
      if (_restoreFailedPreserve ||
          generation != _queueGeneration ||
          transition != _songTransitionCounter ||
          _interruptedWhilePlaying ||
          sleepTimerExpired) {
        return;
      }
      action();
    });
    return true;
  }

  bool _isOnlineQueueSong(int index) {
    if (index < 0 || index >= _queueList.length) return false;
    if (offlineMode.value) return false;
    return !isLocalSongId(_queueList[index]['ytid']);
  }

  /// Mid-Song-Streamfehler oder haengendes Buffering: aktuellen Song
  /// an gleicher Position mit frischer Stream-URL neu laden (Backoff),
  /// statt haengen zu bleiben oder die Queue durchzuskippen.
  void _onStreamError(Object error, {bool immediate = false}) {
    _lastError = error.toString();
    if (_errorHandlingScheduled || _restoreFailedPreserve) return;
    // Sleep-timer stop / crossfade handover / completion own the
    // transition; recovering the old song would fight them.
    if (sleepTimerExpired || _crossfadeHandingOver) return;
    if (audioPlayer.processingState == ProcessingState.completed) return;
    _cancelHealthyPlaybackTimer();
    unawaited(_cancelCrossfade());
    final index = _currentQueueIndex;
    if (!_isOnlineQueueSong(index)) return;
    // Nutzer hat pausiert/gestoppt: keine Auto-Recovery.
    if (!_queuePlayWhenReady && !audioPlayer.playing) return;
    // Ein anderer Song laedt gerade (Nutzer-Skip): dessen Ergebnis abwarten.
    if (_currentLoadingIndex >= 0 && _currentLoadingIndex != index) return;

    final now = DateTime.now();
    if (_streamRecoveryIndex != index ||
        _lastStreamRecoveryAt == null ||
        now.difference(_lastStreamRecoveryAt!) >
            const Duration(minutes: 3)) {
      _streamRecoveryIndex = index;
      _streamRecoveryAttempts = 0;
    }
    if (_streamRecoveryAttempts >= _maxStreamRecoveryAttempts) {
      logger.log('Stream recovery exhausted for queue index $index');
      _clearPendingResume();
      _handlePlaybackError(failedIndex: index);
      return;
    }
    _streamRecoveryAttempts++;
    _lastStreamRecoveryAt = now;
    // Position sichern: nach einem Fehler meldet der Player oft 0.
    var capturedPosition = audioPlayer.position;
    if (_pendingRecoverySeek &&
        _pendingResumeYtid == _queueList[index]['ytid']?.toString() &&
        _pendingResumePosition != null &&
        _pendingResumePosition! > capturedPosition) {
      capturedPosition = _pendingResumePosition!;
    }
    const backoffs = [2, 5, 10, 20, 30];
    final delay = immediate
        ? Duration.zero
        : Duration(
            seconds: backoffs[(_streamRecoveryAttempts - 1).clamp(
              0,
              backoffs.length - 1,
            )],
          );
    logger.log(
      'Stream error, recovery attempt $_streamRecoveryAttempts '
      'for queue index $index in ${delay.inSeconds}s',
      error: error,
    );
    final generation = _queueGeneration;
    final transition = _songTransitionCounter;
    final recoveryYtid = _queueList[index]['ytid']?.toString();
    _scheduleErrorAction(delay, () {
      // ExoPlayer hat sich selbst erholt (kurzer WLAN-Aussetzer):
      // nicht neu laden und keine Position verlieren.
      if (audioPlayer.playing &&
          audioPlayer.processingState == ProcessingState.ready) {
        _lastError = null;
        return;
      }
      if (!_queuePlayWhenReady) return;
      unawaited(() async {
        final ytid = recoveryYtid;
        if (ytid != null && ytid.isNotEmpty) {
          await invalidateSongStreamCache(ytid);
          rotateStreamClients();
        }
        // Pause/Stop/Skip/Queue-Replace during the await above must
        // win: recheck generation, transition, index and intent
        // before restarting playback.
        if (generation != _queueGeneration ||
            transition != _songTransitionCounter ||
            index != _currentQueueIndex ||
            index < 0 ||
            index >= _queueList.length ||
            _queueList[index]['ytid']?.toString() != ytid ||
            !_queuePlayWhenReady ||
            _interruptedWhilePlaying ||
            sleepTimerExpired) {
          return;
        }
        if (capturedPosition > const Duration(seconds: 3)) {
          _pendingResumePosition = capturedPosition;
          _pendingResumeYtid = ytid;
          _pendingRecoverySeek = true;
        }
        await _playFromQueue(
          index,
          playWhenReady: true,
          isErrorRetry: true,
        );
      }());
    });
  }

  /// Buffering ohne Fortschritt (toter Socket nach WLAN-Wechsel)
  /// loest sonst nie einen Fehler aus und haengt endlos.
  void _startBufferingWatchdog() {
    _bufferingWatchdogTimer?.cancel();
    _bufferingWatchdogTimer = Timer(_bufferingWatchdogTimeout, () {
      _bufferingWatchdogTimer = null;
      if (audioPlayer.processingState != ProcessingState.buffering) return;
      // Lade-Transition hat eigenes Timeout + Retry-Logik.
      if (_currentLoadingIndex >= 0) return;
      if (!_queuePlayWhenReady) return;
      logger.log('Buffering watchdog fired, recovering stream');
      _onStreamError('Buffering watchdog timeout', immediate: true);
    });
  }

  /// Oeffentlicher Recovery-Check, z. B. wenn die App wieder in den
  /// Vordergrund kommt (Handy entsperrt, WLAN wieder da).
  void recoverPlaybackIfStuck() {
    if (_restoreInProgress || _restoreFailedPreserve) return;
    if (_errorHandlingScheduled || _currentLoadingIndex >= 0) return;
    if (!_queuePlayWhenReady) return;
    if (!_isOnlineQueueSong(_currentQueueIndex)) return;
    final state = audioPlayer.processingState;
    final stuck =
        state == ProcessingState.buffering ||
        (state == ProcessingState.idle && audioPlayer.audioSource != null) ||
        (_lastError != null && !audioPlayer.playing);
    if (stuck) {
      logger.log('recoverPlaybackIfStuck: state=$state, recovering');
      _onStreamError('Stuck playback on resume', immediate: true);
    }
  }

  void _handlePlaybackError({int? failedIndex}) {
    // Doppelmeldung (play()-Future + Event-Stream + Idle-Listener)
    // darf nicht doppelt skippen/zaehlen.
    if (_errorHandlingScheduled) return;
    if (sleepTimerExpired || _crossfadeHandingOver) return;
    _cancelHealthyPlaybackTimer();
    // Fehlgeschlagener Restore: nicht zum naechsten Song springen
    // (Auto-Play trotz Pause, C1) und die gespeicherte Position in
    // Hive nicht ueberschreiben (C5). Pending leeren (C6), Queue
    // bleibt pausiert stehen, Play startet sie manuell.
    // Recovery-Seeks sind davon ausgenommen, sonst wuerde ein
    // fehlgeschlagener Recovery-Reload als Restore-Fehler enden.
    final failedYtid = (failedIndex != null &&
            failedIndex >= 0 &&
            failedIndex < _queueList.length)
        ? _queueList[failedIndex]['ytid']?.toString()
        : null;
    if (!_pendingRecoverySeek &&
        _pendingResumePosition != null &&
        _pendingResumeYtid != null &&
        (failedYtid == null || _pendingResumeYtid == failedYtid)) {
      _clearPendingResume();
      _restoreFailedPreserve = true;
      _queuePlayWhenReady = false;
      _lastError = null;
      _consecutiveErrors = 0;
      _resumeSaveTimer?.cancel();
      logger.log('Resume restore failed; keeping saved position');
      return;
    }
    final retryIndex = failedIndex ?? _currentQueueIndex;
    // Spielabsicht durchreichen: pausierte Wiederaufnahme darf
    // beim Fehler-Skip nicht auto-playen (C1).
    final playWhenReady = _queuePlayWhenReady;

    // Fehlgeschlagener Recovery-Reload: zurueck in die Recovery-
    // Schleife (Versuchs-Cap dort), nicht sofort skippen.
    if (_pendingRecoverySeek &&
        retryIndex == _streamRecoveryIndex &&
        playWhenReady) {
      _onStreamError(_lastError ?? 'Recovery reload failed');
      return;
    }

    // Gleichen Song erst mit Backoff erneut versuchen: bei Netz-/
    // Doze-Problemen ist der naechste Song genauso betroffen, und
    // schnelles Durchskippen + Stop war der Bug "stopt nach ca.
    // 3 Songs bei gesperrtem Handy".
    if (_isOnlineQueueSong(retryIndex)) {
      if (_sameSongRetryIndex != retryIndex) {
        _sameSongRetryIndex = retryIndex;
        _sameSongRetryCount = 0;
      }
      if (_sameSongRetryCount < _maxSameSongRetries) {
        _sameSongRetryCount++;
        _lastError = null;
        final delay = Duration(seconds: _sameSongRetryCount == 1 ? 3 : 10);
        logger.log(
          'Retrying queue index $retryIndex '
          '(attempt $_sameSongRetryCount) in ${delay.inSeconds}s',
        );
        _scheduleErrorAction(delay, () {
          unawaited(
            _playFromQueue(
              retryIndex,
              playWhenReady: playWhenReady,
              isErrorRetry: true,
            ),
          );
        });
        return;
      }
    }
    _sameSongRetryCount = 0;
    _sameSongRetryIndex = -1;
    _clearPendingResume();

    _consecutiveErrors++;
    logger.log(
      'Playback error occurred. Consecutive errors: $_consecutiveErrors',
      error: _lastError,
    );
    _lastError = null;

    if (_consecutiveErrors >= _maxConsecutiveErrors) {
      // Nicht stop(): das loescht Quelle/Foreground/Notification und
      // die App wirkt kaputt. Pausiert stehen bleiben, Spielabsicht
      // behalten und in groesseren Abstaenden erneut versuchen, bis
      // das Netz zurueck ist (begrenzte Zyklen gegen Akkuverbrauch).
      _giveUpRetryCycles++;
      _updatePlaybackState(force: true);
      if (!playWhenReady || _giveUpRetryCycles > _maxGiveUpRetryCycles) {
        _queuePlayWhenReady = false;
        logger.log('Max consecutive errors reached. Pausing in place.');
        return;
      }
      logger.log(
        'Max consecutive errors reached. Pausing, long retry '
        'cycle $_giveUpRetryCycles in 45s.',
      );
      _scheduleErrorAction(const Duration(seconds: 45), () {
        if (!_queuePlayWhenReady) return;
        _consecutiveErrors = 0;
        final target =
            retryIndex >= 0 && retryIndex < _queueList.length
            ? retryIndex
            : _currentQueueIndex;
        if (target < 0 || target >= _queueList.length) return;
        unawaited(
          _playFromQueue(target, playWhenReady: true, isErrorRetry: true),
        );
      });
      return;
    }

    if (_canRetryPlayback(retryIndex)) {
      _scheduleErrorAction(_errorRetryDelay, () {
        unawaited(
          _skipToNextFrom(
            retryIndex,
            playWhenReady: playWhenReady,
            isErrorRetry: true,
          ),
        );
      });
    } else {
      // Letzter Song fehlgeschlagen: pausiert stehen bleiben, Play
      // laedt ihn erneut (siehe play()-Idle-Handling).
      _queuePlayWhenReady = false;
      _updatePlaybackState(force: true);
    }
  }

  Future<void> _handleSongCompletion() async {
    // Paused exactly at the end (pause raced the completion event):
    // do not auto-advance or auto-repeat against the user's intent.
    if (!_queuePlayWhenReady) return;
    try {
      if (_hasCurrentQueueIndex) {
        _addToHistory(_queueList[_currentQueueIndex]);
      }

      // Determine what to play next based on queue position and repeat mode
      if (repeatNotifier.value == AudioServiceRepeatMode.one) {
        // Repeat single song - play current song again
        await playAgain();
      } else {
        // For all other cases (next song, repeat all, auto-play), skipToNext handles it
        await skipToNext(playWhenReady: true, fromCompletion: true);
      }
    } catch (e, stackTrace) {
      logger.log(
        'Error handling song completion',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  /// Queues one similar song when the current song is the last of
  /// the queue. [urgent] means playback already reached the end
  /// (completion or error): retry a few times instead of leaving
  /// the queue in a dead end. A plain prefetch while playing tries
  /// once; the completion path retries urgently if it failed.
  Future<void> _backgroundAddSongsToQueue({
    bool urgent = false,
    bool isErrorRetry = false,
  }) async {
    if (_backgroundAddInFlight) {
      // Join the running fetch; if it fails, an urgent caller still
      // gets its retries afterwards instead of a dead end.
      if (urgent) {
        _backgroundAddUrgentPending = true;
        _backgroundAddUrgentIsErrorRetry = isErrorRetry;
      }
      return;
    }
    _backgroundAddInFlight = true;
    var inserted = false;
    try {
      inserted = await _runBackgroundAddSongsToQueue(
        urgent: urgent,
        isErrorRetry: isErrorRetry,
      );
    } finally {
      _backgroundAddInFlight = false;
      if (!inserted && _backgroundAddUrgentPending) {
        _backgroundAddUrgentPending = false;
        final pendingIsErrorRetry = _backgroundAddUrgentIsErrorRetry;
        _backgroundAddUrgentIsErrorRetry = false;
        unawaited(
          _backgroundAddSongsToQueue(
            urgent: true,
            isErrorRetry: pendingIsErrorRetry,
          ),
        );
      } else {
        _backgroundAddUrgentPending = false;
        _backgroundAddUrgentIsErrorRetry = false;
      }
    }
  }

  Future<bool> _runBackgroundAddSongsToQueue({
    required bool urgent,
    required bool isErrorRetry,
  }) async {
    // Repeat modes keep the queue cycling, so extending it would corrupt it.
    if (!playNextSongAutomatically.value ||
        offlineMode.value ||
        hasNext ||
        repeatNotifier.value != AudioServiceRepeatMode.none ||
        sleepTimerExpired) {
      return false;
    }

    final baseIndex = _currentQueueIndex;
    final baseYtid = _hasCurrentQueueIndex
        ? _queueList[baseIndex]['ytid']?.toString()
        : null;
    if (baseYtid == null || baseYtid.isEmpty || isLocalSongId(baseYtid)) {
      return false;
    }
    final generation = _queueGeneration;

    bool stillRelevant() {
      if (generation != _queueGeneration ||
          _currentQueueIndex != baseIndex ||
          baseIndex >= _queueList.length ||
          _queueList[baseIndex]['ytid']?.toString() != baseYtid ||
          hasNext ||
          !playNextSongAutomatically.value ||
          offlineMode.value ||
          repeatNotifier.value != AudioServiceRepeatMode.none ||
          sleepTimerExpired) {
        return false;
      }
      if (audioPlayer.playing) return true;
      // At the queue end the player is completed (or idle after an
      // error), not playing: requiring `playing` here discarded
      // every recommendation fetched after completion and left
      // autoplay in a dead end. The play intent distinguishes
      // "ended, keep going" from "user paused/stopped".
      final state = audioPlayer.processingState;
      return _queuePlayWhenReady &&
          (state == ProcessingState.completed ||
              state == ProcessingState.idle);
    }

    final maxAttempts = urgent ? 3 : 1;
    const retryDelays = [Duration(seconds: 2), Duration(seconds: 5)];
    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      if (attempt > 0) {
        await Future.delayed(retryDelays[attempt - 1]);
      }
      if (!stillRelevant()) return false;
      try {
        final knownYtids = <String>{};
        for (final song in _queueList) {
          if (song['ytid'] != null) knownYtids.add(song['ytid'].toString());
        }
        for (final song in _historyList) {
          if (song['ytid'] != null) knownYtids.add(song['ytid'].toString());
        }

        final recommended =
            await getSimilarSong(baseYtid, excludedYtIds: knownYtids).timeout(
              const Duration(seconds: 10),
              onTimeout: () {
                logger.log('Background song fetch timed out');
                return null;
              },
            );

        if (recommended == null) continue;
        if (!stillRelevant()) return false;

        await _insertRecommendedSong(
          recommended,
          isErrorRetry: isErrorRetry,
        );
        return true;
      } catch (e, stackTrace) {
        logger.log(
          'Error in background song addition',
          error: e,
          stackTrace: stackTrace,
        );
      }
    }
    return false;
  }

  Map? _getCurrentSongForRecommendations() {
    final currentMediaItem = mediaItem.valueOrNull;

    if (currentMediaItem == null || currentMediaItem.id.isEmpty) {
      logger.log('No current media item available');
      return null;
    }

    return mediaItemToMap(currentMediaItem);
  }

  void _addToHistory(Map song) {
    try {
      final historySong = cloneMap(song);
      _historyList.insert(0, historySong);

      // Clear manually added/auto-picked flags since song has been played
      song['isManuallyAdded'] = false;
      song['isAutoPicked'] = false;

      if (_historyList.length > _maxHistorySize) {
        _historyList.removeRange(_maxHistorySize, _historyList.length);
      }
    } catch (e, stackTrace) {
      logger.log('Error adding to history', error: e, stackTrace: stackTrace);
    }
  }

  Future<void> addToQueue(Map song, {bool playNext = false}) async {
    _resumeRestoreAttempted = true;
    // Inserting shifts the crossfade target index.
    if (playNext) unawaited(_cancelCrossfade());
    try {
      if (song['ytid'] == null || song['ytid'].toString().isEmpty) {
        logger.log('Invalid song data for queue');
        return;
      }

      final insertIndex = playNext
          ? (_currentQueueIndex + 1).clamp(0, _queueList.length)
          : _queueList.length;

      final isFirstSong = await _insertSongToQueueInternal(
        song,
        insertIndex,
        flagName: 'isManuallyAdded',
      );

      if (isFirstSong) {
        await _playFromQueue(0);
      }
    } catch (e, stackTrace) {
      logger.log('Error adding to queue', error: e, stackTrace: stackTrace);
    }
  }

  Future<void> _insertRecommendedSong(
    Map song, {
    bool isErrorRetry = false,
  }) async {
    try {
      if (song['ytid'] == null || song['ytid'].toString().isEmpty) {
        logger.log('Invalid recommended song data for queue');
        return;
      }

      final insertIndex = _queueList.length;

      // Check BEFORE insertion: is the current song the last in queue?
      final isCurrentSongAtEnd =
          _queueList.isNotEmpty && _currentQueueIndex == _queueList.length - 1;

      final isFirstSong = await _insertSongToQueueInternal(
        song,
        insertIndex,
        flagName: 'isAutoPicked',
      );

      final state = audioPlayer.processingState;
      final shouldPlayInsertedSong =
          playNextSongAutomatically.value &&
          !sleepTimerExpired &&
          _queuePlayWhenReady &&
          _currentLoadingIndex == -1 &&
          (state == ProcessingState.completed ||
              state == ProcessingState.idle) &&
          isCurrentSongAtEnd;

      if (shouldPlayInsertedSong) {
        await _playFromQueue(
          insertIndex,
          playWhenReady: true,
          isErrorRetry: isErrorRetry,
        );
      } else if (isFirstSong) {
        await _playFromQueue(0);
      }
    } catch (e, stackTrace) {
      logger.log(
        'Error inserting recommended song',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  Future<bool> _insertSongToQueueInternal(
    Map song,
    int insertIndex, {
    required String flagName,
  }) async {
    final queueSong = _queueEntryIds.createSong(song);
    queueSong[flagName] = true;
    _queueList.insert(insertIndex, queueSong);

    final isFirstSong = _currentQueueIndex < 0;
    if (isFirstSong) {
      _currentQueueIndex = 0;
    }

    _updateQueueMediaItems();
    _cleanupOldPreloadedSongs();

    return !audioPlayer.playing && _queueList.length == 1;
  }

  void _cleanupOldPreloadedSongs() {
    Future.microtask(() async {
      try {
        final queueYtIds = _queueList
            .map((song) => song['ytid']?.toString())
            .where((ytid) => ytid != null)
            .toSet();

        _preloadedAt.removeWhere((ytid, _) => !queueYtIds.contains(ytid));
        // _preloadingYtIds nicht anfassen: laufende Preloads wuerden
        // sonst doppelt gestartet und der Zaehler verfaelscht.
      } catch (e, stackTrace) {
        logger.log(
          'Error cleaning up preloaded songs',
          error: e,
          stackTrace: stackTrace,
        );
      }
    });
  }

  Future<void> addPlaylistToQueue(
    List<Map> songs, {
    bool replace = false,
    int? startIndex,
    bool? shuffle,
    String? sourcePlaylistId,
  }) async {
    if (replace) currentQueuePlaylistId.value = sourcePlaylistId;
    try {
      final manuallyAddedSongs = replace ? _getUnplayedManualSongs() : <Map>[];
      final shuffleAfterReplace = shuffle ?? shuffleNotifier.value;
      final generation = replace ? ++_queueGeneration : _queueGeneration;
      if (replace) {
        unawaited(_cancelCrossfade());
        // Queue-Replace verwirft eine ausstehende Resume-Position
        // und bricht einen noch laufenden Restore ab (C6/C7).
        _clearPendingResume();
        _restoreFailedPreserve = false;
        _resumeRestoreAttempted = true;
        _queueList.clear();
        _originalQueueList.clear();
        _originalQueueEntriesById.clear();
        _currentQueueIndex = 0;
        _currentLoadingIndex = -1;
        _currentLoadingTransitionId = -1;
        _resetPreloadingState();
        if (shuffleNotifier.value != shuffleAfterReplace) {
          shuffleNotifier.value = shuffleAfterReplace;
          unawaited(
            Hive.box('settings').put('shuffleEnabled', shuffleAfterReplace),
          );
          await audioPlayer.setShuffleModeEnabled(shuffleAfterReplace);
          // Ein zweiter Replace/Stop waehrend des awaits gewinnt.
          if (generation != _queueGeneration) return;
        }
      }

      int? targetQueueIndex;
      Map? startSong;
      final newSongs = <Map>[];
      final appendedStartQueueIndex = !replace && startIndex != null
          ? appendedQueueIndexForSourceIndex(
              songs,
              startIndex,
              _queueList.length,
            )
          : null;

      final appendedSongs = <Map>[];
      for (var i = 0; i < songs.length; i++) {
        final song = songs[i];
        if (song['ytid'] != null && song['ytid'].toString().isNotEmpty) {
          final queueSong = _queueEntryIds.createSong(song);
          if (replace) {
            newSongs.add(queueSong);
            if (startIndex == i) startSong = queueSong;
          } else {
            _queueList.add(queueSong);
            appendedSongs.add(queueSong);
          }
        }
      }

      // Appended songs (e.g. song radio) must also land in the saved
      // original order, otherwise turning shuffle off restores that
      // order and silently drops them (manual songs survive via the
      // manual-song path, appended playlist/radio songs do not).
      if (!replace &&
          appendedSongs.isNotEmpty &&
          shuffleNotifier.value &&
          _originalQueueList.isNotEmpty) {
        _originalQueueList.addAll(cloneMaps(appendedSongs));
        _rebuildOriginalQueueEntryIndex();
      }

      if (replace) {
        if (shuffleAfterReplace && newSongs.isNotEmpty) {
          _originalQueueList.addAll(cloneMaps(newSongs));
          _rebuildOriginalQueueEntryIndex();
          newSongs
            ..remove(startSong)
            ..shuffle();
          _queueList
            ..addAll(startSong != null ? [startSong] : <Map>[])
            ..addAll(newSongs);
          targetQueueIndex = 0;
        } else {
          _queueList.addAll(newSongs);
          if (startSong != null) {
            targetQueueIndex = _queueList.indexOf(startSong);
          }
        }
      }

      if (replace && manuallyAddedSongs.isNotEmpty) {
        // Always insert after the starting song index
        final insertIndex = (targetQueueIndex ?? 0) + 1;
        final safeInsertIndex = insertIndex > _queueList.length
            ? _queueList.length
            : insertIndex;
        _queueList.insertAll(safeInsertIndex, manuallyAddedSongs);
      }

      _hydrateQueueEntryIds();
      _updateQueueMediaItems();

      if (replace && _queueList.isEmpty) {
        // Leere Ersatz-Queue loescht den Resume-State (C2) und stoppt
        // die verwaiste Quelle, statt sie weiterlaufen zu lassen.
        _songTransitionCounter++;
        _currentLoadingIndex = -1;
        _currentLoadingTransitionId = -1;
        _queuePlayWhenReady = false;
        try {
          await audioPlayer.stop();
        } catch (_) {}
        await _clearResumeState();
      } else if (targetQueueIndex != null) {
        await _playFromQueue(targetQueueIndex);
      } else if (appendedStartQueueIndex != null) {
        await _playFromQueue(appendedStartQueueIndex);
      } else if (replace && _queueList.isNotEmpty) {
        await _playFromQueue(0);
      }
    } catch (e, stackTrace) {
      logger.log(
        'Error adding playlist to queue',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> removeFromQueue(int index) async {
    try {
      if (index < 0 || index >= _queueList.length) return;
      // Indices shift: a crossfade target would point at the wrong song.
      unawaited(_cancelCrossfade());
      // Indizes verschieben sich: geplante Fehler-Aktion waere falsch.
      if (index <= _currentQueueIndex) _cancelErrorRetryTimer();

      final removedSong = _queueList[index];
      if (_pendingResumeYtid != null &&
          _pendingResumeYtid == removedSong['ytid']?.toString()) {
        _clearPendingResume();
      }
      final removedQueueEntryId = _queueEntryIds.ensureId(removedSong);
      _queueList.removeAt(index);

      if (shuffleNotifier.value && _originalQueueList.isNotEmpty) {
        _originalQueueList.removeWhere(
          (s) => _queueEntryIds.ensureId(s) == removedQueueEntryId,
        );
        _rebuildOriginalQueueEntryIndex();
      }

      if (index == _currentLoadingIndex) {
        _currentLoadingIndex = -1;
        _currentLoadingTransitionId = -1;
      } else if (index < _currentLoadingIndex) {
        _currentLoadingIndex--;
      }

      if (index < _currentQueueIndex) {
        _currentQueueIndex--;
      } else if (index == _currentQueueIndex) {
        if (_queueList.isEmpty) {
          await stop();
        } else {
          if (_currentQueueIndex >= _queueList.length) {
            _currentQueueIndex = _queueList.length - 1;
          }
          await _playFromQueue(
            _currentQueueIndex,
            playWhenReady: shouldContinuePlayback,
          );
        }
      }

      _hydrateQueueEntryIds();
      _updateQueueMediaItems();
    } catch (e, stackTrace) {
      logger.log('Error removing from queue', error: e, stackTrace: stackTrace);
    }
  }

  void _moveQueueEntry(int oldIndex, int newIndex) {
    unawaited(_cancelCrossfade());
    _cancelErrorRetryTimer();
    final song = _queueList.removeAt(oldIndex);
    _queueList.insert(newIndex, song);
    _currentQueueIndex = indexAfterQueueReorder(
      _currentQueueIndex,
      oldIndex,
      newIndex,
    );
    _currentLoadingIndex = indexAfterQueueReorder(
      _currentLoadingIndex,
      oldIndex,
      newIndex,
    );
    _updateQueueMediaItems();
  }

  Future<void> reorderQueue(int oldIndex, int newIndex) async {
    try {
      _queueEntryIds.ensureIds(_queueList);

      if (oldIndex < 0 ||
          oldIndex >= _queueList.length ||
          newIndex < 0 ||
          newIndex > _queueList.length - 1) {
        return;
      }

      _moveQueueEntry(oldIndex, newIndex);
    } catch (e, stackTrace) {
      logger.log('Error reordering queue', error: e, stackTrace: stackTrace);
    }
  }

  Future<void> reorderQueueById(String queueEntryId, int targetIndex) async {
    try {
      _queueEntryIds.ensureIds(_queueList);

      final oldIndex = _queueList.indexWhere(
        (s) => _queueEntryIds.ensureId(s) == queueEntryId,
      );
      if (oldIndex == -1) return;

      final newIndex = targetIndex.clamp(0, _queueList.length - 1);
      _moveQueueEntry(oldIndex, newIndex);
    } catch (e, stackTrace) {
      logger.log(
        'Error reordering queue by id',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  void clearQueue() {
    try {
      unawaited(_cancelCrossfade());
      _cancelErrorRetryTimer();
      _queueGeneration++;
      _resumeRestoreAttempted = true;
      _clearPendingResume();
      final currentSong = _hasCurrentQueueIndex
          ? cloneMap(_queueList[_currentQueueIndex])
          : null;

      _queueList.clear();
      _originalQueueList.clear();
      _originalQueueEntriesById.clear();

      if (currentSong != null) {
        _queueList.add(currentSong);
        _originalQueueList.add(cloneMap(currentSong));
        _rebuildOriginalQueueEntryIndex();
      }

      _currentQueueIndex = currentSong != null ? 0 : -1;
      _currentLoadingIndex = -1;
      _currentLoadingTransitionId = -1;
      _resetPreloadingState();
      _hydrateQueueEntryIds();
      _updateQueueMediaItems();
      if (_queueList.isEmpty) {
        _songTransitionCounter++;
        _queuePlayWhenReady = false;
        unawaited(audioPlayer.stop().catchError((Object _) {}));
        unawaited(_clearResumeState());
      }
      _updatePlaybackState();
    } catch (e, stackTrace) {
      logger.log('Error clearing queue', error: e, stackTrace: stackTrace);
    }
  }

  void _updateQueueMediaItems({bool scheduleResumeSave = true}) {
    try {
      _queueEntryIds.ensureIds(_queueList);

      final mediaItems = _buildQueueMediaItems();
      queue.add(mediaItems);

      _queueMapStream.add(List.unmodifiable(_queueList));

      if (_currentQueueIndex >= 0 && _currentQueueIndex < mediaItems.length) {
        final currentMediaItem = mediaItems[_currentQueueIndex];
        mediaItem.add(currentMediaItem);
      }
      if (scheduleResumeSave) _scheduleResumeSave();
    } catch (e, stackTrace) {
      logger.log(
        'Error updating queue media items',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  void _emitOptimisticLoadingState({
    Map? song,
    int? queueIndex,
    bool includeMediaItem = false,
    String? mediaId,
  }) {
    try {
      if (includeMediaItem && song != null) {
        var immediateMediaItem = mapToMediaItem(song);
        if (mediaId != null) {
          immediateMediaItem = immediateMediaItem.copyWith(id: mediaId);
        }
        Future.microtask(() {
          mediaItem.add(immediateMediaItem);
        });
      }

      playbackState.add(
        PlaybackState(
          controls: [
            MediaControl.skipToPrevious,
            MediaControl.pause,
            MediaControl.stop,
            MediaControl.skipToNext,
          ],
          systemActions: const {
            MediaAction.seek,
            MediaAction.seekForward,
            MediaAction.seekBackward,
          },
          androidCompactActionIndices: const [0, 1, 3],
          processingState: AudioProcessingState.loading,
          speed: audioPlayer.speed,
          queueIndex:
              queueIndex ?? (_hasCurrentQueueIndex ? _currentQueueIndex : null),
          updateTime: DateTime.now(),
        ),
      );
    } catch (e, stackTrace) {
      logger.log(
        'Error emitting optimistic loading state',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> _playFromQueue(
    int index, {
    bool playWhenReady = true,
    bool isErrorRetry = false,
    bool fromCompletion = false,
  }) async {
    // Any explicit load supersedes a running crossfade. The handover
    // path clears the crossfade state before calling this, so its
    // cancel is a no-op there.
    unawaited(_cancelCrossfade());
    if (_pendingHandoverYtid != null &&
        (index < 0 ||
            index >= _queueList.length ||
            _queueList[index]['ytid']?.toString() != _pendingHandoverYtid)) {
      _pendingHandoverPosition = null;
      _pendingHandoverYtid = null;
    }
    if (index < 0 || index >= _queueList.length) {
      logger.log('Invalid queue index: $index');
      return;
    }
    if (!isErrorRetry) {
      // Nutzer-/Completion-getriebener Wechsel macht geplante
      // Fehler-Aktionen und Zaehler des alten Songs obsolet.
      _cancelHealthyPlaybackTimer();
      _resetErrorBudget();
      _consecutiveErrors = 0;
      _cancelErrorRetryTimer();
      _bufferingWatchdogTimer?.cancel();
      _bufferingWatchdogTimer = null;
      _sameSongRetryCount = 0;
      _sameSongRetryIndex = -1;
      _giveUpRetryCycles = 0;
      // Expliziter Start superseded einen fehlgeschlagenen Restore,
      // sonst wuerden Fehler-Timer am Preserve-Guard verpuffen.
      _restoreFailedPreserve = false;
      if (index != _streamRecoveryIndex) {
        _streamRecoveryAttempts = 0;
        _streamRecoveryIndex = -1;
      }
    }

    // Same song already loading: keep the load, but honour the newest
    // play/pause intent instead of silently dropping the request.
    if (_currentLoadingIndex == index) {
      if (!isErrorRetry) _queuePlayWhenReady = playWhenReady;
      return;
    }

    // A completion handler may start at most one load, and only if no
    // newer load is already running. User skips and error retries
    // always supersede a running load via the transition counter.
    if (_currentLoadingIndex >= 0 && fromCompletion) {
      if (_completionHandlerLoadStarted) return;
      _completionHandlerLoadStarted = true;
    }

    // Start new transition
    _songTransitionCounter++;
    final currentTransitionId = _songTransitionCounter;
    _currentLoadingIndex = index;
    _currentLoadingTransitionId = currentTransitionId;
    _queuePlayWhenReady = playWhenReady;

    try {
      final previousQueueIndex = _currentQueueIndex;
      final previousMediaItem = mediaItem.valueOrNull;
      _currentQueueIndex = index;

      final currentSong = _queueList[_currentQueueIndex];
      final currentMediaItem = _getMediaItemForQueue(currentSong);
      final uniqueId = currentMediaItem.id;

      await Future.microtask(() {
        mediaItem.add(currentMediaItem);
      });

      // Queue kann waehrend des awaits ersetzt worden sein (C7).
      if (_isStaleTransition(currentTransitionId) ||
          index >= _queueList.length) {
        return;
      }

      _emitOptimisticLoadingState(
        queueIndex: _currentQueueIndex,
        mediaId: uniqueId,
      );

      final success = await playSong(
        _queueList[index],
        mediaId: uniqueId,
        transitionId: currentTransitionId,
        playWhenReady: playWhenReady,
      );

      // Only process result if this is still the current transition
      if (currentTransitionId == _currentLoadingTransitionId) {
        if (success) {
          // Only the same-song load retry is done. Consecutive/give-up
          // caps reset after sustained healthy playback (or a user /
          // completion driven switch), not on mere load success.
          _sameSongRetryCount = 0;
          _sameSongRetryIndex = -1;
          _lastError = null;
          _restoreFailedPreserve = false;
          _scheduleResumeSave();
          _preloadUpcomingSongs();
          // Trigger background song addition if auto-play is enabled
          if (playNextSongAutomatically.value) {
            unawaited(_backgroundAddSongsToQueue());
          }
        } else {
          _currentQueueIndex = previousQueueIndex;
          mediaItem.add(previousMediaItem);
          _updatePlaybackState();
          _handlePlaybackError(failedIndex: index);
        }
      }
    } catch (e, stackTrace) {
      logger.log('Error playing from queue', error: e, stackTrace: stackTrace);
      if (!_isStaleTransition(currentTransitionId)) {
        _handlePlaybackError(failedIndex: index);
      }
    } finally {
      // Only reset if this is still the transition that started it
      if (currentTransitionId == _currentLoadingTransitionId) {
        _currentLoadingIndex = -1;
        _currentLoadingTransitionId = -1;
      }
    }
  }

  /// Re-runs the upcoming-song preload after songs were appended to the
  /// queue outside of a song transition (e.g. song radio), where the
  /// transition-triggered preload already ran on the shorter queue.
  void refreshUpcomingPreload() => _preloadUpcomingSongs();

  void _preloadUpcomingSongs() {
    // Don't attempt to preload while offline mode is enabled or no current song
    if (offlineMode.value || _currentQueueIndex < 0) return;

    // Let the current song start first; preload the next songs ~2 s later.
    // A skip reschedules this, so preloading always follows the new song.
    _preloadTimer?.cancel();
    final scheduledIndex = _currentQueueIndex;
    _preloadTimer = Timer(const Duration(seconds: 2), () {
      if (_currentQueueIndex != scheduledIndex) return;
      unawaited(_runPreloadUpcoming());
    });
  }

  Future<void> _runPreloadUpcoming() async {
    if (offlineMode.value || _currentQueueIndex < 0) return;
    await Future.microtask(() async {
      try {
        final songsToPreload = <Map>[];

        for (var i = 1; i <= _effectiveQueueLookahead; i++) {
          final nextIndex = _currentQueueIndex + i;
          if (nextIndex < _queueList.length) {
            final nextSong = _queueList[nextIndex];
            final ytid = nextSong['ytid'];

            final preloadedAt = ytid == null ? null : _preloadedAt[ytid];
            final preloadFresh =
                preloadedAt != null &&
                DateTime.now().difference(preloadedAt) < _preloadedFreshness;
            if (ytid != null &&
                !isLocalSongId(ytid) &&
                !isSongAlreadyOffline(ytid) &&
                !preloadFresh &&
                !_preloadingYtIds.contains(ytid)) {
              songsToPreload.add(nextSong);
            }
          }
        }

        await _preloadSongsSequentially(songsToPreload);
      } catch (e, stackTrace) {
        logger.log(
          'Error in _preloadUpcomingSongs',
          error: e,
          stackTrace: stackTrace,
        );
      }
    });
  }

  Future<void> _preloadSongsSequentially(List<Map> songsToPreload) async {
    for (final song in songsToPreload) {
      // Kein endloses Warten, falls der Zaehler je leakt.
      var waited = Duration.zero;
      while (_activePreloadCount >= _maxConcurrentPreloads &&
          waited < const Duration(seconds: 30)) {
        await Future.delayed(const Duration(milliseconds: 100));
        waited += const Duration(milliseconds: 100);
      }

      final ytid = song['ytid'];
      if (ytid == null || _preloadingYtIds.contains(ytid)) {
        continue;
      }

      unawaited(_preloadSingleSongControlled(song));
    }
  }

  Future<void> _preloadSingleSongControlled(Map nextSong) async {
    final ytid = nextSong['ytid'];
    if (ytid == null || isLocalSongId(ytid)) return;

    _preloadingYtIds.add(ytid);
    _activePreloadCount++;
    String? preloadUrl;

    try {
      // Don't attempt to fetch remote streams while offline mode is enabled
      if (offlineMode.value) {
        logger.log('Offline mode enabled; skipping preload for $ytid');
        preloadUrl = null;
      } else {
        // fetchSongStreamUrl handles caching, freshness checks, and validation
        preloadUrl = await fetchSongStreamUrl(ytid, nextSong['isLive'] ?? false)
            .timeout(
              const Duration(seconds: 20),
              onTimeout: () {
                logger.log('Preload timeout for song $ytid');
                return null;
              },
            );
      }
    } catch (e, stackTrace) {
      logger.log(
        'Error preloading song $ytid',
        error: e,
        stackTrace: stackTrace,
      );
    } finally {
      _preloadingYtIds.remove(ytid);
      if (_activePreloadCount > 0) {
        _activePreloadCount--;
      }
      if (preloadUrl != null && preloadUrl.isNotEmpty) {
        _preloadedAt[ytid.toString()] = DateTime.now();
      }
    }
  }

  bool _isCrossfadeCurrent(int generation, AudioPlayer player) =>
      generation == _crossfadeGeneration &&
      _crossfadeActive &&
      identical(_crossfadePlayer, player);

  /// Cancels a running crossfade: stops/disposes ONLY the throwaway
  /// crossfade player and restores the main player's volume. Safe to
  /// call when no crossfade is running (still invalidates any stale
  /// crossfade/handover continuation via the generation counter).
  Future<void> _cancelCrossfade({int? generation}) async {
    if (generation != null && generation != _crossfadeGeneration) return;
    _crossfadeGeneration++;
    if (_crossfadeHandingOver && _handoverLivePlayer != null) {
      if (_handoverOwnCancelPending) {
        _handoverOwnCancelPending = false;
      } else {
        // Superseded handover: silence the overlap now. The finally
        // in _finishCrossfade still disposes it and unmutes main.
        try {
          await _handoverLivePlayer!.stop();
        } catch (_) {}
      }
    }
    _crossfadeTimer?.cancel();
    _crossfadeTimer = null;
    final player = _crossfadePlayer;
    _crossfadePlayer = null;
    final wasActive = _crossfadeActive;
    final baseVolume = _crossfadeBaseVolume;
    final volumeGeneration = _volumeGeneration;
    _crossfadeActive = false;
    _crossfadeFromIndex = -1;
    _crossfadeTargetIndex = -1;
    _crossfadeProgress = 0;
    if (!wasActive && player == null) return;
    // Restore the user's volume, unless they changed it meanwhile.
    if (volumeGeneration == _volumeGeneration) {
      try {
        await audioPlayer.setVolume(baseVolume.clamp(0.0, 1.0));
      } catch (_) {}
    }
    if (player != null) {
      try {
        await player.stop();
      } catch (_) {}
      try {
        await player.dispose();
      } catch (_) {}
    }
    // Completion may have been suppressed while the crossfade was
    // active; hand it back so playback does not stick at the end.
    if (wasActive &&
        audioPlayer.processingState == ProcessingState.completed &&
        _queuePlayWhenReady &&
        !sleepTimerExpired &&
        _currentLoadingIndex == -1) {
      await _handleSongCompletion();
    }
  }

  /// Starts a crossfade to the next song if enabled and the current
  /// song is within the crossfade window of its end. Repeat-one never
  /// crossfades (the same song repeats); repeat-all wraps to the
  /// first song; at the queue end with repeat-none, autoplay/completion
  /// handling owns the transition.
  void _maybeStartCrossfade() {
    if (!crossfadeEnabled.value || _crossfadeActive || _crossfadeHandingOver) {
      return;
    }
    if (!_queuePlayWhenReady || !audioPlayer.playing) return;
    if (_currentLoadingIndex >= 0 ||
        audioPlayer.processingState != ProcessingState.ready) {
      return;
    }
    if (sleepTimerExpired || sleepTimerEndOfSong) return;
    if (repeatNotifier.value == AudioServiceRepeatMode.one) return;
    if (!_hasCurrentQueueIndex || _queueList.length < 2) return;

    var targetIndex = _currentQueueIndex + 1;
    if (targetIndex >= _queueList.length) {
      if (repeatNotifier.value != AudioServiceRepeatMode.all) return;
      targetIndex = 0;
    }
    if (targetIndex == _currentQueueIndex) return;

    final duration = audioPlayer.duration;
    if (duration == null || duration == Duration.zero) return;
    final crossfadeDur = Duration(
      seconds: crossfadeDurationSeconds.value.clamp(0, 12),
    );
    if (crossfadeDur <= Duration.zero) return;
    final speed = audioPlayer.speed > 0 ? audioPlayer.speed : 1.0;
    final remaining = Duration(
      milliseconds: ((duration - audioPlayer.position).inMilliseconds / speed)
          .round(),
    );
    // Too late to resolve + overlap cleanly: let completion advance.
    if (remaining > crossfadeDur ||
        remaining <= const Duration(milliseconds: 750)) {
      return;
    }

    // Exactly one attempt per song instance, success or failure.
    final attemptKey =
        '$_songTransitionCounter:$_currentQueueIndex:'
        '${_queueList[_currentQueueIndex]['ytid']}->$targetIndex';
    if (_crossfadeAttemptKey == attemptKey) return;
    _crossfadeAttemptKey = attemptKey;
    unawaited(_startCrossfadeTo(targetIndex));
  }

  Future<void> _startCrossfadeTo(int nextIndex) async {
    if (_crossfadeActive ||
        nextIndex < 0 ||
        nextIndex >= _queueList.length) {
      return;
    }
    final generation = ++_crossfadeGeneration;
    _crossfadeActive = true;
    _crossfadeFromIndex = _currentQueueIndex;
    _crossfadeTargetIndex = nextIndex;
    final fromIndex = _currentQueueIndex;
    final fromYtid = _hasCurrentQueueIndex
        ? _queueList[fromIndex]['ytid']?.toString()
        : null;
    final fromTransition = _songTransitionCounter;
    // If the main song already completed while resolving (its
    // completion was suppressed for the crossfade), a failed
    // crossfade must hand the transition back to completion
    // handling instead of leaving playback stuck at the end.
    Future<void> failCrossfade() async {
      await _cancelCrossfade(generation: generation);
      if (audioPlayer.processingState == ProcessingState.completed &&
          _queuePlayWhenReady &&
          !sleepTimerExpired &&
          _currentLoadingIndex == -1 &&
          _currentQueueIndex == fromIndex &&
          fromTransition == _songTransitionCounter &&
          fromIndex >= 0 &&
          fromIndex < _queueList.length &&
          _queueList[fromIndex]['ytid']?.toString() == fromYtid) {
        await _handleSongCompletion();
      }
    }
    _crossfadeBaseVolume = audioPlayer.volume;
    _crossfadeProgress = 0;
    try {
      final nextSong = _queueList[nextIndex];
      final ytid = nextSong['ytid']?.toString();
      if (ytid == null || ytid.isEmpty) {
        await failCrossfade();
        return;
      }

      // No interruption/session handling on the throwaway player: it
      // must never pause or duck the main player.
      final player = AudioPlayer(
        handleInterruptions: false,
        handleAudioSessionActivation: false,
      );
      _crossfadePlayer = player;
      await player.setVolume(0);
      // Same speed as the main player, or the overlap position
      // drifts away from where the main player later takes over.
      try {
        await player.setSpeed(audioPlayer.speed);
      } catch (_) {}
      if (!_isCrossfadeCurrent(generation, player)) return;

      final playback = await _resolvePlaybackSource(cloneMap(nextSong));
      if (!_isCrossfadeCurrent(generation, player)) return;
      if (playback == null) {
        await failCrossfade();
        return;
      }

      final source = await buildAudioSource(
        nextSong,
        playback.songUrl,
        playback.isOffline,
        headers: playback.headers,
      );
      if (!_isCrossfadeCurrent(generation, player)) return;
      if (source == null) {
        await failCrossfade();
        return;
      }

      await player
          .setAudioSource(source)
          .timeout(const Duration(seconds: 15));
      if (!_isCrossfadeCurrent(generation, player)) return;

      // Intent may have changed while resolving (pause/skip/stop/seek
      // also cancel via the generation, this covers repeat changes
      // and queue edits that kept the generation).
      if (!_queuePlayWhenReady ||
          repeatNotifier.value == AudioServiceRepeatMode.one ||
          _currentQueueIndex != _crossfadeFromIndex ||
          nextIndex >= _queueList.length ||
          _queueList[nextIndex]['ytid']?.toString() != ytid) {
        await failCrossfade();
        return;
      }

      unawaited(
        player.play().catchError((Object e, StackTrace stackTrace) {
          logger.log(
            'Crossfade player failed to start',
            error: e,
            stackTrace: stackTrace,
          );
          unawaited(failCrossfade());
        }),
      );
      _runCrossfade(player, nextIndex, generation);
    } catch (e, stackTrace) {
      logger.log('Error starting crossfade', error: e, stackTrace: stackTrace);
      await failCrossfade();
    }
  }

  void _runCrossfade(AudioPlayer nextPlayer, int nextIndex, int generation) {
    final configured = Duration(
      seconds: crossfadeDurationSeconds.value.clamp(0, 12),
    );
    final duration = audioPlayer.duration;
    final speed = audioPlayer.speed > 0 ? audioPlayer.speed : 1.0;
    final remaining = duration == null
        ? configured
        : Duration(
            milliseconds: ((duration - audioPlayer.position).inMilliseconds /
                    speed)
                .round(),
          );
    // Fade over what is actually left of the current song, so the
    // handover lands at its end instead of seconds after it.
    if (remaining <= const Duration(milliseconds: 750)) {
      // Main song already ended while resolving: hand over now
      // instead of fading silence for the full configured duration.
      unawaited(_finishCrossfade(nextPlayer, nextIndex, generation));
      return;
    }
    final fadeDuration = remaining < configured ? remaining : configured;
    if (fadeDuration <= const Duration(milliseconds: 750)) {
      unawaited(_finishCrossfade(nextPlayer, nextIndex, generation));
      return;
    }
    final startedAt = DateTime.now();
    _crossfadeTimer?.cancel();
    _crossfadeTimer = Timer.periodic(const Duration(milliseconds: 100), (
      timer,
    ) async {
      if (!_isCrossfadeCurrent(generation, nextPlayer)) {
        timer.cancel();
        return;
      }
      final elapsed = DateTime.now().difference(startedAt);
      var t = elapsed.inMilliseconds / fadeDuration.inMilliseconds;
      if (t > 1) t = 1;
      _crossfadeProgress = t;
      try {
        await audioPlayer.setVolume(
          (_crossfadeBaseVolume * (1 - t)).clamp(0.0, 1.0),
        );
        if (!_isCrossfadeCurrent(generation, nextPlayer)) return;
        await nextPlayer.setVolume(
          (_crossfadeBaseVolume * t).clamp(0.0, 1.0),
        );
      } catch (_) {}
      if (!_isCrossfadeCurrent(generation, nextPlayer)) return;
      if (t >= 1 ||
          nextPlayer.processingState == ProcessingState.completed) {
        timer.cancel();
        await _finishCrossfade(nextPlayer, nextIndex, generation);
      }
    });
  }

  /// Hands playback back to the main player at the position the
  /// crossfade player reached, then disposes only the crossfade
  /// player. The main player is never stopped for disposal and never
  /// disposed.
  Future<void> _finishCrossfade(
    AudioPlayer nextPlayer,
    int nextIndex,
    int generation,
  ) async {
    if (!_isCrossfadeCurrent(generation, nextPlayer)) return;
    _crossfadeTimer?.cancel();
    _crossfadeTimer = null;
    if (nextIndex < 0 ||
        nextIndex >= _queueList.length ||
        nextIndex != _crossfadeTargetIndex ||
        repeatNotifier.value == AudioServiceRepeatMode.one) {
      await _cancelCrossfade(generation: generation);
      return;
    }

    // Completion was suppressed for this transition, so record the
    // finished song in history here (exactly once, at handover).
    if (_crossfadeFromIndex >= 0 &&
        _crossfadeFromIndex < _queueList.length) {
      _addToHistory(_queueList[_crossfadeFromIndex]);
    }
    final handoverPosition = nextPlayer.position;
    final targetYtid = _queueList[nextIndex]['ytid']?.toString();
    final queueGeneration = _queueGeneration;
    final transition = _songTransitionCounter;

    // Claim the handover. From here, _cancelCrossfade (skip/stop/seek)
    // bumps the generation and aborts us after the awaits below;
    // pause only flips the intent and the next song loads paused.
    _crossfadeGeneration++;
    final handoverGeneration = _crossfadeGeneration;
    _crossfadeActive = false;
    _crossfadeHandingOver = true;
    _handoverSwapped = false;
    _crossfadePlayer = null;
    _crossfadeFromIndex = -1;
    _crossfadeTargetIndex = -1;
    _crossfadeProgress = 0;

    try {
      // Overlap-Player NICHT pausieren. Er spielt mit voller
      // Lautstärke weiter, während der Haupt-Player den Song
      // stumm lädt/seekt; erst der synchrone Swap in
      // _alignHandoverAndSwap stoppt ihn, exakt wenn beide
      // Positionen übereinstimmen. Vorher: Pause -> Laden ->
      // ~0.5 s Stille, danach Volume-Überblendung mit dem
      // Haupt-Player hinter dem Overlap -> kurze Wiederholung.
      _handoverLivePlayer = nextPlayer;
      if (!_queuePlayWhenReady) {
        try {
          await nextPlayer.pause();
        } catch (_) {}
      } else {
        try {
          await nextPlayer.setVolume(_crossfadeBaseVolume.clamp(0.0, 1.0));
        } catch (_) {}
      }
      // Haupt-Player stumm laden (alter Song-Tail). Er bleibt
      // stumm, bis er die Overlap-Position eingeholt hat.
      try {
        await audioPlayer.setVolume(0);
      } catch (_) {}

      final superseded =
          handoverGeneration != _crossfadeGeneration ||
          queueGeneration != _queueGeneration ||
          transition != _songTransitionCounter ||
          nextIndex >= _queueList.length ||
          _queueList[nextIndex]['ytid']?.toString() != targetYtid;
      if (superseded) return;

      if (handoverPosition > Duration.zero &&
          targetYtid != null &&
          targetYtid.isNotEmpty) {
        _pendingHandoverPosition = handoverPosition;
        _pendingHandoverYtid = targetYtid;
      } else {
        _pendingHandoverPosition = null;
        _pendingHandoverYtid = null;
      }
      _handoverOwnCancelPending = true;
      await _playFromQueue(nextIndex, playWhenReady: _queuePlayWhenReady);
      _handoverOwnCancelPending = false;
      await _alignHandoverAndSwap(
        nextPlayer,
        nextIndex,
        targetYtid,
        transition,
        queueGeneration,
        handoverGeneration,
      );
    } finally {
      _crossfadeHandingOver = false;
      if (identical(_handoverLivePlayer, nextPlayer)) {
        _handoverLivePlayer = null;
      }
      // Safety net for every non-swap exit (superseded, load error,
      // paused): the main player was muted for the load and nothing
      // else unmutes it. _crossfadeBaseVolume tracks user volume
      // changes during the handover (see setVolume).
      if (!_handoverSwapped) {
        unawaited(
          audioPlayer
              .setVolume(_crossfadeBaseVolume.clamp(0.0, 1.0))
              .catchError((Object _) {}),
        );
      }
      final userSpeed = _handoverUserSpeed;
      _handoverUserSpeed = null;
      if (userSpeed != null) {
        unawaited(
          audioPlayer.setSpeed(userSpeed).catchError((Object _) {}),
        );
      }
      try {
        await nextPlayer.stop();
      } catch (_) {}
      try {
        await nextPlayer.dispose();
      } catch (_) {}
      // A very short next song can complete while its completion is
      // suppressed for the handover; hand it back exactly once.
      if (audioPlayer.processingState == ProcessingState.completed &&
          _queuePlayWhenReady &&
          !sleepTimerExpired &&
          _currentLoadingIndex == -1 &&
          _currentQueueIndex == nextIndex &&
          _songTransitionCounter == transition + 1 &&
          queueGeneration == _queueGeneration) {
        await _handleSongCompletion();
      }
    }
  }

  /// Aligns the muted main player with the still-audible overlap
  /// player and swaps over synchronously once both positions match.
  ///
  /// The main player always starts BEHIND the overlap player: it
  /// seeks to the overlap position sampled before the seek, and the
  /// overlap keeps playing during seek + play start. Unmuting it
  /// there (the old volume crossfade) replayed the last fraction of
  /// a second. Instead the main player stays muted and catches up
  /// at boosted speed while only the overlap is audible; the swap
  /// happens in one synchronous block (main volume up, user speed
  /// restored, overlap stopped) at the exact crossing point, so no
  /// already-heard audio is ever repeated and nothing is skipped
  /// beyond a few milliseconds of poll granularity.
  Future<void> _alignHandoverAndSwap(
    AudioPlayer nextPlayer,
    int nextIndex,
    String? targetYtid,
    int transition,
    int queueGeneration,
    int handoverGeneration,
  ) async {
    bool superseded() =>
        // _playFromQueue's own _cancelCrossfade bumped the
        // generation exactly once; any further bump is a user
        // skip/stop/seek superseding this handover.
        _crossfadeGeneration != handoverGeneration + 1 ||
        queueGeneration != _queueGeneration ||
        // _playFromQueue bumped the counter exactly once for this load.
        _songTransitionCounter != transition + 1 ||
        nextIndex < 0 ||
        nextIndex >= _queueList.length ||
        _queueList[nextIndex]['ytid']?.toString() != targetYtid;

    if (!_queuePlayWhenReady) {
      await _freezeHandoverPaused(nextPlayer, superseded);
      return;
    }
    if (superseded() || !audioPlayer.playing) {
      // Load failed or a newer transition owns the main player; the
      // finally in _finishCrossfade restores volume/speed and stops
      // the overlap player.
      return;
    }

    // Wait until the main player actually advances (buffering after
    // the seek). The overlap stays audible meanwhile, so this wait
    // is inaudible; only give up when it ends or stalls for good.
    final readyDeadline = DateTime.now().add(const Duration(seconds: 15));
    while (audioPlayer.processingState != ProcessingState.ready &&
        audioPlayer.processingState != ProcessingState.completed &&
        nextPlayer.processingState != ProcessingState.completed &&
        _queuePlayWhenReady &&
        !superseded() &&
        DateTime.now().isBefore(readyDeadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    if (!_queuePlayWhenReady) {
      await _freezeHandoverPaused(nextPlayer, superseded);
      return;
    }
    if (superseded() ||
        !audioPlayer.playing ||
        audioPlayer.processingState == ProcessingState.completed ||
        nextPlayer.processingState == ProcessingState.completed) {
      return;
    }

    var lag = nextPlayer.position - audioPlayer.position;
    if (lag > Duration.zero) {
      // Catch up muted at user speed + 1x: a lag of L closes in
      // about L seconds while only the overlap player is heard.
      _handoverUserSpeed = audioPlayer.speed;
      var catchUpSpeed = _handoverUserSpeed! + 1.0;
      try {
        await audioPlayer.setSpeed(catchUpSpeed);
      } catch (_) {}
      final catchUpDeadline = DateTime.now().add(
        lag + const Duration(milliseconds: 1500),
      );
      while (lag > Duration.zero &&
          _queuePlayWhenReady &&
          !superseded() &&
          audioPlayer.playing &&
          audioPlayer.processingState != ProcessingState.completed &&
          nextPlayer.processingState != ProcessingState.completed &&
          DateTime.now().isBefore(catchUpDeadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 8));
        // User changed speed mid-catch-up: setSpeed updated the
        // stored user speed and the overlap player, so re-derive
        // the boosted speed from it.
        final desiredCatchUp =
            ((_handoverUserSpeed ?? (catchUpSpeed - 1.0)) + 1.0);
        if ((desiredCatchUp - catchUpSpeed).abs() > 0.001) {
          catchUpSpeed = desiredCatchUp;
          try {
            await audioPlayer.setSpeed(catchUpSpeed);
          } catch (_) {}
        }
        lag = nextPlayer.position - audioPlayer.position;
      }
    }

    if (!_queuePlayWhenReady) {
      await _freezeHandoverPaused(nextPlayer, superseded);
      return;
    }
    if (superseded() ||
        audioPlayer.processingState == ProcessingState.completed ||
        nextPlayer.processingState == ProcessingState.completed) {
      return;
    }
    if (lag <= Duration.zero && audioPlayer.playing) {
      _swapHandoverNow(nextPlayer);
      return;
    }

    // Fallback (catch-up timed out, e.g. buffering stall): freeze
    // the overlap at its exact heard position, seek the muted main
    // player FORWARD to it (never back), then swap. This costs a
    // short gap for the seek, but still repeats nothing.
    if (audioPlayer.audioSource == null ||
        audioPlayer.processingState == ProcessingState.idle) {
      return;
    }
    try {
      await nextPlayer.pause();
    } catch (_) {}
    if (superseded()) return;
    if (!superseded() && audioPlayer.position < nextPlayer.position) {
      try {
        await audioPlayer.seek(nextPlayer.position);
      } catch (_) {}
    }
    if (!_queuePlayWhenReady) {
      await _freezeHandoverPaused(nextPlayer, superseded);
      return;
    }
    if (superseded()) return;
    if (!audioPlayer.playing) {
      unawaited(audioPlayer.play().catchError((Object _) {}));
    }
    // The seek can land short (buffering): catch up muted to the
    // frozen overlap position before swapping, never unmute behind.
    var frozenLag = nextPlayer.position - audioPlayer.position;
    if (frozenLag > const Duration(milliseconds: 20)) {
      _handoverUserSpeed ??= audioPlayer.speed;
      try {
        await audioPlayer.setSpeed(_handoverUserSpeed! + 1.0);
      } catch (_) {}
      final frozenDeadline = DateTime.now().add(
        frozenLag + const Duration(milliseconds: 1500),
      );
      while (frozenLag > Duration.zero &&
          _queuePlayWhenReady &&
          !superseded() &&
          audioPlayer.playing &&
          DateTime.now().isBefore(frozenDeadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 8));
        frozenLag = nextPlayer.position - audioPlayer.position;
      }
      if (!_queuePlayWhenReady) {
        await _freezeHandoverPaused(nextPlayer, superseded);
        return;
      }
      if (superseded()) return;
    }
    _swapHandoverNow(nextPlayer);
  }

  /// Paused-intent handover: freeze the overlap, move the main
  /// player forward to the exact heard position if it is behind
  /// (never seek back), restore speed/volume. Resuming later then
  /// continues exactly where the overlap stopped.
  Future<void> _freezeHandoverPaused(
    AudioPlayer nextPlayer,
    bool Function() superseded,
  ) async {
    try {
      await nextPlayer.pause();
    } catch (_) {}
    final userSpeed = _handoverUserSpeed;
    _handoverUserSpeed = null;
    if (userSpeed != null) {
      try {
        await audioPlayer.setSpeed(userSpeed);
      } catch (_) {}
    }
    // Forward only, and retry once if the seek lands short.
    for (var attempt = 0; attempt < 2; attempt++) {
      if (superseded() || audioPlayer.position >= nextPlayer.position) {
        break;
      }
      try {
        await audioPlayer.seek(nextPlayer.position);
      } catch (_) {
        break;
      }
    }
    if (!superseded()) {
      try {
        await audioPlayer.setVolume(_crossfadeBaseVolume.clamp(0.0, 1.0));
      } catch (_) {}
      _scheduleResumeSave();
    }
  }

  /// Synchronous swap: all platform calls are initiated in the same
  /// turn, with no await between them, so the overlap stops exactly
  /// as the main player becomes audible at the same position.
  void _swapHandoverNow(AudioPlayer nextPlayer) {
    _handoverSwapped = true;
    final userSpeed = _handoverUserSpeed;
    _handoverUserSpeed = null;
    if (userSpeed != null) {
      unawaited(audioPlayer.setSpeed(userSpeed).catchError((Object _) {}));
    }
    unawaited(
      audioPlayer
          .setVolume(_crossfadeBaseVolume.clamp(0.0, 1.0))
          .catchError((Object _) {}),
    );
    unawaited(nextPlayer.setVolume(0).catchError((Object _) {}));
    unawaited(nextPlayer.stop().catchError((Object _) {}));
  }

  Map? _firstPlayableSong(Iterable songs) {
    for (final song in songs.whereType<Map>()) {
      if (songYtid(song) != null) return song;
    }
    return null;
  }

  Map? _findResumableSongByYtid(String? ytid) {
    if (ytid == null || ytid.isEmpty) return null;

    final activeSong = currentSong;
    if (activeSong?['ytid']?.toString() == ytid) return activeSong;

    for (final source in [
      _queueList,
      userRecentlyPlayed.value,
      userOfflineSongs.value,
      userLikedSongsList.value,
    ]) {
      final song = findSongByYtid(source, ytid);
      if (song != null) return song;
    }

    return null;
  }

  @override
  Map? latestResumableSong() {
    final activeSong = currentSong;
    if (activeSong != null && songYtid(activeSong) != null) return activeSong;

    final activeMediaItem = mediaItem.valueOrNull;
    final activeYtid = activeMediaItem?.extras?['ytid']?.toString();
    final activeMediaSong = _findResumableSongByYtid(activeYtid);
    if (activeMediaSong != null) return activeMediaSong;
    if (activeYtid != null &&
        activeYtid.isNotEmpty &&
        activeMediaItem != null) {
      return mediaItemToMap(activeMediaItem);
    }

    return _firstPlayableSong(userRecentlyPlayed.value) ??
        _firstPlayableSong(userOfflineSongs.value) ??
        _firstPlayableSong(userLikedSongsList.value);
  }

  @override
  Map<String, dynamic>? normaliseResumableSong(Map song) {
    final ytid = songYtid(song);
    if (ytid == null) return null;

    final normalised = cloneMap(song);
    normalised['id'] = ytid;
    normalised['ytid'] = ytid;
    normalised['highResImage'] ??=
        normalised['image'] ?? normalised['lowResImage'] ?? '';
    normalised['lowResImage'] ??= normalised['highResImage'];
    normalised['isLive'] ??= false;
    return normalised;
  }

  @override
  Future<void> playResumableSong(Map song) async {
    final normalisedSong = normaliseResumableSong(song);
    if (normalisedSong == null) return;

    await playPlaylistSong(
      playlist: {
        'title': 'Musify',
        'source': 'system-recent',
        'list': [normalisedSong],
      },
      songIndex: 0,
    );
  }

  // Android Auto / MediaBrowserService callbacks

  @override
  List<Map> get browserQueue => _queueList;

  @override
  Stream<List<MediaItem>> get browserQueueStream => queue;

  @override
  String ensureBrowserQueueEntryId(Map song) => _queueEntryIds.ensureId(song);

  @override
  void logBrowserError(
    String message, {
    Object? error,
    StackTrace? stackTrace,
  }) {
    logger.log(message, error: error, stackTrace: stackTrace);
  }

  @override
  Future<void> resumeAudio() => play();

  @override
  Future<void> playBrowserPlaylist(List<Map> songs, {required int songIndex}) =>
      addPlaylistToQueue(songs, replace: true, startIndex: songIndex);

  @override
  void publishPreparedBrowserItem(MediaItem item) {
    mediaItem.add(item);
    queue.add([item]);
    playbackState.add(
      PlaybackState(
        controls: _controls(false),
        systemActions: const {
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
        },
        androidCompactActionIndices: const [0, 1, 3],
        processingState: AudioProcessingState.ready,
        queueIndex: 0,
        updateTime: DateTime.now(),
      ),
    );
  }

  // Audio service lifecycle

  @override
  Future<void> onTaskRemoved() async {
    try {
      // App wurde geschlossen: Spielzustand fuer die Wiederaufnahme
      // behalten, damit der Song beim Oeffnen weiterlaeuft.
      _preservePlayingOnStop = true;
      await stop();
      if (isMobilePlatform) {
        final session = await AudioSession.instance;
        await session.setActive(false);
      }
    } catch (e, stackTrace) {
      logger.log('Error in onTaskRemoved', error: e, stackTrace: stackTrace);
    }
    await super.onTaskRemoved();
  }

  @override
  Future<void> play() async {
    // Waehrend des Restore nur die Spielabsicht merken, keine
    // Einzel-Queue aus dem letzten Song bauen (C7).
    if (_restoreInProgress) {
      _queuePlayWhenReady = true;
      _restoreIntentOverride = true;
      return;
    }
    _queuePlayWhenReady = true;
    // Manuelles Play bricht geplante Fehler-Wartezeiten ab und
    // versucht sofort, statt bis zum Backoff-Ablauf zu haengen.
    _cancelErrorRetryTimer();
    _resetPlaybackErrorCaps();
    try {
      // A song is already loading (or a crossfade handover is in
      // flight): only record the intent. Playing the old source now
      // would blast it briefly before the load lands; the load
      // completion honours _queuePlayWhenReady.
      if (_currentLoadingIndex >= 0 || _crossfadeHandingOver) return;
      final playerState = audioPlayer.processingState;
      if (playerState == ProcessingState.completed &&
          audioPlayer.audioSource != null &&
          _playerSourceMatchesCurrentSong()) {
        // Songende (incl. Repeat-One): von vorne auf der geladenen
        // Quelle statt komplett neu zu laden.
        try {
          await audioPlayer.seek(Duration.zero);
        } catch (e, stackTrace) {
          logger.log(
            'Seek to start failed, reloading song',
            error: e,
            stackTrace: stackTrace,
          );
          if (_hasCurrentQueueIndex) {
            await _playFromQueue(_currentQueueIndex, playWhenReady: true);
          }
          return;
        }
        if (!_queuePlayWhenReady) return;
      } else if (audioPlayer.audioSource == null ||
          playerState == ProcessingState.idle ||
          playerState == ProcessingState.completed) {
        // Keine Quelle oder Fehler-Idle (z. B. nach Netzabbruch):
        // Queue am aktuellen Index frisch laden, sonst waere play()
        // auf der toten Quelle ein No-Op.
        if (_hasCurrentQueueIndex) {
          await _playFromQueue(_currentQueueIndex, playWhenReady: true);
          return;
        }
        final recentSong = latestResumableSong();
        if (recentSong != null) {
          await playResumableSong(recentSong);
          return;
        }
      }
      unawaited(_ensureEqualizerConfigured(force: true));
      // Do NOT await play(): its future only completes when playback pauses/
      // stops/finishes (just_audio semantics), which would defer the resume
      // below until the song ended - losing the whole session.
      unawaited(
        audioPlayer.play().catchError((Object e, StackTrace stackTrace) {
          logger.log(
            'Error starting playback',
            error: e,
            stackTrace: stackTrace,
          );
          // Mid-Song-Fehler: Recovery statt nur _lastError setzen.
          _onStreamError(e);
        }),
      );
      if (audioPlayer.processingState == ProcessingState.ready) {
        _startHealthyPlaybackTimer();
        listeningStatsService.resumeListeningSession(currentSong: currentSong);
      }
      _scheduleResumeSave();
    } catch (e, stackTrace) {
      logger.log('Error in play()', error: e, stackTrace: stackTrace);
      _lastError = e.toString();
    }
  }

  @override
  Future<void> pause() async {
    // Spielabsicht immer merken, auch waehrend ein Song laedt und
    // auf Mobilgeraeten: der Ladeabschluss respektiert sie (C1).
    _queuePlayWhenReady = false;
    _interruptedWhilePlaying = false;
    // During a crossfade handover the next song simply loads paused.
    if (!_crossfadeHandingOver) {
      unawaited(_cancelCrossfade());
    } else {
      // Silence the audible overlap right away, not only once the
      // load finishes and _freezeHandoverPaused runs.
      unawaited(
        _handoverLivePlayer?.pause().catchError((Object _) {}) ??
            Future<void>.value(),
      );
    }
    _cancelHealthyPlaybackTimer();
    _cancelErrorRetryTimer();
    _bufferingWatchdogTimer?.cancel();
    _bufferingWatchdogTimer = null;
    if (_restoreInProgress) _restoreIntentOverride = false;
    try {
      listeningStatsService.recordListeningSessionProgress(
        wasPlaying: audioPlayer.playing,
      );
      unawaited(listeningStatsService.flush());
      await audioPlayer.pause();
      if (_currentLoadingIndex >= 0) {
        // Position gehoert noch zum alten Song: nach dem Laden sichern.
        _scheduleResumeSave();
      } else if (audioPlayer.audioSource != null &&
          audioPlayer.processingState != ProcessingState.idle) {
        _saveResumeState(
          wasPlayingOverride: false,
          positionOverride: audioPlayer.position,
        );
      }
    } catch (e, stackTrace) {
      logger.log('Error in pause()', error: e, stackTrace: stackTrace);
    }
  }

  Future<void> setVolume(double value) async {
    _volumeGeneration++;
    final clamped = value.clamp(0.0, 1.0);
    try {
      if (_crossfadeActive) {
        // The fade continues from the new base volume.
        _crossfadeBaseVolume = clamped;
        await audioPlayer.setVolume(
          (clamped * (1 - _crossfadeProgress)).clamp(0.0, 1.0),
        );
        final crossfadePlayer = _crossfadePlayer;
        if (crossfadePlayer != null) {
          await crossfadePlayer.setVolume(
            (clamped * _crossfadeProgress).clamp(0.0, 1.0),
          );
        }
      } else if (_crossfadeHandingOver && !_handoverSwapped) {
        // Main player is muted and still behind the overlap player:
        // unmuting it here would repeat already-heard audio. Track
        // the new volume for the swap and apply it to the audible
        // overlap player instead.
        _crossfadeBaseVolume = clamped;
        final handoverPlayer = _handoverLivePlayer;
        if (handoverPlayer != null) {
          await handoverPlayer.setVolume(clamped);
        }
      } else {
        await audioPlayer.setVolume(clamped);
      }
    } catch (e, stackTrace) {
      logger.log('Error in setVolume()', error: e, stackTrace: stackTrace);
    }
  }

  @override
  Future<void> stop() async {
    // Save-Timer zuerst canceln, sonst ueberschreibt er den hier
    // gesicherten Stand nach dem Stop mit Position 0 (C3).
    _resumeSaveTimer?.cancel();
    _resumeSaveTimer = null;
    _queuePlayWhenReady = false;
    _queueGeneration++;
    _resumeRestoreAttempted = true;
    // Zustand vor dem Stop sichern. Nur beim Schliessen der App
    // (onTaskRemoved) bleibt Auto-Play erhalten; expliziter Stop,
    // Sleep-Timer und Queue-Ende werden pausiert wiederhergestellt.
    // Idle (Doppel-Stop) oder Laden (Position vom alten Song)
    // sichern nichts und lassen den bisherigen Stand stehen.
    if (audioPlayer.processingState != ProcessingState.idle &&
        _currentLoadingIndex < 0) {
      _saveResumeState(
        wasPlayingOverride: _preservePlayingOnStop && audioPlayer.playing,
        positionOverride: audioPlayer.position,
      );
    }
    _clearPendingResume();
    if (_queueList.isEmpty) await _clearResumeState();
    _preservePlayingOnStop = false;
    _debounceTimer?.cancel();
    _preloadTimer?.cancel();
    unawaited(_cancelCrossfade());
    _cancelHealthyPlaybackTimer();
    _pendingHandoverPosition = null;
    _pendingHandoverYtid = null;
    _cancelErrorRetryTimer();
    _bufferingWatchdogTimer?.cancel();
    _bufferingWatchdogTimer = null;
    _sameSongRetryCount = 0;
    _sameSongRetryIndex = -1;
    _streamRecoveryAttempts = 0;
    _streamRecoveryIndex = -1;
    _giveUpRetryCycles = 0;
    _interruptedWhilePlaying = false;
    _completionEventPending = false;
    _equalizerDirty = true;
    _currentLoadingIndex = -1;
    _currentLoadingTransitionId = -1;
    _lastError = null;
    _consecutiveErrors = 0;
    try {
      listeningStatsService.finishListeningSession(
        countCurrentTick: true,
        wasPlaying: audioPlayer.playing,
      );
      await audioPlayer.stop();
      _resetPreloadingState();
    } catch (e, stackTrace) {
      logger.log('Error in stop()', error: e, stackTrace: stackTrace);
    }
    await super.stop();
  }

  /// Returns unplayed manually added songs after the current queue index.
  List<Map> _getUnplayedManualSongs() {
    return _queueList
        .skip(_currentQueueIndex >= 0 ? _currentQueueIndex + 1 : 0)
        .where(
          (song) =>
              song['isManuallyAdded'] == true && song['isAutoPicked'] != true,
        )
        .toList();
  }

  void _resetPreloadingState() {
    _activePreloadCount = 0;
    _preloadingYtIds.clear();
    _preloadedAt.clear();
  }

  @override
  Future<void> setSpeed(double speed) async {
    if (_handoverUserSpeed != null) {
      // Main player is muted and boosted for handover catch-up;
      // remember the user's speed for the swap instead of slowing
      // the catch-up down.
      _handoverUserSpeed = speed;
    } else {
      await audioPlayer.setSpeed(speed);
    }
    // The overlap player must run at the same speed, or the
    // handover positions drift apart.
    try {
      await _crossfadePlayer?.setSpeed(speed);
    } catch (_) {}
    try {
      await _handoverLivePlayer?.setSpeed(speed);
    } catch (_) {}
    _updatePlaybackState();
  }

  @override
  Future<void> seek(Duration position) async {
    // Explizites Seek verwirft eine ausstehende Resume-Position und
    // bricht einen laufenden Crossfade ab (Volume wird restauriert).
    _clearPendingResume();
    _pendingHandoverPosition = null;
    _pendingHandoverYtid = null;
    unawaited(_cancelCrossfade());
    // Seeking well before the crossfade window re-arms the one
    // crossfade attempt for when the song reaches its end again.
    final seekDuration = audioPlayer.duration;
    if (seekDuration != null &&
        position <
            seekDuration -
                Duration(
                  seconds: crossfadeDurationSeconds.value.clamp(0, 12) + 2,
                )) {
      _crossfadeAttemptKey = null;
    }
    try {
      listeningStatsService.recordListeningSessionProgress(
        wasPlaying: audioPlayer.playing,
      );
      final dur = audioPlayer.duration;
      final clamped = position < Duration.zero
          ? Duration.zero
          : (dur != null && position > dur ? dur : position);
      await audioPlayer.seek(clamped);
      _scheduleResumeSave();
      unawaited(listeningStatsService.flush());
    } catch (e, stackTrace) {
      logger.log('Error in seek()', error: e, stackTrace: stackTrace);
    }
  }

  @override
  Future<void> fastForward() {
    final target = audioPlayer.position + const Duration(seconds: 15);
    final trackDuration = audioPlayer.duration;
    final clamped = (trackDuration != null && target > trackDuration)
        ? trackDuration
        : target;
    return seek(clamped);
  }

  @override
  Future<void> rewind() {
    final target = audioPlayer.position - const Duration(seconds: 15);
    final clamped = target < Duration.zero ? Duration.zero : target;
    return seek(clamped);
  }

  Future<bool> _resolveOfflineAndSetPaths(Map songData) async {
    try {
      final ytid = songData['ytid']?.toString();
      if (ytid != null && ytid.isNotEmpty) {
        final offlineSong = getOfflineSongByYtid(ytid);
        if (offlineSong.isNotEmpty) {
          final audioPath = offlineSong['audioPath']?.toString();
          if (audioPath != null && audioPath.isNotEmpty) {
            final f = File(audioPath);
            if (await f.exists()) {
              songData['audioPath'] = audioPath;
              if (offlineSong['artworkPath'] != null) {
                songData['artworkPath'] = offlineSong['artworkPath'];
              }
              return true;
            }
          }
        }
      }
    } catch (e, st) {
      logger.log(
        'Error while checking offline songs',
        error: e,
        stackTrace: st,
      );
    }

    // Fallback: prefer an existing local `audioPath` on the passed song
    // object if the file exists.
    try {
      final path = songData['audioPath']?.toString();
      if (path != null && path.isNotEmpty) {
        final f = File(path);
        if (await f.exists()) return true;
      }
    } catch (_) {}

    return false;
  }

  /// Check if the given transitionId is stale (outdated by a newer request).
  bool _isStaleTransition(int? transitionId) {
    return transitionId != null && transitionId != _currentLoadingTransitionId;
  }

  Future<bool> playSong(
    Map song, {
    String? mediaId,
    int? transitionId,
    bool playWhenReady = true,
  }) async {
    // Already superseded before doing any work: touching the player
    // (pause below) would interrupt the newer song.
    if (_isStaleTransition(transitionId)) return false;
    try {
      final songData = cloneMap(song);

      if (songData['ytid'] == null || songData['ytid'].toString().isEmpty) {
        logger.log('Invalid song data: missing ytid');
        return false;
      }

      _lastError = null;
      final local = isLocalSongId(songData['ytid']);
      final localPlayback = local
          ? await _resolvePlaybackSource(songData)
          : null;
      if (_isStaleTransition(transitionId)) return false;
      if (local && localPlayback == null) {
        _lastError = 'Local audio file is unavailable';
        onLocalFileUnavailable?.call();
        return false;
      }
      if (_isStaleTransition(transitionId)) return false;
      if (audioPlayer.playing) {
        listeningStatsService.recordListeningSessionProgress(
          wasPlaying: audioPlayer.playing,
        );
        await audioPlayer.pause();
        if (_isStaleTransition(transitionId)) return false;
      }

      final playback = localPlayback ?? await _resolvePlaybackSource(songData);

      // Abort if a newer song was requested while we were fetching the stream URL.
      // This is the primary guard against the race condition where a slow streaming
      // load overrides a song the user already switched to.
      if (_isStaleTransition(transitionId)) {
        logger.log(
          'Song load superseded by newer request, aborting: ${songData['ytid']}',
        );
        return false;
      }

      if (playback == null) {
        _lastError = 'Failed to get song URL';
        return false;
      }

      _emitOptimisticLoadingState(
        song: songData,
        includeMediaItem: true,
        mediaId: mediaId,
      );

      final audioSource = await buildAudioSource(
        songData,
        playback.songUrl,
        playback.isOffline,
        headers: playback.headers,
      );

      // Check again after building the audio source (SponsorBlock fetch can also be slow).
      if (_isStaleTransition(transitionId)) {
        logger.log(
          'Song load superseded after building audio source, aborting: ${songData['ytid']}',
        );
        return false;
      }

      if (audioSource == null) {
        logger.log('Failed to build audio source for ${songData['ytid']}');
        _lastError = 'Failed to build audio source';
        return false;
      }

      return await _setAudioSourceAndPlay(
        songData,
        audioSource,
        playback.songUrl,
        playback.isOffline,
        mediaId: mediaId,
        transitionId: transitionId,
        playWhenReady: playWhenReady,
      );
    } catch (e, stackTrace) {
      logger.log('Error playing song', error: e, stackTrace: stackTrace);
      _lastError = e.toString();
      return false;
    }
  }

  Future<_PlaybackSource?> _resolvePlaybackSource(Map songData) async {
    final id = songData['ytid'];
    if (id is String && isLocalSongId(id)) {
      final file = localFileById(id);
      if (file == null) return null;
      final source = localFileSourcePath(file);
      if (source == null || !await isLocalFileAvailable(source)) return null;
      await ensureLocalFileArtwork(file);
      songData['audioPath'] = source;
      songData['hasLocalArtwork'] = file['hasLocalArtwork'];
      return _PlaybackSource(songUrl: source, isOffline: true);
    }

    final isOffline = await _resolveOfflineAndSetPaths(songData);
    if (!isOffline && offlineMode.value) {
      logger.log(
        'Offline mode enabled and no local file found for ${songData['ytid']}',
      );
      return null;
    }

    final resolved = await _getPlaybackUrl(songData, isOffline);

    if (resolved == null || resolved.url.isEmpty) {
      if (!isOffline) {
        logger.log('Failed to get song URL for ${songData['ytid']}');
        return null;
      }

      // If offline mode is enabled, do NOT fall back to online streams.
      // This prevents network requests while the user explicitly requested
      // offline-only operation.
      try {
        if (offlineMode.value) {
          logger.log(
            'Offline mode enabled and offline file missing for ${songData['ytid']}. Not falling back to online.',
          );
          return null;
        }
      } catch (_) {
        // If offlineMode isn't accessible, fail rather than fallback to online
        logger.log('Could not check offline mode, failing playback');
        return null;
      }

      logger.log(
        'Offline file missing for ${songData['ytid']}, switching to online',
      );

      final online = await _fetchStreamUrlWithTimeout(
        songData['ytid'].toString(),
        songData['isLive'] ?? false,
      );

      if (online == null || online.url.isEmpty) {
        logger.log('Failed to get song URL for ${songData['ytid']}');
        return null;
      }

      return _PlaybackSource(
        songUrl: online.url,
        isOffline: false,
        headers: online.headers,
      );
    }

    return _PlaybackSource(
      songUrl: resolved.url,
      isOffline: isOffline,
      headers: resolved.headers,
    );
  }

  /// Stream-URL mit hartem Timeout: ohne ihn kann ein Manifest-Fetch
  /// bei Netzwechsel/Doze minutenlang haengen und die Transition
  /// (inkl. _currentLoadingIndex) blockieren. Der underlying Fetch
  /// laeuft weiter und fuellt ggf. noch den Cache fuer den Retry.
  Future<ResolvedSongStream?> _fetchStreamUrlWithTimeout(
    String songId,
    bool isLive,
  ) async {
    try {
      // Deduped in common_services: a retry after this timeout joins
      // the same fetch instead of minting a second URL/client pair.
      return await fetchResolvedSongStream(songId, isLive).timeout(
        _streamUrlFetchTimeout,
      );
    } on TimeoutException {
      logger.log('Stream URL fetch timed out for $songId');
      return null;
    }
  }

  Future<ResolvedSongStream?> _getPlaybackUrl(Map song, bool isOffline) async {
    if (isOffline) {
      final offlineUrl = await _getOfflineSongUrl(song);
      if (offlineUrl == null) return null;
      return ResolvedSongStream(url: offlineUrl, headers: const {});
    }

    return _fetchStreamUrlWithTimeout(
      song['ytid'].toString(),
      song['isLive'] ?? false,
    );
  }

  Future<String?> _getOfflineSongUrl(Map song) async {
    final audioPath = song['audioPath']?.toString();
    if (audioPath == null || audioPath.isEmpty) {
      logger.log('Missing audioPath for offline song: ${song['ytid']}');
      return null;
    }

    final file = File(audioPath);
    if (await file.exists()) {
      return audioPath;
    }

    logger.log('Offline audio file not found: $audioPath');

    final offlineSong = userOfflineSongs.value.firstWhere(
      (s) => s['ytid'] == song['ytid'],
      orElse: () => <String, dynamic>{},
    );

    if (offlineSong.isNotEmpty && offlineSong['audioPath'] != null) {
      final fallbackPath = offlineSong['audioPath']?.toString();
      if (fallbackPath == null || fallbackPath.isEmpty) return null;
      final fallbackFile = File(fallbackPath);
      if (await fallbackFile.exists()) {
        song['audioPath'] = fallbackPath;
        return fallbackPath;
      }
    }

    return null;
  }

  Future<bool> _setAudioSourceAndPlay(
    Map song,
    AudioSource audioSource,
    String songUrl,
    bool isOffline, {
    String? mediaId,
    bool allowOnlineRetry = true,
    int? transitionId,
    bool playWhenReady = true,
  }) async {
    try {
      // Final staleness check before we touch the audio player.
      // If another song was requested between the URL fetch and here, abort.
      if (_isStaleTransition(transitionId)) {
        return false;
      }

      // Snapshot the pre-swap playing state now: by the time we're committed
      // to this transition (below), audioPlayer.playing reflects the new
      // source, not whatever session we're about to finish.
      final wasPlayingBeforeSwap = audioPlayer.playing;

      final loadedDuration = await audioPlayer
          .setAudioSource(audioSource)
          .timeout(_songTransitionTimeout);

      // Check once more after the async setAudioSource: a newer song
      // may already own the player. Yield WITHOUT stopping: stop()
      // here would kill the newer song that just started. If there
      // is no successor, our source stays loaded but paused, which
      // play()/stop() handle explicitly.
      if (_isStaleTransition(transitionId)) {
        return false;
      }

      // A source is loaded now, so the Android audio session exists:
      // push the persisted equalizer values onto the live effect.
      unawaited(_ensureEqualizerConfigured(force: true));

      // Wiederaufnahme: gespeicherte Position vor dem Play anspringen,
      // nur für genau den wiederhergestellten Song.
      final pendingPosition = _pendingResumePosition;
      if (pendingPosition != null) {
        if (_pendingResumeYtid == song['ytid']?.toString()) {
          var target = pendingPosition;
          final knownDuration = loadedDuration ?? audioPlayer.duration;
          if (knownDuration != null &&
              knownDuration > const Duration(seconds: 1) &&
              target >= knownDuration - const Duration(seconds: 1)) {
            target = knownDuration - const Duration(seconds: 1);
          }
          try {
            await audioPlayer.seek(target);
          } catch (e, stackTrace) {
            logger.log(
              'Error seeking to resume position',
              error: e,
              stackTrace: stackTrace,
            );
          }
        }
        _clearPendingResume();
      }

      // Crossfade handover: seek to the overlap player's fresh
      // position instead of restarting the song from zero. The
      // main player still starts behind the overlap (it keeps
      // playing during this seek + play start), so it stays muted
      // and _alignHandoverAndSwap catches up to the exact overlap
      // position before the synchronous swap. Never unmute here:
      // that replayed the already-heard tail of the overlap.
      final handoverPosition = _pendingHandoverPosition;
      if (handoverPosition != null) {
        if (_pendingHandoverYtid == song['ytid']?.toString()) {
          var target = _handoverLivePlayer?.position ?? handoverPosition;
          final knownDuration = loadedDuration ?? audioPlayer.duration;
          if (knownDuration != null &&
              knownDuration > const Duration(seconds: 1) &&
              target >= knownDuration - const Duration(seconds: 1)) {
            target = knownDuration - const Duration(seconds: 1);
          }
          try {
            await audioPlayer.seek(target);
          } catch (e, stackTrace) {
            logger.log(
              'Error seeking to crossfade handover position',
              error: e,
              stackTrace: stackTrace,
            );
          }
        }
        _pendingHandoverPosition = null;
        _pendingHandoverYtid = null;
      }

      final resolvedDuration = loadedDuration ?? audioPlayer.duration;
      if (resolvedDuration != null && _playerSourceMatchesCurrentSong()) {
        _updateCurrentMediaItemWithDuration(
          resolvedDuration,
          preserveLongerKnown: _currentPlayerSourceIsClipped(),
        );
      }

      // Finish the old session and start the new one as one atomic pair, only
      // after every abort path above is cleared. Finishing before the staleness
      // re-check let a stale transition kill a newer transition's session.
      // Do this before awaiting play() so Wrapped starts counting from the
      // first moments of the new track, not after the async handoff.
      listeningStatsService
        ..finishListeningSession(
          countCurrentTick: true,
          wasPlaying: wasPlayingBeforeSwap,
        )
        ..startListeningSession(
          song,
          duration: audioPlayer.duration,
          isPlaying:
              audioPlayer.playing &&
              audioPlayer.processingState == ProcessingState.ready,
        );
      // Pause/Play waehrend des Ladens (alle Plattformen) gewinnt
      // gegen den urspruenglichen playWhenReady-Wert (C1).
      final startPlayback = transitionId == null
          ? playWhenReady
          : _queuePlayWhenReady;
      if (startPlayback) {
        _startHealthyPlaybackTimer();
        unawaited(
          audioPlayer.play().catchError((Object e, StackTrace stackTrace) {
            logger.log(
              'Error starting playback',
              error: e,
              stackTrace: stackTrace,
            );
            _onStreamError(e);
          }),
        );
      }
      unawaited(updateRecentlyPlayed(song['ytid'], songFallback: song));

      _updatePlaybackState();

      Future.delayed(const Duration(seconds: 2), _preloadUpcomingSongs);

      return true;
    } catch (e, stackTrace) {
      if (_isStaleTransition(transitionId)) return false;
      logger.log(
        'Error setting audio source',
        error: e,
        stackTrace: stackTrace,
      );

      if (isLocalSongId(song['ytid'])) {
        _lastError = e.toString();
        if (!await isLocalFileAvailable(songUrl) &&
            !_isStaleTransition(transitionId)) {
          onLocalFileUnavailable?.call();
        }
        return false;
      }

      if (isOffline) {
        // If offline mode is explicitly enabled, do not attempt any online
        // fallback — respect the user's offline-only preference.
        try {
          if (offlineMode.value) {
            return false;
          }
        } catch (_) {
          // If offlineMode isn't accessible, fallthrough to attempt fallback.
        }

        return _attemptOfflineFallback(
          song,
          mediaId: mediaId,
          transitionId: transitionId,
          playWhenReady: playWhenReady,
        );
      }

      if (allowOnlineRetry) {
        if (offlineMode.value) {
          _lastError = e.toString();
          return false;
        }
        return _retryPlayWithFreshUrl(
          song,
          mediaId: mediaId,
          transitionId: transitionId,
          playWhenReady: playWhenReady,
          invalidateCache: true,
        );
      }

      _lastError = e.toString();
      return false;
    }
  }

  Future<bool> _retryPlayWithFreshUrl(
    Map song, {
    String? mediaId,
    int? transitionId,
    bool playWhenReady = true,
    bool invalidateCache = false,
  }) async {
    final songId = song['ytid']?.toString();
    if (songId == null || songId.isEmpty) return false;

    if (invalidateCache) {
      await invalidateSongStreamCache(songId);
      rotateStreamClients();
    }
    if (_isStaleTransition(transitionId)) return false;

    final fresh = await _fetchStreamUrlWithTimeout(
      songId,
      song['isLive'] ?? false,
    );
    if (fresh == null || fresh.url.isEmpty) return false;
    if (_isStaleTransition(transitionId)) return false;

    final freshSource = await buildAudioSource(
      song,
      fresh.url,
      false,
      headers: fresh.headers,
    );
    if (freshSource == null) return false;
    if (_isStaleTransition(transitionId)) return false;

    return _setAudioSourceAndPlay(
      song,
      freshSource,
      fresh.url,
      false,
      mediaId: mediaId,
      allowOnlineRetry: false,
      transitionId: transitionId,
      playWhenReady: playWhenReady,
    );
  }

  Future<bool> _attemptOfflineFallback(
    Map song, {
    String? mediaId,
    int? transitionId,
    bool playWhenReady = true,
  }) async {
    if (offlineMode.value) return false;
    return _retryPlayWithFreshUrl(
      song,
      mediaId: mediaId,
      transitionId: transitionId,
      playWhenReady: playWhenReady,
    );
  }

  Future<void> playNext(Map song) async {
    await addToQueue(song, playNext: true);
  }

  Future<void> playPlaylistSong({
    Map<dynamic, dynamic>? playlist,
    required int songIndex,
    bool? shuffle,
  }) async {
    try {
      if (playlist != null && playlist['list'] != null) {
        await addPlaylistToQueue(
          List<Map>.from(playlist['list']),
          replace: true,
          startIndex: songIndex,
          shuffle: shuffle,
          sourcePlaylistId: playlist['ytid']?.toString(),
        );
      }
    } catch (e, stackTrace) {
      logger.log('Error playing playlist', error: e, stackTrace: stackTrace);
    }
  }

  Future<AudioSource?> buildAudioSource(
    Map song,
    String songUrl,
    bool isOffline, {
    Map<String, String>? headers,
  }) async {
    try {
      final tag = mapToMediaItem(song);

      if (isOffline) {
        final fileSource = isLocalContentUri(songUrl)
            ? AudioSource.uri(Uri.parse(songUrl), tag: tag)
            : AudioSource.file(songUrl, tag: tag);

        if (sponsorBlockSupport.value && !isLocalSongId(song['ytid'])) {
          return _applyOfflineSponsorBlock(fileSource, song['ytid']) ??
              fileSource;
        }

        return fileSource;
      }

      final uri = Uri.parse(songUrl);
      final needsClientHeaders =
          song['isLive'] != true && uri.host.endsWith('googlevideo.com');
      final audioSource = AudioSource.uri(
        uri,
        // Header snapshot resolved with this exact URL; the by-id
        // lookup is only a fallback for callers without a snapshot.
        headers: needsClientHeaders
            ? (headers ?? streamPlaybackHeaders(song['ytid']?.toString()))
            : null,
        tag: tag,
      );

      if (!sponsorBlockSupport.value) {
        return audioSource;
      }

      final spbAudioSource = await checkIfSponsorBlockIsAvailable(
        audioSource,
        song['ytid'],
      );
      return spbAudioSource ?? audioSource;
    } catch (e, stackTrace) {
      logger.log(
        'Error building audio source',
        error: e,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  AudioSource? _applyOfflineSponsorBlock(
    UriAudioSource audioSource,
    String songId,
  ) {
    final segments = getCachedSponsorBlockSegments(songId);
    if (segments != null) {
      return segments.isEmpty
          ? null
          : _buildSkippedAudioSource(audioSource, segments);
    }
    // Nothing stored yet, e.g. a song downloaded before this existed: look it
    // up now so the next playback of it skips offline too.
    if (!offlineMode.value) unawaited(cacheSponsorBlockSegments(songId));
    return null;
  }

  Future<AudioSource?> checkIfSponsorBlockIsAvailable(
    UriAudioSource audioSource,
    String songId,
  ) async {
    try {
      final segments = await getSkipSegments(songId).timeout(
        const Duration(seconds: 5),
        onTimeout: () => <Map<String, int>>[],
      );
      if (segments.isEmpty) return null;
      return _buildSkippedAudioSource(audioSource, segments);
    } catch (e, stackTrace) {
      logger.log(
        'Error checking sponsor block',
        error: e,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  static AudioSource? _buildSkippedAudioSource(
    UriAudioSource source,
    List<Map<String, int>> segments,
  ) {
    segments.sort((a, b) => (a['start'] ?? 0).compareTo(b['start'] ?? 0));
    final children = <AudioSource>[];
    var lastEnd = 0;
    for (final segment in segments) {
      final start = segment['start'] ?? 0;
      final end = segment['end'] ?? 0;
      if (start > lastEnd) {
        children.add(
          ClippingAudioSource(
            child: source,
            start: Duration(seconds: lastEnd),
            end: Duration(seconds: start),
            tag: source.tag,
          ),
        );
      }
      if (end > lastEnd) lastEnd = end;
    }
    children.add(
      ClippingAudioSource(
        child: source,
        start: Duration(seconds: lastEnd),
        tag: source.tag,
      ),
    );
    if (children.length == 1) return children.first;
    // ignore: deprecated_member_use
    return ConcatenatingAudioSource(children: children);
  }

  Future<void> skipToSong(int newIndex) async {
    _clearPendingResume();
    try {
      if (newIndex < 0 || newIndex >= _queueList.length) {
        logger.log('Invalid song index: $newIndex');
        return;
      }
      await _playFromQueue(newIndex);
    } catch (e, stackTrace) {
      logger.log('Error skipping to song', error: e, stackTrace: stackTrace);
    }
  }

  @override
  Future<void> skipToQueueItem(int index) => skipToSong(index);

  @override
  Future<void> skipToNext({
    bool playWhenReady = true,
    bool fromCompletion = false,
  }) async {
    _clearPendingResume();
    await _skipToNextFrom(
      _currentQueueIndex,
      playWhenReady: playWhenReady,
      fromCompletion: fromCompletion,
    );
  }

  Future<void> _skipToNextFrom(
    int index, {
    bool playWhenReady = true,
    bool isErrorRetry = false,
    bool fromCompletion = false,
  }) async {
    try {
      if (index < _queueList.length - 1) {
        await _playFromQueue(
          index + 1,
          playWhenReady: playWhenReady,
          isErrorRetry: isErrorRetry,
          fromCompletion: fromCompletion,
        );
      } else if (repeatNotifier.value == AudioServiceRepeatMode.all &&
          _queueList.isNotEmpty) {
        await _playFromQueue(
          0,
          playWhenReady: playWhenReady,
          isErrorRetry: isErrorRetry,
          fromCompletion: fromCompletion,
        );
      } else if (playNextSongAutomatically.value &&
          !offlineMode.value &&
          repeatNotifier.value == AudioServiceRepeatMode.none &&
          _currentLoadingIndex == -1) {
        // At end of queue with auto-play enabled: fetch urgently
        // (bounded retries). Record the intent so a manual skip at
        // the completed end also continues playback.
        _queuePlayWhenReady = playWhenReady;
        unawaited(
          _backgroundAddSongsToQueue(
            urgent: true,
            isErrorRetry: isErrorRetry,
          ),
        );
      } else {
        if (audioPlayer.processingState != ProcessingState.completed) {
          await stop();
        } else {
          // Queue-Ende im Completed-Zustand ebenfalls sichern (C4).
          _saveResumeState(
            wasPlayingOverride: false,
            positionOverride: Duration.zero,
          );
        }
      }

      _cleanupOldPreloadedSongs();
    } catch (e, stackTrace) {
      logger.log(
        'Error skipping to next song',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  @override
  Future<void> skipToPrevious({bool playWhenReady = true}) async {
    _clearPendingResume();
    try {
      if (_currentQueueIndex > 0) {
        await _playFromQueue(
          _currentQueueIndex - 1,
          playWhenReady: playWhenReady,
        );
      } else if (_historyList.isNotEmpty) {
        final lastSong = cloneMap(_historyList.removeAt(0));
        _queueList.insert(0, lastSong);
        _currentQueueIndex = 0;
        _currentLoadingIndex = -1;
        _currentLoadingTransitionId = -1;
        _updateQueueMediaItems();
        await _playFromQueue(0, playWhenReady: playWhenReady);
      }

      _cleanupOldPreloadedSongs();
    } catch (e, stackTrace) {
      logger.log(
        'Error skipping to previous song',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> playAgain() async {
    try {
      unawaited(_cancelCrossfade());
      // Dead/idle source (stream died at the end): reload instead of
      // seeking on a source that will never play again.
      if (audioPlayer.audioSource == null ||
          audioPlayer.processingState == ProcessingState.idle ||
          !_playerSourceMatchesCurrentSong()) {
        if (_hasCurrentQueueIndex) {
          await _playFromQueue(
            _currentQueueIndex,
            playWhenReady: _queuePlayWhenReady,
          );
        }
        return;
      }
      listeningStatsService.finishListeningSession(
        countCurrentTick: true,
        wasPlaying: audioPlayer.playing,
      );
      await audioPlayer.seek(Duration.zero);
      final song = currentSong;
      if (song != null) {
        listeningStatsService.startListeningSession(
          song,
          duration: audioPlayer.duration,
          isPlaying: _queuePlayWhenReady,
        );
        unawaited(updateRecentlyPlayed(song['ytid'], songFallback: song));
      }
      // seek() alone does not resume after ProcessingState.completed:
      // without play() repeat-one silently stops at the song end.
      if (_queuePlayWhenReady) {
        unawaited(
          audioPlayer.play().catchError((Object e, StackTrace stackTrace) {
            logger.log(
              'Error restarting song for repeat-one',
              error: e,
              stackTrace: stackTrace,
            );
            _onStreamError(e);
          }),
        );
      }
      _scheduleResumeSave();
    } catch (e, stackTrace) {
      logger.log('Error playing again', error: e, stackTrace: stackTrace);
      _onStreamError(e);
    }
  }

  void _enableShuffle(
    List<Map> unplayedManualSongs,
    Set<String> manualSongIds,
  ) {
    _originalQueueList
      ..clear()
      ..addAll(cloneMaps(_queueList));
    _rebuildOriginalQueueEntryIndex();

    _shuffleQueueList(unplayedManualSongs, manualSongIds);
  }

  /// Shuffles the whole queue, keeping the current song first and any
  /// unplayed manually added songs right after it.
  void _shuffleQueueList(
    List<Map> unplayedManualSongs,
    Set<String> manualSongIds,
  ) {
    unawaited(_cancelCrossfade());
    _cancelErrorRetryTimer();
    final currentSong = _queueList[_currentQueueIndex];
    final shuffledQueue = shuffleQueueOrder(
      songs: _queueList,
      currentSong: currentSong,
      unplayedManualSongs: unplayedManualSongs,
      manualSongIds: manualSongIds,
      queueEntryIds: _queueEntryIds,
    );
    _queueList
      ..clear()
      ..addAll(shuffledQueue.songs);
    _currentQueueIndex = shuffledQueue.currentIndex;
    _updateQueueMediaItems();
  }

  void _disableShuffle(
    List<Map> unplayedManualSongs,
    Set<String> manualSongIds,
  ) {
    if (_originalQueueList.isEmpty ||
        _currentQueueIndex < 0 ||
        _currentQueueIndex >= _queueList.length)
      return;
    unawaited(_cancelCrossfade());
    _cancelErrorRetryTimer();

    final currentSong = _queueList[_currentQueueIndex];
    final restoredQueue = restoreQueueOrder(
      originalSongs: _originalQueueList,
      currentSong: currentSong,
      unplayedManualSongs: unplayedManualSongs,
      manualSongIds: manualSongIds,
      queueEntryIds: _queueEntryIds,
    );
    _queueList
      ..clear()
      ..addAll(restoredQueue.songs);
    _currentQueueIndex = restoredQueue.currentIndex;

    _originalQueueList.clear();
    _originalQueueEntriesById.clear();
    _updateQueueMediaItems();
  }

  /// Reshuffles the queue on every call. Leaves the saved original order
  /// untouched so turning shuffle mode off still restores it.
  Future<void> shuffleQueue() async {
    try {
      if (_queueList.length < 2 ||
          _currentQueueIndex < 0 ||
          _currentQueueIndex >= _queueList.length) {
        return;
      }

      _hydrateQueueEntryIds();
      final unplayedManualSongs = _getUnplayedManualSongs();
      final manualSongIds = unplayedManualSongs
          .map(_queueEntryIds.ensureId)
          .toSet();
      _shuffleQueueList(unplayedManualSongs, manualSongIds);

      _cleanupOldPreloadedSongs();
      _preloadUpcomingSongs();
      _updatePlaybackState(force: true);
    } catch (e, stackTrace) {
      logger.log('Error shuffling queue', error: e, stackTrace: stackTrace);
    }
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    try {
      final shuffleEnabled = shuffleMode != AudioServiceShuffleMode.none;
      final wasShuffled = shuffleNotifier.value;

      shuffleNotifier.value = shuffleEnabled;
      unawaited(Hive.box('settings').put('shuffleEnabled', shuffleEnabled));
      await audioPlayer.setShuffleModeEnabled(shuffleEnabled);
      _scheduleResumeSave();

      if (_queueList.isEmpty) return;

      // Can't shuffle if current queue index is invalid
      if (!_hasCurrentQueueIndex) return;

      if (shuffleEnabled != wasShuffled) {
        _hydrateQueueEntryIds();
        final (unplayedManualSongs, manualSongIds) = _getManualSongData();

        if (shuffleEnabled) {
          _enableShuffle(unplayedManualSongs, manualSongIds);
        } else {
          _disableShuffle(unplayedManualSongs, manualSongIds);
        }
      }
    } catch (e, stackTrace) {
      logger.log(
        'Error setting shuffle mode',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  (List<Map>, Set<String>) _getManualSongData() {
    final unplayedManualSongs = _getUnplayedManualSongs();
    final manualSongIds = unplayedManualSongs
        .map(_queueEntryIds.ensureId)
        .toSet();
    return (unplayedManualSongs, manualSongIds);
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    try {
      if (repeatMode != repeatNotifier.value) {
        unawaited(_cancelCrossfade());
      }
      repeatNotifier.value = repeatMode;
      unawaited(Hive.box('settings').put('repeatMode', repeatMode.index));

      // Always set loop mode to off - we handle all repeating through _handleSongCompletion
      // This ensures ProcessingState.completed is always fired for proper song transitions
      await audioPlayer.setLoopMode(LoopMode.off);
    } catch (e, stackTrace) {
      logger.log('Error setting repeat mode', error: e, stackTrace: stackTrace);
    }
  }

  Future<void> setSleepTimer(Duration duration) async {
    try {
      _sleepTimer?.cancel();
      sleepTimerExpired = false;
      sleepTimerNotifier.value = duration;

      _sleepTimer = Timer(duration, () async {
        sleepTimerExpired = true;
        await stop();
        sleepTimerNotifier.value = null;
      });
    } catch (e, stackTrace) {
      logger.log('Error setting sleep timer', error: e, stackTrace: stackTrace);
    }
  }

  void cancelSleepTimer() {
    try {
      _sleepTimer?.cancel();
      _sleepTimer = null;
      sleepTimerExpired = false;
      sleepTimerEndOfSong = false;
      sleepTimerNotifier.value = Duration.zero;
    } catch (e, stackTrace) {
      logger.log(
        'Error canceling sleep timer',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> setSleepTimerEndOfSong() async {
    try {
      unawaited(_cancelCrossfade());
      _sleepTimer?.cancel();
      sleepTimerExpired = false;
      sleepTimerEndOfSong = true;
      sleepTimerNotifier.value = const Duration(milliseconds: -1);
    } catch (e, stackTrace) {
      logger.log(
        'Error setting sleep timer end of song',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  @override
  Future<void> customAction(String name, [Map<String, dynamic>? extras]) async {
    try {
      switch (name) {
        case 'clearQueue':
          clearQueue();
          break;
        case 'addToQueue':
          if (extras?['song'] != null) {
            await addToQueue(
              extras!['song'] as Map,
              playNext: extras['playNext'] ?? false,
            );
          }
          break;
        case 'removeFromQueue':
          if (extras?['index'] != null) {
            await removeFromQueue(extras!['index'] as int);
          }
          break;
        case 'reorderQueue':
          if (extras?['oldIndex'] != null && extras?['newIndex'] != null) {
            await reorderQueue(
              extras!['oldIndex'] as int,
              extras['newIndex'] as int,
            );
          }
          break;
        default:
          await super.customAction(name, extras);
      }
    } catch (e, stackTrace) {
      logger.log(
        'Error in customAction: $name',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }
}

class _PlaybackSource {
  const _PlaybackSource({
    required this.songUrl,
    required this.isOffline,
    this.headers,
  });

  final String songUrl;
  final bool isOffline;
  final Map<String, String>? headers;
}
