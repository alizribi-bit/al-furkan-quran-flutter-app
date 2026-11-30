import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

enum GoldenLoopPhase {
  idle,
  phaseAMastery,       // Phase A: Individual Verse Mastery (آية بآية)
  phaseBChainLink,     // Phase B: Cumulative Chain Linking (الربط التراكمي)
  phaseCConsolidation, // Phase C: Full Block Consolidation (تثبيت المقطع مجمعاً)
  phaseDActiveTest,    // Phase D: Silent Active Recall Test (التسميع الذاتي)
}

enum HifzRepetitionMode {
  goldenLoop,    // The complete 4-phase pedagogical loop (A + B + C + D)
  combinedBlock, // Continuous repetition of the full block
  verseByVerse,  // Simple repeat per verse
  simpleReading, // Normal sequential Surah/range playback from start to end (1x, no silence)
}

/// Repetition configuration for Zen Hifz memorization / reading session
class HifzVerseConfig {
  final int surah;
  final int startAyah;
  final int endAyah;
  final HifzRepetitionMode repetitionMode;
  final int blockRepeatCount;   // M: loops for combined block consolidation
  final int singleRepeatCount;  // N: repeats per individual verse
  final int linkGroupRepeat;    // L: repeats for chain linking steps
  final int pauseDelaySeconds;  // X: silence duration for user to recite from memory
  final double playbackSpeed;   // 0.75, 1.0, 1.25, 1.5, 1.75, 2.0
  final String reciterCdnPattern;
  final String fallbackCdnPattern;
  final String audioMode;       // 'ayah_direct', 'ayah_timed', 'surah_stream'
  final int? mp3QuranReadId;

  HifzVerseConfig({
    required this.surah,
    required this.startAyah,
    required this.endAyah,
    this.repetitionMode = HifzRepetitionMode.goldenLoop,
    this.blockRepeatCount = 4,
    this.singleRepeatCount = 5,
    this.linkGroupRepeat = 2,
    this.pauseDelaySeconds = 4,
    this.playbackSpeed = 1.0,
    this.reciterCdnPattern =
        'https://everyayah.com/data/Yaser_Salamah_128kbps/{surah:03d}{ayah:03d}.mp3',
    this.fallbackCdnPattern =
        'https://everyayah.com/data/Alafasy_128kbps/{surah:03d}{ayah:03d}.mp3',
    this.audioMode = 'ayah_direct',
    this.mp3QuranReadId,
  });
}

enum HifzPlaybackStatus {
  idle,
  preparing,
  playing,
  paused,
  delaying,
  testing, // Phase D active testing mode
  completed,
  error,
}

class HifzSessionState {
  final HifzPlaybackStatus status;
  final int currentSurah;
  final int currentAyah;
  final int currentLoop;
  final int totalLoops;
  final GoldenLoopPhase phase;
  final String phaseLabel;
  final int chainStep;
  final int totalChainSteps;
  final bool isDelaying;
  final int delayRemainingSeconds;
  final String? errorMessage;

  const HifzSessionState({
    this.status = HifzPlaybackStatus.idle,
    this.currentSurah = 1,
    this.currentAyah = 1,
    this.currentLoop = 1,
    this.totalLoops = 5,
    this.phase = GoldenLoopPhase.idle,
    this.phaseLabel = '',
    this.chainStep = 1,
    this.totalChainSteps = 1,
    this.isDelaying = false,
    this.delayRemainingSeconds = 0,
    this.errorMessage,
  });

  bool get isPlaying =>
      status == HifzPlaybackStatus.playing || status == HifzPlaybackStatus.delaying;
  bool get isPaused => status == HifzPlaybackStatus.paused;
  bool get isIdle => status == HifzPlaybackStatus.idle;
  bool get isTesting => status == HifzPlaybackStatus.testing;

  HifzSessionState copyWith({
    HifzPlaybackStatus? status,
    int? currentSurah,
    int? currentAyah,
    int? currentLoop,
    int? totalLoops,
    GoldenLoopPhase? phase,
    String? phaseLabel,
    int? chainStep,
    int? totalChainSteps,
    bool? isDelaying,
    int? delayRemainingSeconds,
    String? errorMessage,
  }) {
    return HifzSessionState(
      status: status ?? this.status,
      currentSurah: currentSurah ?? this.currentSurah,
      currentAyah: currentAyah ?? this.currentAyah,
      currentLoop: currentLoop ?? this.currentLoop,
      totalLoops: totalLoops ?? this.totalLoops,
      phase: phase ?? this.phase,
      phaseLabel: phaseLabel ?? this.phaseLabel,
      chainStep: chainStep ?? this.chainStep,
      totalChainSteps: totalChainSteps ?? this.totalChainSteps,
      isDelaying: isDelaying ?? this.isDelaying,
      delayRemainingSeconds: delayRemainingSeconds ?? this.delayRemainingSeconds,
      errorMessage: errorMessage ?? this.errorMessage,
    );
  }
}

/// Lightweight step descriptor (~64 bytes each) replacing giant ConcatenatingAudioSource playlists.
class _PlaybackStep {
  final int surah;
  final int ayah;
  final int loopIndex;
  final int totalLoops;
  final bool isSilence;
  final int silenceSeconds;
  final GoldenLoopPhase phase;
  final String phaseLabel;
  final int chainStep;
  final int totalChainSteps;
  final String? url;
  final String? fallbackUrl;
  final int? startMs;
  final int? endMs;
  final bool isTimedSegment;

  const _PlaybackStep({
    required this.surah,
    required this.ayah,
    required this.loopIndex,
    required this.totalLoops,
    required this.isSilence,
    this.silenceSeconds = 0,
    required this.phase,
    required this.phaseLabel,
    this.chainStep = 1,
    this.totalChainSteps = 1,
    this.url,
    this.fallbackUrl,
    this.startMs,
    this.endMs,
    this.isTimedSegment = false,
  });
}

/// Resilient, Low-RAM Queue-Cursor AudioPlayerService for Itqan Quran.
/// - Never builds giant 2,000+ item ExoPlayer ConcatenatingAudioSource graphs.
/// - Handles 40–286 ayah runs with retry, automatic fallback CDN, and 18s stall watchdog.
/// - Supports Simple Reading (normal sequential Surah playback), Golden Loop,
///   Combined Block, Verse-by-Verse, MP3Quran v3 ayah_timed single-file seeking,
///   and full-surah streaming.
class AudioPlayerService {
  final AudioPlayer _player = AudioPlayer();
  AudioPlayer get player => _player;

  final _stateController = StreamController<HifzSessionState>.broadcast();
  Stream<HifzSessionState> get sessionStateStream => _stateController.stream;

  HifzSessionState _currentState = const HifzSessionState();
  HifzSessionState get currentState => _currentState;

  StreamSubscription<PlayerState>? _playerStateSub;
  StreamSubscription<PlaybackEvent>? _playbackEventSub;
  StreamSubscription<Duration>? _positionSub;

  Timer? _delayCountdownTimer;
  Timer? _stallWatchdogTimer;

  HifzVerseConfig? _activeConfig;
  List<_PlaybackStep> _queue = const [];
  int _cursor = 0;
  int _sessionToken = 0;
  bool _isPaused = false;
  bool _isAdvancing = false;
  bool _isRecovering = false;
  String? _loadedUrl;
  int _remainingPauseSeconds = 0;
  int _currentStepRetries = 0;
  bool _usingFallbackForStep = false;
  Duration _lastObservedPosition = Duration.zero;
  int? _activeTimedEndMs;

  static const int _maxRetriesPerStep = 2;
  static const Duration _stallTimeout = Duration(seconds: 18);

  static final Map<String, Map<int, ({int startMs, int endMs})>> _timingCache = {};

  AudioPlayerService() {
    _initListeners();
  }

  void _emitState(HifzSessionState newState) {
    _currentState = newState;
    if (!_stateController.isClosed) {
      _stateController.add(newState);
    }
  }

  void _initListeners() {
    _playerStateSub = _player.playerStateStream.listen((state) {
      if (_isPaused || _queue.isEmpty) return;
      if (state.processingState == ProcessingState.completed) {
        _cancelWatchdog();
        _onStepFinished(_sessionToken);
      }
    });

    // Catch ExoPlayer runtime playback errors (transient HTTP drops on 40+ ayah runs)
    _playbackEventSub = _player.playbackEventStream.listen(
      (_) {},
      onError: (Object e, StackTrace st) {
        if (kDebugMode) {
          print('AudioPlayerService stream error: $e');
        }
        if (!_isPaused && _queue.isNotEmpty) {
          _handleStepError(_sessionToken);
        }
      },
    );

    // Track position progress to reset stall watchdog and enforce ayah_timed endMs boundaries
    _positionSub = _player.positionStream.listen((pos) {
      if (_isPaused || _queue.isEmpty) return;
      if (pos != _lastObservedPosition && pos > Duration.zero) {
        _lastObservedPosition = pos;
        if (_currentState.status == HifzPlaybackStatus.playing) {
          _armWatchdog(_sessionToken);
        }
      }
      final endMs = _activeTimedEndMs;
      if (endMs != null && pos.inMilliseconds >= endMs - 40) {
        _activeTimedEndMs = null;
        _cancelWatchdog();
        final tok = _sessionToken;
        unawaited(_player.pause().then((_) => _onStepFinished(tok)));
      }
    });
  }

  void _stopDelayTimer() {
    _delayCountdownTimer?.cancel();
    _delayCountdownTimer = null;
  }

  void _cancelWatchdog() {
    _stallWatchdogTimer?.cancel();
    _stallWatchdogTimer = null;
  }

  void _armWatchdog(int token) {
    _cancelWatchdog();
    _stallWatchdogTimer = Timer(_stallTimeout, () {
      if (token != _sessionToken || _isPaused) return;
      if (_currentState.status == HifzPlaybackStatus.playing) {
        if (kDebugMode) {
          print('AudioPlayerService stall watchdog triggered on step $_cursor');
        }
        _handleStepError(token);
      }
    });
  }

  String _formatUrl(String pattern, int surah, int ayah) {
    final sStr = surah.toString().padLeft(3, '0');
    final aStr = ayah.toString().padLeft(3, '0');
    return pattern.replaceAll('{surah:03d}', sStr).replaceAll('{ayah:03d}', aStr);
  }

  /// Fetches and caches millisecond-level ayah timestamps from MP3Quran v3 API
  Future<Map<int, ({int startMs, int endMs})>?> _fetchAyahTimings(
    int readId,
    int surah,
  ) async {
    final key = '$readId:$surah';
    if (_timingCache.containsKey(key)) {
      return _timingCache[key];
    }
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 10);
    try {
      final uri = Uri.parse(
        'https://www.mp3quran.net/api/v3/ayat_timing?surah=$surah&read=$readId',
      );
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.userAgentHeader, 'ItqanQuran/1.0');
      final res = await req.close();
      if (res.statusCode != 200) return null;
      final body = await res.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is! List) return null;

      final map = <int, ({int startMs, int endMs})>{};
      for (final entry in decoded) {
        if (entry is! Map) continue;
        final ayahNum = int.tryParse(entry['ayah']?.toString() ?? '');
        final startMs = int.tryParse(entry['start_time']?.toString() ?? '');
        final endMs = int.tryParse(entry['end_time']?.toString() ?? '');
        if (ayahNum != null &&
            ayahNum > 0 &&
            startMs != null &&
            endMs != null &&
            endMs > startMs) {
          map[ayahNum] = (startMs: startMs, endMs: endMs);
        }
      }
      if (map.isEmpty) return null;
      if (_timingCache.length >= 6) {
        _timingCache.remove(_timingCache.keys.first);
      }
      _timingCache[key] = map;
      return map;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  _PlaybackStep _makeVerseStep({
    required HifzVerseConfig config,
    required int ayah,
    required int loopIndex,
    required int totalLoops,
    required GoldenLoopPhase phase,
    required String phaseLabel,
    int chainStep = 1,
    int totalChainSteps = 1,
    Map<int, ({int startMs, int endMs})>? timings,
  }) {
    final url = _formatUrl(config.reciterCdnPattern, config.surah, ayah);
    final fallbackUrl = _formatUrl(config.fallbackCdnPattern, config.surah, ayah);
    final seg = timings?[ayah];
    final isTimed = config.audioMode == 'ayah_timed' && seg != null;

    return _PlaybackStep(
      surah: config.surah,
      ayah: ayah,
      loopIndex: loopIndex,
      totalLoops: totalLoops,
      isSilence: false,
      phase: phase,
      phaseLabel: phaseLabel,
      chainStep: chainStep,
      totalChainSteps: totalChainSteps,
      url: url,
      fallbackUrl: fallbackUrl,
      startMs: isTimed ? seg.startMs : null,
      endMs: isTimed ? seg.endMs : null,
      isTimedSegment: isTimed,
    );
  }

  _PlaybackStep _makeSilenceStep({
    required int surah,
    required int ayah,
    required int loopIndex,
    required int totalLoops,
    required int silenceSeconds,
    required GoldenLoopPhase phase,
    required String phaseLabel,
    int chainStep = 1,
    int totalChainSteps = 1,
  }) {
    return _PlaybackStep(
      surah: surah,
      ayah: ayah,
      loopIndex: loopIndex,
      totalLoops: totalLoops,
      isSilence: true,
      silenceSeconds: silenceSeconds,
      phase: phase,
      phaseLabel: phaseLabel,
      chainStep: chainStep,
      totalChainSteps: totalChainSteps,
    );
  }

  List<_PlaybackStep> _buildQueue(
    HifzVerseConfig config,
    bool fallbackToFullSurah,
    Map<int, ({int startMs, int endMs})>? timings,
  ) {
    final steps = <_PlaybackStep>[];
    final isSimpleReading = config.repetitionMode == HifzRepetitionMode.simpleReading;
    final pauseSec = isSimpleReading ? 0 : config.pauseDelaySeconds.clamp(0, 60);
    final start = config.startAyah;
    final end = config.endAyah >= start ? config.endAyah : start;

    if (fallbackToFullSurah) {
      final surahUrl = _formatUrl(config.reciterCdnPattern, config.surah, 1);
      final loops = isSimpleReading
          ? 1
          : (config.blockRepeatCount > 0 ? config.blockRepeatCount : 1);

      for (int bLoop = 1; bLoop <= loops; bLoop++) {
        steps.add(_PlaybackStep(
          surah: config.surah,
          ayah: start,
          loopIndex: bLoop,
          totalLoops: loops,
          isSilence: false,
          phase: GoldenLoopPhase.phaseCConsolidation,
          phaseLabel: isSimpleReading
              ? 'قراءة عادية • تلاوة السورة كاملة'
              : 'تلاوة السورة كاملة • تكرار $bLoop من $loops',
          url: surahUrl,
          fallbackUrl: null,
        ));
        if (pauseSec > 0 && bLoop < loops) {
          steps.add(_makeSilenceStep(
            surah: config.surah,
            ayah: start,
            loopIndex: bLoop,
            totalLoops: loops,
            silenceSeconds: pauseSec,
            phase: GoldenLoopPhase.phaseCConsolidation,
            phaseLabel: 'استراحة قصيرة قبل إعادة السورة...',
          ));
        }
      }
      return steps;
    }

    if (isSimpleReading) {
      final totalVerses = end - start + 1;
      for (int a = start; a <= end; a++) {
        steps.add(_makeVerseStep(
          config: config,
          ayah: a,
          loopIndex: a - start + 1,
          totalLoops: totalVerses,
          phase: GoldenLoopPhase.phaseCConsolidation,
          phaseLabel: 'قراءة عادية • الآية $a من $end',
          timings: timings,
        ));
      }
      return steps;
    }

    if (config.repetitionMode == HifzRepetitionMode.goldenLoop) {
      final singleRepeat = config.singleRepeatCount.clamp(1, 50);
      final linkRepeat = config.linkGroupRepeat.clamp(0, 20);
      final blockRepeat = config.blockRepeatCount.clamp(1, 50);

      // Phase A: Individual Verse Mastery
      for (int a = start; a <= end; a++) {
        for (int loop = 1; loop <= singleRepeat; loop++) {
          steps.add(_makeVerseStep(
            config: config,
            ayah: a,
            loopIndex: loop,
            totalLoops: singleRepeat,
            phase: GoldenLoopPhase.phaseAMastery,
            phaseLabel: 'المرحلة (أ): إتقان الآية $a منفردة',
            timings: timings,
          ));
          if (pauseSec > 0) {
            steps.add(_makeSilenceStep(
              surah: config.surah,
              ayah: a,
              loopIndex: loop,
              totalLoops: singleRepeat,
              silenceSeconds: pauseSec,
              phase: GoldenLoopPhase.phaseAMastery,
              phaseLabel: 'المرحلة (أ): ردد الآية $a من الذاكرة',
            ));
          }
        }
      }

      // Phase B: Cumulative Chain Linking (chunked into 10-ayah groups on >25 ayah spans to prevent O(N^2) bloat)
      final spanLength = end - start + 1;
      if (end > start && linkRepeat > 0) {
        final chunkSize = spanLength > 25 ? 10 : spanLength;
        final totalSteps = end - start;
        int stepCount = 0;

        for (int chunkStart = start; chunkStart <= end; chunkStart += chunkSize) {
          final chunkEnd = (chunkStart + chunkSize - 1 <= end)
              ? chunkStart + chunkSize - 1
              : end;
          for (int endChain = chunkStart + 1; endChain <= chunkEnd; endChain++) {
            stepCount++;
            for (int lLoop = 1; lLoop <= linkRepeat; lLoop++) {
              for (int a = chunkStart; a <= endChain; a++) {
                steps.add(_makeVerseStep(
                  config: config,
                  ayah: a,
                  loopIndex: lLoop,
                  totalLoops: linkRepeat,
                  phase: GoldenLoopPhase.phaseBChainLink,
                  phaseLabel: 'المرحلة (ب): الربط التراكمي ($chunkStart إلى $endChain)',
                  chainStep: stepCount,
                  totalChainSteps: totalSteps > 0 ? totalSteps : 1,
                  timings: timings,
                ));
              }
              if (pauseSec > 0) {
                steps.add(_makeSilenceStep(
                  surah: config.surah,
                  ayah: endChain,
                  loopIndex: lLoop,
                  totalLoops: linkRepeat,
                  silenceSeconds: pauseSec,
                  phase: GoldenLoopPhase.phaseBChainLink,
                  phaseLabel: 'المرحلة (ب): ردد السلسلة ($chunkStart - $endChain)',
                  chainStep: stepCount,
                  totalChainSteps: totalSteps > 0 ? totalSteps : 1,
                ));
              }
            }
          }
        }
      }

      // Phase C: Full Block Consolidation
      for (int bLoop = 1; bLoop <= blockRepeat; bLoop++) {
        for (int a = start; a <= end; a++) {
          steps.add(_makeVerseStep(
            config: config,
            ayah: a,
            loopIndex: bLoop,
            totalLoops: blockRepeat,
            phase: GoldenLoopPhase.phaseCConsolidation,
            phaseLabel: 'المرحلة (ج): تثبيت المقطع مجمعاً بالكامل',
            timings: timings,
          ));
        }
        if (pauseSec > 0) {
          steps.add(_makeSilenceStep(
            surah: config.surah,
            ayah: end,
            loopIndex: bLoop,
            totalLoops: blockRepeat,
            silenceSeconds: pauseSec,
            phase: GoldenLoopPhase.phaseCConsolidation,
            phaseLabel: 'المرحلة (ج): ردد المقطع كاملاً بصوتك',
          ));
        }
      }
      return steps;
    }

    if (config.repetitionMode == HifzRepetitionMode.combinedBlock) {
      final blockRepeat = config.blockRepeatCount.clamp(1, 50);
      for (int bLoop = 1; bLoop <= blockRepeat; bLoop++) {
        for (int a = start; a <= end; a++) {
          steps.add(_makeVerseStep(
            config: config,
            ayah: a,
            loopIndex: bLoop,
            totalLoops: blockRepeat,
            phase: GoldenLoopPhase.phaseCConsolidation,
            phaseLabel: 'تكرار المقطع مجمعاً',
            timings: timings,
          ));
        }
        if (pauseSec > 0) {
          steps.add(_makeSilenceStep(
            surah: config.surah,
            ayah: end,
            loopIndex: bLoop,
            totalLoops: blockRepeat,
            silenceSeconds: pauseSec,
            phase: GoldenLoopPhase.phaseCConsolidation,
            phaseLabel: 'ردد المقطع مجمعاً بصوتك',
          ));
        }
      }
      return steps;
    }

    // Verse by Verse
    final singleRepeat = config.singleRepeatCount.clamp(1, 50);
    for (int a = start; a <= end; a++) {
      for (int loop = 1; loop <= singleRepeat; loop++) {
        steps.add(_makeVerseStep(
          config: config,
          ayah: a,
          loopIndex: loop,
          totalLoops: singleRepeat,
          phase: GoldenLoopPhase.phaseAMastery,
          phaseLabel: 'تكرار الآية $a',
          timings: timings,
        ));
        if (pauseSec > 0) {
          steps.add(_makeSilenceStep(
            surah: config.surah,
            ayah: a,
            loopIndex: loop,
            totalLoops: singleRepeat,
            silenceSeconds: pauseSec,
            phase: GoldenLoopPhase.phaseAMastery,
            phaseLabel: 'مهلة الترديد للآية $a',
          ));
        }
      }
    }
    return steps;
  }

  /// Prepares and begins lightweight queue-cursor playback
  Future<void> prepareAndPlay(HifzVerseConfig config) async {
    final token = ++_sessionToken;
    _activeConfig = config;
    _isPaused = false;
    _isAdvancing = false;
    _isRecovering = false;
    _activeTimedEndMs = null;
    _loadedUrl = null;
    _stopDelayTimer();
    _cancelWatchdog();

    try {
      await _player.stop();
    } catch (_) {}

    if (token != _sessionToken) return;

    final bool isSimpleReading =
        config.repetitionMode == HifzRepetitionMode.simpleReading;
    final bool isFullSurahInitial = config.audioMode == 'surah_stream';

    _emitState(_currentState.copyWith(
      status: HifzPlaybackStatus.preparing,
      currentSurah: config.surah,
      currentAyah: config.startAyah,
      currentLoop: 1,
      totalLoops: isSimpleReading
          ? (config.endAyah - config.startAyah + 1).clamp(1, 286)
          : (isFullSurahInitial ? config.blockRepeatCount : config.singleRepeatCount),
      phase: isSimpleReading || isFullSurahInitial
          ? GoldenLoopPhase.phaseCConsolidation
          : (config.repetitionMode == HifzRepetitionMode.goldenLoop
              ? GoldenLoopPhase.phaseAMastery
              : GoldenLoopPhase.phaseCConsolidation),
      phaseLabel: isSimpleReading
          ? 'جاري تجهيز التلاوة المتصلة...'
          : (isFullSurahInitial
              ? 'جاري تجهيز تلاوة السورة كاملة...'
              : (config.repetitionMode == HifzRepetitionMode.goldenLoop
                  ? 'المرحلة (أ): إتقان الآية منفردة'
                  : (config.repetitionMode == HifzRepetitionMode.combinedBlock
                      ? 'تكرار المقطع مجمعاً'
                      : 'تكرار آية بآية'))),
      isDelaying: false,
      delayRemainingSeconds: 0,
    ));

    Map<int, ({int startMs, int endMs})>? timings;
    bool fallbackToFullSurah = isFullSurahInitial;
    if (config.audioMode == 'ayah_timed' && config.mp3QuranReadId != null) {
      timings = await _fetchAyahTimings(config.mp3QuranReadId!, config.surah);
      if (token != _sessionToken) return;
      if (timings == null || !timings.containsKey(config.startAyah)) {
        fallbackToFullSurah = true;
      }
    } else if (config.audioMode == 'ayah_timed') {
      fallbackToFullSurah = true;
    }

    _queue = _buildQueue(config, fallbackToFullSurah, timings);
    _cursor = 0;

    if (_queue.isEmpty) {
      _finishSession(token);
      return;
    }

    await _playCurrentStep(token);
  }

  Future<void> _playCurrentStep(int token) async {
    if (token != _sessionToken || _isPaused) return;
    if (_cursor < 0 || _cursor >= _queue.length) {
      _finishSession(token);
      return;
    }

    final step = _queue[_cursor];
    _currentStepRetries = 0;
    _usingFallbackForStep = false;
    _activeTimedEndMs = null;

    if (step.isSilence) {
      _cancelWatchdog();
      _remainingPauseSeconds = step.silenceSeconds;
      _emitState(_currentState.copyWith(
        status: HifzPlaybackStatus.delaying,
        currentSurah: step.surah,
        currentAyah: step.ayah,
        currentLoop: step.loopIndex,
        totalLoops: step.totalLoops,
        phase: step.phase,
        phaseLabel: step.phaseLabel,
        chainStep: step.chainStep,
        totalChainSteps: step.totalChainSteps,
        isDelaying: true,
        delayRemainingSeconds: _remainingPauseSeconds,
      ));
      _runSilenceCountdown(token);
      return;
    }

    _emitState(_currentState.copyWith(
      status: HifzPlaybackStatus.playing,
      currentSurah: step.surah,
      currentAyah: step.ayah,
      currentLoop: step.loopIndex,
      totalLoops: step.totalLoops,
      phase: step.phase,
      phaseLabel: step.phaseLabel,
      chainStep: step.chainStep,
      totalChainSteps: step.totalChainSteps,
      isDelaying: false,
      delayRemainingSeconds: 0,
    ));

    await _loadAndPlayUrl(token, step, useFallback: false);
  }

  void _runSilenceCountdown(int token) {
    _stopDelayTimer();
    if (_remainingPauseSeconds <= 0) {
      _onStepFinished(token);
      return;
    }
    _delayCountdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (token != _sessionToken || _isPaused) {
        timer.cancel();
        return;
      }
      _remainingPauseSeconds--;
      if (_remainingPauseSeconds <= 0) {
        _stopDelayTimer();
        _onStepFinished(token);
      } else {
        _emitState(_currentState.copyWith(
          delayRemainingSeconds: _remainingPauseSeconds,
        ));
      }
    });
  }

  Future<void> _loadAndPlayUrl(
    int token,
    _PlaybackStep step, {
    required bool useFallback,
  }) async {
    if (token != _sessionToken || _isPaused) return;
    final targetUrl = (useFallback && step.fallbackUrl != null)
        ? step.fallbackUrl!
        : step.url;

    if (targetUrl == null || targetUrl.isEmpty) {
      _onStepFinished(token);
      return;
    }

    final speed = (_activeConfig?.playbackSpeed ?? 1.0).clamp(0.5, 2.0);
    _lastObservedPosition = Duration.zero;
    _armWatchdog(token);

    try {
      final isTimed = step.isTimedSegment && !useFallback && step.startMs != null && step.endMs != null;

      if (_loadedUrl == targetUrl) {
        // Fast replay or timed seek without re-downloading the MP3
        await _player.seek(
          isTimed ? Duration(milliseconds: step.startMs!) : Duration.zero,
        );
      } else {
        await _player.setUrl(targetUrl);
        if (token != _sessionToken || _isPaused) return;
        _loadedUrl = targetUrl;
        if (isTimed) {
          await _player.seek(Duration(milliseconds: step.startMs!));
        }
      }

      if (token != _sessionToken || _isPaused) return;
      _activeTimedEndMs = isTimed ? step.endMs : null;
      await _player.setSpeed(speed);
      if (token != _sessionToken || _isPaused) return;

      // Never await play() directly — it resolves only when playback completes
      unawaited(_player.play());
    } catch (e) {
      if (kDebugMode) {
        print('AudioPlayerService load error ($targetUrl): $e');
      }
      if (token == _sessionToken && !_isPaused) {
        _handleStepError(token);
      }
    }
  }

  void _handleStepError(int token) {
    if (token != _sessionToken || _isPaused || _isRecovering) return;
    if (_cursor < 0 || _cursor >= _queue.length) return;

    _isRecovering = true;
    _cancelWatchdog();
    _activeTimedEndMs = null;
    _loadedUrl = null; // Force fresh connection on retry

    final step = _queue[_cursor];

    Future<void>(() async {
      try {
        await _player.stop();
      } catch (_) {}

      if (token != _sessionToken || _isPaused) {
        _isRecovering = false;
        return;
      }

      // Retry primary URL up to _maxRetriesPerStep times with backoff
      if (!_usingFallbackForStep && _currentStepRetries < _maxRetriesPerStep) {
        _currentStepRetries++;
        await Future<void>.delayed(Duration(milliseconds: 700 * _currentStepRetries));
        _isRecovering = false;
        if (token == _sessionToken && !_isPaused) {
          await _loadAndPlayUrl(token, step, useFallback: false);
        }
        return;
      }

      // Switch to fallback CDN (Alafasy EveryAyah) once if available
      if (!_usingFallbackForStep &&
          step.fallbackUrl != null &&
          step.fallbackUrl != step.url) {
        _usingFallbackForStep = true;
        _currentStepRetries = 0;
        await Future<void>.delayed(const Duration(milliseconds: 400));
        _isRecovering = false;
        if (token == _sessionToken && !_isPaused) {
          await _loadAndPlayUrl(token, step, useFallback: true);
        }
        return;
      }

      // Permanently unreachable ayah: advance safely so 40-286 ayah runs NEVER stop dead
      _isRecovering = false;
      if (token == _sessionToken && !_isPaused) {
        _onStepFinished(token);
      }
    });
  }

  void _onStepFinished(int token) {
    if (token != _sessionToken || _isPaused || _isAdvancing) return;
    _isAdvancing = true;
    _cancelWatchdog();
    _activeTimedEndMs = null;

    _cursor++;
    if (_cursor >= _queue.length) {
      _isAdvancing = false;
      _finishSession(token);
      return;
    }

    Future<void>.microtask(() async {
      _isAdvancing = false;
      if (token == _sessionToken && !_isPaused) {
        await _playCurrentStep(token);
      }
    });
  }

  void _finishSession(int token) {
    if (token != _sessionToken) return;
    _stopDelayTimer();
    _cancelWatchdog();
    _activeTimedEndMs = null;
    _queue = const [];

    final isFullSurah = _activeConfig?.audioMode == 'surah_stream';
    final isGoldenLoop = _activeConfig?.repetitionMode == HifzRepetitionMode.goldenLoop;

    if (isGoldenLoop && !isFullSurah) {
      _emitState(_currentState.copyWith(
        status: HifzPlaybackStatus.testing,
        phase: GoldenLoopPhase.phaseDActiveTest,
        phaseLabel: 'المرحلة (د): التسميع والاسترجاع الذاتي',
        isDelaying: false,
        delayRemainingSeconds: 0,
      ));
    } else {
      _emitState(_currentState.copyWith(
        status: HifzPlaybackStatus.completed,
        isDelaying: false,
        delayRemainingSeconds: 0,
      ));
    }
  }

  Future<void> setSpeed(double speed) async {
    final clamped = speed.clamp(0.5, 2.0);
    if (_activeConfig != null) {
      _activeConfig = HifzVerseConfig(
        surah: _activeConfig!.surah,
        startAyah: _activeConfig!.startAyah,
        endAyah: _activeConfig!.endAyah,
        repetitionMode: _activeConfig!.repetitionMode,
        blockRepeatCount: _activeConfig!.blockRepeatCount,
        singleRepeatCount: _activeConfig!.singleRepeatCount,
        linkGroupRepeat: _activeConfig!.linkGroupRepeat,
        pauseDelaySeconds: _activeConfig!.pauseDelaySeconds,
        playbackSpeed: clamped,
        reciterCdnPattern: _activeConfig!.reciterCdnPattern,
        fallbackCdnPattern: _activeConfig!.fallbackCdnPattern,
        audioMode: _activeConfig!.audioMode,
        mp3QuranReadId: _activeConfig!.mp3QuranReadId,
      );
    }
    try {
      await _player.setSpeed(clamped);
    } catch (e) {
      if (kDebugMode) {
        print('Error updating speed: $e');
      }
    }
  }

  Future<void> pause() async {
    _isPaused = true;
    _stopDelayTimer();
    _cancelWatchdog();
    try {
      await _player.pause();
    } catch (_) {}
    _emitState(_currentState.copyWith(status: HifzPlaybackStatus.paused));
  }

  Future<void> resume() async {
    if (!_isPaused || _queue.isEmpty) return;
    _isPaused = false;
    final token = _sessionToken;

    if (_cursor < _queue.length && _queue[_cursor].isSilence) {
      _emitState(_currentState.copyWith(
        status: HifzPlaybackStatus.delaying,
        isDelaying: true,
        delayRemainingSeconds: _remainingPauseSeconds,
      ));
      _runSilenceCountdown(token);
      return;
    }

    _emitState(_currentState.copyWith(
      status: HifzPlaybackStatus.playing,
      isDelaying: false,
    ));
    _armWatchdog(token);
    unawaited(_player.play());
  }

  Future<void> stop() async {
    _sessionToken++;
    _isPaused = false;
    _isAdvancing = false;
    _isRecovering = false;
    _activeTimedEndMs = null;
    _loadedUrl = null;
    _queue = const [];
    _cursor = 0;
    _stopDelayTimer();
    _cancelWatchdog();
    try {
      await _player.stop();
    } catch (_) {}
    _emitState(_currentState.copyWith(
      status: HifzPlaybackStatus.idle,
      isDelaying: false,
      delayRemainingSeconds: 0,
      phase: GoldenLoopPhase.idle,
      phaseLabel: '',
    ));
  }

  void completeActiveTest() {
    _emitState(_currentState.copyWith(
      status: HifzPlaybackStatus.completed,
      phase: GoldenLoopPhase.idle,
      phaseLabel: 'ما شاء الله! اكتمل الحفظ والتسميع بنجاح',
    ));
  }

  void dispose() {
    _sessionToken++;
    _stopDelayTimer();
    _cancelWatchdog();
    _playerStateSub?.cancel();
    _playbackEventSub?.cancel();
    _positionSub?.cancel();
    _stateController.close();
    _player.dispose();
  }
}
