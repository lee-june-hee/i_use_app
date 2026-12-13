import 'dart:async';
import 'dart:math';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'package:i_use_app/responsive/breakpoint.dart';
import 'package:i_use_app/responsive/responsive_center.dart';
import 'package:speech_to_text/speech_to_text.dart';

enum TrashMode { random, fastball, stomp, burn }

enum _BurnParticleType { ember, ash, smoke }

class _BurnParticle {
  final double xRatio;
  final double birthProgress;
  final double lifeSpan;
  final double riseDistance;
  final double swayAmp;
  final double swayFreq;
  final double size;
  final double rotationSpeed;
  final _BurnParticleType type;

  const _BurnParticle({
    required this.xRatio,
    required this.birthProgress,
    required this.lifeSpan,
    required this.riseDistance,
    required this.swayAmp,
    required this.swayFreq,
    required this.size,
    required this.rotationSpeed,
    required this.type,
  });
}

class _BurstParticle {
  final double angle;
  final double distance;
  final double size;
  final double rotation;

  const _BurstParticle({
    required this.angle,
    required this.distance,
    required this.size,
    required this.rotation,
  });
}

class EmotionTrashScreen extends StatefulWidget {
  const EmotionTrashScreen({super.key});

  @override
  State<EmotionTrashScreen> createState() => _EmotionTrashScreenState();
}

class _EmotionTrashScreenState extends State<EmotionTrashScreen>
    with TickerProviderStateMixin {
  final TextEditingController _textController = TextEditingController();
  final AudioPlayer _audioPlayer = AudioPlayer(); // 구기기용
  final AudioPlayer _throwPlayer = AudioPlayer(); // 강속구 명중음 전용
  final AudioPlayer _firePlayer = AudioPlayer(); // 불태우기 전용 (사전 로딩)
  final List<AudioPlayer> _stompPlayers = List.generate(
    3,
    (_) => AudioPlayer(),
  ); // 짓밟기 연타 전용 3채널 저지연 풀
  bool _throwSoundReady = false;
  bool _fireSoundReady = false;
  final List<bool> _stompSoundReady = [false, false, false];
  int _stompPlayerIndex = 0;
  DateTime _lastStompAudioTime = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastStompHapticTime = DateTime.fromMillisecondsSinceEpoch(0);

  final SpeechToText _speech = SpeechToText();
  final Random _random = Random();

  TrashMode _selectedMode = TrashMode.random;
  TrashMode? _activeMode;
  bool _isDisposing = false;
  String _disposingText = '';

  // 음성 입력(STT) 상태
  bool _speechAvailable = false;
  bool _isListening = false;
  String? _koreanLocaleId;
  String _textBeforeSpeech = '';

  // 1. 강속구 애니메이션 컨트롤러
  late final AnimationController _fastballController;
  List<_BurstParticle> _impactParticles = [];
  bool _fastballThrowSoundPlayed = false;
  bool _fastballImpactTriggered = false;

  // 2. 짓밟기 상태 (5초 동안 무제한 연타 + 자동 짓밟기 병행)
  static const int _stompDurationMs = 5000;
  final ValueNotifier<int> _stompRemainingMsNotifier = ValueNotifier<int>(
    _stompDurationMs,
  );
  bool _isStompFinished = false;
  int _stompCount = 0;
  Timer? _stompTimer;
  Timer? _stompCountdownTimer;
  late final AnimationController _stompImpactController;
  List<_BurstParticle> _stompScraps = [];

  // 3. 불태우기 애니메이션 컨트롤러
  late final AnimationController _burnController;
  List<_BurnParticle> _burnParticles = [];
  int _burnHapticStep = 0;

  @override
  void initState() {
    super.initState();

    _fastballController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1900),
    )..addListener(_onFastballTick);

    _stompImpactController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    );

    _burnController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
    )..addListener(_onBurnTick);

    _preloadSfx();
  }

  @override
  void dispose() {
    _stompTimer?.cancel();
    _stompCountdownTimer?.cancel();
    _stompRemainingMsNotifier.dispose();
    _fastballController.removeListener(_onFastballTick);
    _fastballController.dispose();
    _stompImpactController.dispose();
    _burnController.removeListener(_onBurnTick);
    _burnController.dispose();
    if (_isListening) {
      _speech.stop();
    }
    _textController.dispose();
    _audioPlayer.dispose();
    _throwPlayer.dispose();
    _firePlayer.dispose();
    for (final player in _stompPlayers) {
      player.dispose();
    }
    super.dispose();
  }

  /// 효과음(강속구 / 짓밟기 / 불태우기)을 화면 진입 시 미리 준비
  Future<void> _preloadSfx() async {
    try {
      await _throwPlayer.setPlayerMode(PlayerMode.lowLatency);
      await _throwPlayer.setReleaseMode(ReleaseMode.stop);
      await _throwPlayer.setSource(AssetSource('sounds/throw.mp3'));
      _throwSoundReady = true;
    } catch (_) {}

    try {
      await _firePlayer.setReleaseMode(ReleaseMode.stop);
      await _firePlayer.setSource(AssetSource('sounds/fire.mp3'));
      _fireSoundReady = true;
    } catch (_) {}

    for (int i = 0; i < _stompPlayers.length; i++) {
      try {
        await _stompPlayers[i].setPlayerMode(PlayerMode.lowLatency);
        await _stompPlayers[i].setReleaseMode(ReleaseMode.stop);
        await _stompPlayers[i].setSource(AssetSource('sounds/stomp.mp3'));
        _stompSoundReady[i] = true;
      } catch (_) {}
    }
  }

  Future<void> _playThrowSound() async {
    try {
      if (_throwSoundReady) {
        await _throwPlayer.stop();
        await _throwPlayer.resume();
      } else {
        await _throwPlayer.setPlayerMode(PlayerMode.lowLatency);
        await _throwPlayer.setReleaseMode(ReleaseMode.stop);
        await _throwPlayer.play(AssetSource('sounds/throw.mp3'));
        _throwSoundReady = true;
      }
    } catch (_) {}
  }

  Future<void> _playFireSound() async {
    // fire.mp3 앞쪽이 살짝 조용하면 Duration(milliseconds: 150) 등으로 시작 지점 조절 가능
    const fireStartOffset = Duration.zero;
    try {
      if (_fireSoundReady) {
        await _firePlayer.seek(fireStartOffset);
        await _firePlayer.resume();
      } else {
        await _firePlayer.setReleaseMode(ReleaseMode.stop);
        await _firePlayer.play(
          AssetSource('sounds/fire.mp3'),
          position: fireStartOffset,
        );
        _fireSoundReady = true;
      }
    } catch (_) {}
  }

  void _playStompSound() {
    final now = DateTime.now();
    if (now.difference(_lastStompAudioTime).inMilliseconds < 85) return;
    _lastStompAudioTime = now;

    final idx = _stompPlayerIndex;
    _stompPlayerIndex = (_stompPlayerIndex + 1) % _stompPlayers.length;
    final player = _stompPlayers[idx];

    if (_stompSoundReady[idx]) {
      player.stop().then((_) => player.resume()).catchError((_) {});
    } else {
      player
          .setPlayerMode(PlayerMode.lowLatency)
          .then((_) => player.setReleaseMode(ReleaseMode.stop))
          .then((_) => player.play(AssetSource('sounds/stomp.mp3')))
          .then((_) => _stompSoundReady[idx] = true)
          .catchError((_) {});
    }
  }

  void _onFastballTick() {
    if (!_isDisposing || _activeMode != TrashMode.fastball) return;
    final t = _fastballController.value;

    // 쓰레기통 명중 직전 시점(0.50)에 사전 로딩된 저지연 플레이어로 즉시 재생
    if (!_fastballThrowSoundPlayed && t >= 0.50) {
      _fastballThrowSoundPlayed = true;
      _playThrowSound();
    }
    // 쓰레기통 명중 시점 (강한 진동)
    if (!_fastballImpactTriggered && t >= 0.56) {
      _fastballImpactTriggered = true;
      HapticFeedback.heavyImpact();
    }
  }

  void _onBurnTick() {
    if (!_isDisposing || _activeMode != TrashMode.burn) return;
    final t = _burnController.value;
    if (_burnHapticStep == 0 && t >= 0.32) {
      _burnHapticStep = 1;
      HapticFeedback.lightImpact();
    } else if (_burnHapticStep == 1 && t >= 0.65) {
      _burnHapticStep = 2;
      HapticFeedback.lightImpact();
    }
  }

  Future<bool> _initSpeech() async {
    if (_speechAvailable) return true;
    try {
      final available = await _speech.initialize(
        onStatus: (status) {
          if (!mounted) return;
          if (status == 'done' || status == 'notListening') {
            setState(() => _isListening = false);
          }
        },
        onError: (error) {
          if (!mounted) return;
          setState(() => _isListening = false);
          if (error.errorMsg != 'error_no_match' &&
              error.errorMsg != 'error_speech_timeout') {
            _showToast('음성 인식에 실패했습니다. 마이크 권한을 확인해 주세요.');
          }
        },
      );

      if (available) {
        final locales = await _speech.locales();
        for (final loc in locales) {
          final id = loc.localeId.toLowerCase();
          if (id == 'ko_kr' || id == 'ko-kr' || id.startsWith('ko')) {
            _koreanLocaleId = loc.localeId;
            break;
          }
        }
      }

      _speechAvailable = available;
      return available;
    } catch (_) {
      _speechAvailable = false;
      return false;
    }
  }

  Future<void> _toggleListening() async {
    if (_isDisposing) return;

    if (_isListening) {
      await _speech.stop();
      if (!mounted) return;
      setState(() => _isListening = false);
      return;
    }

    FocusScope.of(context).unfocus();
    final ready = await _initSpeech();
    if (!mounted) return;

    if (!ready) {
      _showToast('이 기기에서 음성 인식을 사용할 수 없습니다. 마이크 권한을 확인해 주세요.');
      return;
    }

    _textBeforeSpeech = _textController.text.trim();
    HapticFeedback.selectionClick();
    setState(() => _isListening = true);

    try {
      await _speech.listen(
        listenOptions: SpeechListenOptions(
          localeId: _koreanLocaleId,
          pauseFor: const Duration(seconds: 30),
        ),
        onResult: (result) {
          if (!mounted) return;
          final spoken = result.recognizedWords.trim();
          final combined = _textBeforeSpeech.isEmpty
              ? spoken
              : spoken.isEmpty
              ? _textBeforeSpeech
              : '$_textBeforeSpeech $spoken';

          _textController.value = TextEditingValue(
            text: combined,
            selection: TextSelection.collapsed(offset: combined.length),
          );

          if (result.finalResult) {
            setState(() => _isListening = false);
          }
        },
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _isListening = false);
      _showToast('음성 인식을 시작하지 못했습니다. 다시 시도해 주세요.');
    }
  }

  Future<void> _playSound(String fileName) async {
    try {
      await _audioPlayer.stop();
      await _audioPlayer.play(AssetSource('sounds/$fileName'));
    } catch (_) {
      // 사운드 에셋 파일이 아직 없는 경우 에러 없이 패스
    }
  }

  void _showToast(String message) {
    try {
      Fluttertoast.showToast(
        msg: message,
        toastLength: Toast.LENGTH_SHORT,
        gravity: ToastGravity.BOTTOM,
        backgroundColor: Colors.black87,
        textColor: Colors.white,
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
      );
    }
  }

  List<_BurnParticle> _generateBurnParticles() {
    final list = <_BurnParticle>[];
    // 불티 (Ember)
    for (int i = 0; i < 42; i++) {
      list.add(
        _BurnParticle(
          xRatio: 0.04 + _random.nextDouble() * 0.92,
          birthProgress: 0.03 + _random.nextDouble() * 0.80,
          lifeSpan: 0.18 + _random.nextDouble() * 0.24,
          riseDistance: 90 + _random.nextDouble() * 170,
          swayAmp: 8 + _random.nextDouble() * 22,
          swayFreq: 2.0 + _random.nextDouble() * 3.5,
          size: 2.2 + _random.nextDouble() * 3.8,
          rotationSpeed: 0,
          type: _BurnParticleType.ember,
        ),
      );
    }
    // 잿가루 (Ash)
    for (int i = 0; i < 32; i++) {
      list.add(
        _BurnParticle(
          xRatio: 0.05 + _random.nextDouble() * 0.90,
          birthProgress: 0.05 + _random.nextDouble() * 0.82,
          lifeSpan: 0.24 + _random.nextDouble() * 0.28,
          riseDistance: 70 + _random.nextDouble() * 140,
          swayAmp: 12 + _random.nextDouble() * 28,
          swayFreq: 1.5 + _random.nextDouble() * 2.5,
          size: 3.5 + _random.nextDouble() * 5.0,
          rotationSpeed: (_random.nextDouble() - 0.5) * 8.0,
          type: _BurnParticleType.ash,
        ),
      );
    }
    // 반투명 연기 (Smoke)
    for (int i = 0; i < 22; i++) {
      list.add(
        _BurnParticle(
          xRatio: 0.08 + _random.nextDouble() * 0.84,
          birthProgress: 0.04 + _random.nextDouble() * 0.78,
          lifeSpan: 0.30 + _random.nextDouble() * 0.30,
          riseDistance: 100 + _random.nextDouble() * 160,
          swayAmp: 10 + _random.nextDouble() * 24,
          swayFreq: 1.0 + _random.nextDouble() * 1.8,
          size: 18 + _random.nextDouble() * 28,
          rotationSpeed: 0,
          type: _BurnParticleType.smoke,
        ),
      );
    }
    return list;
  }

  List<_BurstParticle> _generateBurstParticles(int count, double maxDist) {
    return List.generate(count, (i) {
      final baseAngle = (i / count) * pi * 2;
      return _BurstParticle(
        angle: baseAngle + (_random.nextDouble() - 0.5) * 0.45,
        distance: maxDist * (0.45 + _random.nextDouble() * 0.65),
        size: 3.5 + _random.nextDouble() * 6.5,
        rotation: _random.nextDouble() * pi * 2,
      );
    });
  }

  Future<void> _startDispose() async {
    if (_isListening) {
      await _speech.stop();
      if (!mounted) return;
      setState(() => _isListening = false);
    }

    final text = _textController.text.trim();
    if (text.isEmpty) {
      _showToast('먼저 버릴 감정을 적거나 말해보세요.');
      return;
    }

    FocusScope.of(context).unfocus();

    final TrashMode actualMode;
    if (_selectedMode == TrashMode.random) {
      const modes = [TrashMode.fastball, TrashMode.stomp, TrashMode.burn];
      actualMode = modes[_random.nextInt(modes.length)];
    } else {
      actualMode = _selectedMode;
    }

    _stompRemainingMsNotifier.value = _stompDurationMs;
    setState(() {
      _isDisposing = true;
      _activeMode = actualMode;
      _disposingText = text;
      _stompCount = 0;
      _isStompFinished = false;
      _fastballThrowSoundPlayed = false;
      _fastballImpactTriggered = false;
      _burnHapticStep = 0;
      _impactParticles = _generateBurstParticles(18, 95);
      _stompScraps = _generateBurstParticles(12, 85);
      _burnParticles = actualMode == TrashMode.burn
          ? _generateBurnParticles()
          : [];
    });

    switch (actualMode) {
      case TrashMode.fastball:
        await _runFastballAnimation();
        break;
      case TrashMode.stomp:
        _runStompAnimation();
        break;
      case TrashMode.burn:
        await _runBurnAnimation();
        break;
      case TrashMode.random:
        break;
    }
  }

  // ① 강속구 투척 연출 (구김 -> 직선 강속구 + 원근/잔상 -> 철제 쓰레기통 명중·휘청)
  Future<void> _runFastballAnimation() async {
    HapticFeedback.mediumImpact();
    _playSound('crumple.mp3');

    try {
      await _fastballController.forward(from: 0.0);
    } catch (_) {
      return;
    }
    if (!mounted) return;
    _finishDispose('스트레스를 강속구로 쓰레기통에 꽂아 버렸습니다!');
  }

  // ② 짓밟기 연출 (5초 카운트다운 동안 무제한 연타 + 자동 짓밟기)
  void _runStompAnimation() {
    HapticFeedback.mediumImpact();
    _playSound('crumple.mp3');
    _stompImpactController.reset();
    _stompTimer?.cancel();
    _stompCountdownTimer?.cancel();

    // 0.1초 단위로 5초 카운트다운 (상단 바만 갱신해 전체 리빌드 방지)
    _stompCountdownTimer = Timer.periodic(const Duration(milliseconds: 100), (
      timer,
    ) {
      if (!mounted || !_isDisposing || _activeMode != TrashMode.stomp) {
        timer.cancel();
        return;
      }

      final nextMs = (_stompRemainingMsNotifier.value - 100).clamp(
        0,
        _stompDurationMs,
      );
      _stompRemainingMsNotifier.value = nextMs;

      if (nextMs <= 0) {
        timer.cancel();
        _stompTimer?.cancel();
        setState(() {
          _isStompFinished = true;
        });
        HapticFeedback.heavyImpact();
        Future.delayed(const Duration(milliseconds: 550), () {
          if (!mounted) return;
          _finishDispose('5초 동안 총 $_stompCount회 짓밟아 감정 쓰레기를 없앴습니다!');
        });
      }
    });

    // 손대지 않아도 자동으로 0.7초마다 짓밟기 진행
    _stompTimer = Timer.periodic(const Duration(milliseconds: 700), (_) {
      _triggerOneStomp(fromUser: false);
    });
  }

  void _triggerOneStomp({bool fromUser = false}) {
    if (!_isDisposing || _activeMode != TrashMode.stomp || _isStompFinished) {
      return;
    }

    _playStompSound();

    final now = DateTime.now();
    if (now.difference(_lastStompHapticTime).inMilliseconds >= 85) {
      _lastStompHapticTime = now;
      HapticFeedback.heavyImpact();
    }

    setState(() {
      _stompCount++;
      _stompScraps = _generateBurstParticles(12, 90);
    });

    // 연타 중 신발이 투명 시작점으로 되돌아가지 않고 즉시 타격 프레임(0.16)에서 내리찍히도록 처리
    if (fromUser &&
        _stompImpactController.isAnimating &&
        _stompImpactController.value < 0.48) {
      _stompImpactController.forward(from: 0.16);
    } else {
      _stompImpactController.forward(from: 0.0);
    }
  }

  // ③ 불태우기 연출 (사전 로딩된 불소리 재생 직후 연소 애니메이션 시작)
  Future<void> _runBurnAnimation() async {
    HapticFeedback.mediumImpact();
    await _playFireSound();
    if (!mounted || !_isDisposing || _activeMode != TrashMode.burn) return;

    try {
      await _burnController.forward(from: 0.0);
    } catch (_) {
      return;
    }
    if (!mounted) return;
    _finishDispose('모든 스트레스를 깔끔하게 불태워 날려버렸습니다!');
  }

  // 최종 메모리 영구 삭제 및 화면 초기화
  void _finishDispose(String message) {
    _stompTimer?.cancel();
    _stompCountdownTimer?.cancel();
    _audioPlayer.stop();
    _throwPlayer.stop();
    if (_fireSoundReady) {
      // 다음 불태우기에서도 즉시 재생되도록 준비 상태 유지 (pause + rewind)
      _firePlayer
          .pause()
          .then((_) => _firePlayer.seek(Duration.zero))
          .catchError((_) {});
    } else {
      _firePlayer.stop();
    }
    for (final player in _stompPlayers) {
      player.stop();
    }
    _fastballController.reset();
    _stompImpactController.reset();
    _burnController.reset();
    _textController.clear();
    _stompRemainingMsNotifier.value = _stompDurationMs;
    setState(() {
      _isDisposing = false;
      _activeMode = null;
      _disposingText = '';
      _stompCount = 0;
      _isStompFinished = false;
      _burnParticles = [];
    });
    _showToast(message);
  }

  String _getModeLabel(TrashMode mode) {
    switch (mode) {
      case TrashMode.random:
        return '랜덤';
      case TrashMode.fastball:
        return '강속구';
      case TrashMode.stomp:
        return '짓밟기';
      case TrashMode.burn:
        return '불태우기';
    }
  }

  String _getButtonLabel() {
    switch (_selectedMode) {
      case TrashMode.random:
        return '랜덤 방식으로 감정 비우기';
      case TrashMode.fastball:
        return '구겨서 강속구로 던져버리기';
      case TrashMode.stomp:
        return '바닥에 던지고 짓밟아버리기';
      case TrashMode.burn:
        return '흔적 없이 불태워버리기';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('감정 쓰레기통')),
      body: GestureDetector(
        onTap: () {
          if (!_isDisposing) {
            FocusScope.of(context).unfocus();
          }
        },
        child: ResponsiveCenter(
          maxContentWidth: Breakpoint.deskTop,
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. 처분 방식 선택 칩
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: TrashMode.values.map((mode) {
                    return Padding(
                      padding: const EdgeInsets.only(right: 8.0),
                      child: ChoiceChip(
                        label: Text(_getModeLabel(mode)),
                        selected: _selectedMode == mode,
                        onSelected: _isDisposing
                            ? null
                            : (_) => setState(() => _selectedMode = mode),
                      ),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: 12),

              // 2. 중앙 영역 (스프링 노트 입력창 <-> 리얼 처분 애니메이션)
              Expanded(
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    if (!_isDisposing) _buildSpiralNotepad(),
                    if (_isDisposing && _activeMode == TrashMode.fastball)
                      _buildFastballOverlay(),
                    if (_isDisposing && _activeMode == TrashMode.stomp)
                      _buildStompOverlay(),
                    if (_isDisposing && _activeMode == TrashMode.burn)
                      _buildBurnOverlay(),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // 3. 하단 처분 버튼
              SizedBox(
                height: 52,
                child: FilledButton.icon(
                  onPressed: _isDisposing ? null : _startDispose,
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.deepOrange,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.delete_forever_outlined),
                  label: Text(
                    _isDisposing ? '감정 비우는 중...' : _getButtonLabel(),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // 스프링 펀칭 구멍 행 (입력창과 불태우기 연출에서 동일하게 공유)
  Widget _buildPunchHolesBar() {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: Colors.grey.shade200, width: 1.5),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final holeCount = (constraints.maxWidth / 28).floor().clamp(8, 16);
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: List.generate(
              holeCount,
              (_) => Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.grey.shade400,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.2),
                      blurRadius: 2,
                      offset: const Offset(0, 1),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  // 스프링 펀칭 노트 + 하단 음성 입력(STT) 바 UI
  Widget _buildSpiralNotepad() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: _isListening ? Colors.red.shade300 : Colors.grey.shade300,
          width: _isListening ? 1.8 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          _buildPunchHolesBar(),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
              child: TextField(
                controller: _textController,
                maxLines: null,
                expands: true,
                textAlignVertical: TextAlignVertical.top,
                style: const TextStyle(fontSize: 16, height: 1.6),
                decoration: const InputDecoration(
                  border: InputBorder.none,
                  hintText: '누구에게도 말 못 할 스트레스나 분노를 자유롭게 적거나 말해보세요.\n\n처분하는 순간 흔적 없이 영구 삭제됩니다.',
                  hintStyle: TextStyle(color: Colors.black38),
                ),
              ),
            ),
          ),
          // 하단 음성 입력(STT) 바
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: _isListening ? Colors.red.shade50 : Colors.grey.shade50,
              borderRadius: const BorderRadius.vertical(
                bottom: Radius.circular(6),
              ),
              border: Border(
                top: BorderSide(
                  color: _isListening
                      ? Colors.red.shade200
                      : Colors.grey.shade200,
                ),
              ),
            ),
            child: Row(
              children: [
                if (_isListening)
                  const Icon(Icons.graphic_eq, size: 18, color: Colors.red)
                      .animate(
                        onPlay: (controller) =>
                            controller.repeat(reverse: true),
                      )
                      .scaleXY(begin: 0.85, end: 1.2, duration: 450.ms)
                else
                  const Icon(Icons.mic_none, size: 18, color: Colors.black45),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _isListening ? '듣고 있어요... 편하게 말씀해 주세요' : '말로 스트레스를 풀어보세요',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: _isListening
                          ? FontWeight.bold
                          : FontWeight.normal,
                      color: _isListening
                          ? Colors.red.shade700
                          : Colors.black54,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: _toggleListening,
                  style: FilledButton.styleFrom(
                    backgroundColor: _isListening
                        ? Colors.red
                        : Colors.teal.shade700,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: Icon(_isListening ? Icons.stop : Icons.mic, size: 16),
                  label: Text(
                    _isListening ? '중지' : '음성 입력',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // 연출용 정적 노트 종이 (내가 적은 글자가 그대로 표시됨)
  Widget _buildStaticNotepadSheet() {
    return Container(
      width: double.infinity,
      height: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildPunchHolesBar(),
          Expanded(
            child: ClipRect(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                child: Text(
                  _disposingText,
                  style: const TextStyle(
                    fontSize: 16,
                    height: 1.6,
                    color: Colors.black87,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ① 강속구 오버레이 (다각형 구김 -> 직선 강속구 + 원근/잔상 -> 철제 망사 쓰레기통 물리 휘청)
  Widget _buildFastballOverlay() {
    return AnimatedBuilder(
      animation: _fastballController,
      builder: (context, _) {
        final t = _fastballController.value;
        return ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Container(
            width: double.infinity,
            height: double.infinity,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.grey.shade200, Colors.grey.shade100],
              ),
              border: Border.all(color: Colors.grey.shade300),
              borderRadius: BorderRadius.circular(12),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final w = constraints.maxWidth;
                final h = constraints.maxHeight;

                // 1) 구기기 단계 (0.0 -> 0.34)
                final crumpleT = (t / 0.34).clamp(0.0, 1.0);
                final sheetOpacity = (1.0 - (t / 0.18)).clamp(0.0, 1.0);
                final sheetScale =
                    1.0 -
                    Curves.easeInCubic.transform((t / 0.20).clamp(0.0, 1.0)) *
                        0.75;

                // 2) 직선 투척 단계 (0.34 -> 0.56)
                final rawThrowT = ((t - 0.34) / 0.22).clamp(0.0, 1.0);
                final throwT = Curves.easeInCubic.transform(rawThrowT);

                // 3) 명중 & 휘청임 단계 (0.56 -> 1.0)
                final impactT = ((t - 0.56) / 0.44).clamp(0.0, 1.0);

                // 종이 뭉치 직선 좌표 + 원근 크기
                final startY = h * 0.22;
                final targetY = h * 0.72;
                final ballY = startY + (targetY - startY) * throwT;
                final baseBallSize = t < 0.34
                    ? (124 - 18 * crumpleT)
                    : (106 - 62 * throwT);
                final ballOpacity = t < 0.10
                    ? (t / 0.10).clamp(0.0, 1.0)
                    : (t < 0.56
                          ? 1.0
                          : (1.0 - (impactT / 0.12)).clamp(0.0, 1.0));
                final ballRotation = crumpleT * 0.8 + rawThrowT * 7.5;

                // 쓰레기통 물리적 휘청임 (감쇠 진동 + 순간 반동)
                final wobbleAngle = impactT > 0
                    ? sin(impactT * pi * 4.5) * exp(-impactT * 4.6) * 0.28
                    : 0.0;
                final binRecoilY = impactT > 0
                    ? sin(impactT * pi * 2.0) * exp(-impactT * 6.0) * 9.0
                    : 0.0;
                final binScaleX = impactT > 0
                    ? 1.0 + exp(-impactT * 8.0) * sin(impactT * pi * 3) * 0.08
                    : 1.0;
                final binScaleY = impactT > 0
                    ? 1.0 - exp(-impactT * 8.0) * sin(impactT * pi * 3) * 0.08
                    : 1.0;

                // 명중 순간 배경 미세 화면 흔들림
                final camShake = impactT > 0 && impactT < 0.32
                    ? sin(impactT * pi * 14) * exp(-impactT * 7.0) * 6.0
                    : 0.0;

                return Transform.translate(
                  offset: Offset(camShake, camShake * 0.4),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      // 바닥 원근 선
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        height: h * 0.32,
                        child: Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.grey.shade300.withValues(alpha: 0.55),
                                Colors.grey.shade200.withValues(alpha: 0.2),
                              ],
                            ),
                          ),
                        ),
                      ),

                      // 철제 망사 쓰레기통 (바닥 중심 축으로 물리 휘청임)
                      Positioned(
                        bottom: h * 0.07 - binRecoilY,
                        child: Transform(
                          alignment: Alignment.bottomCenter,
                          transform: Matrix4.identity()
                            ..rotateZ(wobbleAngle)
                            ..scaleByDouble(binScaleX, binScaleY, 1.0, 1.0),
                          child: CustomPaint(
                            size: const Size(124, 134),
                            painter: _MeshTrashBinPainter(
                              impactFlash: impactT > 0
                                  ? (1.0 - impactT * 3.0).clamp(0.0, 1.0)
                                  : 0.0,
                            ),
                          ),
                        ),
                      ),

                      // 직선 강속구 스피드 라인 + 모션 잔상 + 명중 충격파
                      CustomPaint(
                        size: Size(w, h),
                        painter: _FastballEffectsPainter(
                          throwT: rawThrowT,
                          easedThrowT: throwT,
                          impactT: impactT,
                          startY: startY,
                          targetY: targetY,
                          particles: _impactParticles,
                        ),
                      ),

                      // 직선 강속구 종이 뭉치 (다각형 주름 + 입체 음영)
                      if (ballOpacity > 0.01)
                        Positioned(
                          left: (w - baseBallSize) / 2,
                          top: ballY - baseBallSize / 2,
                          child: Opacity(
                            opacity: ballOpacity,
                            child: Transform.rotate(
                              angle: ballRotation,
                              child: CustomPaint(
                                size: Size.square(baseBallSize),
                                painter: _CrumpledPaperPainter(
                                  seed: 17,
                                  scuffIntensity: 0.0,
                                ),
                              ),
                            ),
                          ),
                        ),

                      // 초기 종이가 구겨지며 사라지는 전환 레이어
                      if (sheetOpacity > 0.01)
                        Opacity(
                          opacity: sheetOpacity,
                          child: Transform.scale(
                            scale: sheetScale,
                            child: _buildStaticNotepadSheet(),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }

  // ② 짓밟기 오버레이 (5초 동안 무제한 연타 + 즉각 반응 신발 밑창 + 진동)
  Widget _buildStompOverlay() {
    final squashY = (1.0 - (_stompCount * 0.08)).clamp(0.16, 1.0);
    final stretchX = (1.0 + (_stompCount * 0.07)).clamp(1.0, 1.85);
    final footAngle = _stompCount.isEven ? -0.24 : 0.16;
    final footOffsetX = _stompCount.isEven ? -8.0 : 8.0;

    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) => _triggerOneStomp(fromUser: true),
      child: AnimatedBuilder(
        animation: _stompImpactController,
        builder: (context, _) {
          final st = _stompImpactController.value;

          // 타격 직후 화면 흔들림 (0.16 ~ 0.62 구간)
          double shakeX = 0;
          double shakeY = 0;
          if (_stompCount > 0 && st >= 0.16 && st < 0.62) {
            final local = (st - 0.16) / 0.46;
            final decay = exp(-local * 5.0);
            shakeX = sin(local * pi * 7) * 10 * decay;
            shakeY = cos(local * pi * 5) * 7 * decay;
          }

          // 신발 낙하·압박·이탈 모션 (연타 시에도 항상 선명하게 보이도록 설계)
          double shoeScale = 1.55;
          double shoeOffsetY = -65;
          double shoeOpacity = 0.0;
          double shadowScale = 0.50;
          double shadowAlpha = 0.12;
          double shockwaveT = 0.0;

          if (_stompCount > 0 && _stompImpactController.isAnimating) {
            if (st < 0.18) {
              final p = Curves.easeOutCubic.transform(st / 0.18);
              shoeScale = 1.55 - 0.55 * p;
              shoeOffsetY = -65 * (1.0 - p);
              shoeOpacity = (0.65 + 0.35 * p).clamp(0.0, 1.0);
              shadowScale = 0.60 + 0.58 * p;
              shadowAlpha = 0.14 + 0.32 * p;
            } else if (st < 0.52) {
              final p = (st - 0.18) / 0.34;
              shoeScale = 1.0 - 0.05 * sin(p * pi);
              shoeOffsetY = 5.0 * sin(p * pi);
              shoeOpacity = 0.98;
              shadowScale = 1.18;
              shadowAlpha = 0.46;
              shockwaveT = p * 0.65;
            } else {
              final p = Curves.easeOut.transform((st - 0.52) / 0.48);
              shoeScale = 1.0 + 0.35 * p;
              shoeOffsetY = -55 * p;
              shoeOpacity = (0.98 * (1.0 - p)).clamp(0.0, 1.0);
              shadowScale = 1.18 - 0.50 * p;
              shadowAlpha = 0.46 * (1.0 - p);
              shockwaveT = (0.65 + 0.35 * p).clamp(0.0, 1.0);
            }
          }

          return Transform.translate(
            offset: Offset(shakeX, shakeY),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Container(
                width: double.infinity,
                height: double.infinity,
                decoration: BoxDecoration(
                  color: Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Colors.deepOrange.shade200,
                    width: 2,
                  ),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    // 상단 5초 카운트다운 + 누적 횟수 (ValueListenableBuilder로 부분 갱신)
                    Positioned(
                      top: 24,
                      left: 20,
                      right: 20,
                      child: ValueListenableBuilder<int>(
                        valueListenable: _stompRemainingMsNotifier,
                        builder: (context, remainingMs, _) {
                          final remainingSec = (remainingMs / 1000)
                              .toStringAsFixed(1);
                          final timeProgress = (remainingMs / _stompDurationMs)
                              .clamp(0.0, 1.0);
                          return Column(
                            children: [
                              Text(
                                _isStompFinished
                                    ? '완전 박살! (총 $_stompCount회)'
                                    : '5초 동안 화면을 마구 연타해서 밟으세요!',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.deepOrange,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                _isStompFinished
                                    ? '감정 쓰레기 처분 완료'
                                    : '$remainingSec초 남음 · $_stompCount회 짓밟음',
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.black54,
                                ),
                              ),
                              const SizedBox(height: 10),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: LinearProgressIndicator(
                                  value: timeProgress,
                                  minHeight: 6,
                                  backgroundColor: Colors.orange.shade100,
                                  valueColor:
                                      const AlwaysStoppedAnimation<Color>(
                                        Colors.deepOrange,
                                      ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),

                    // 바닥 그림자 + 충격파 + 찢긴 종이 파편
                    RepaintBoundary(
                      child: CustomPaint(
                        size: const Size(280, 280),
                        painter: _StompGroundPainter(
                          shadowScale: shadowScale,
                          shadowAlpha: shadowAlpha,
                          shockwaveT: shockwaveT,
                          scraps: _stompScraps,
                        ),
                      ),
                    ),

                    // 밟힐수록 납작해지고 밟힌 자국이 남는 다각형 종이 뭉치
                    AnimatedOpacity(
                      opacity: _isStompFinished ? 0.0 : 1.0,
                      duration: const Duration(milliseconds: 280),
                      child: Transform.scale(
                        scaleX: stretchX,
                        scaleY: squashY,
                        child: RepaintBoundary(
                          child: CustomPaint(
                            size: const Size(134, 134),
                            painter: _CrumpledPaperPainter(
                              seed: 31,
                              scuffIntensity: (_stompCount / 10).clamp(
                                0.0,
                                1.0,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),

                    // 위에서 내리찍히는 신발 밑창 패턴 실루엣 (좌우 번갈아 강타)
                    if (shoeOpacity > 0.01)
                      IgnorePointer(
                        child: Transform.translate(
                          offset: Offset(footOffsetX, shoeOffsetY),
                          child: Transform.scale(
                            scale: shoeScale,
                            child: Transform.rotate(
                              angle: footAngle,
                              child: Opacity(
                                opacity: shoeOpacity,
                                child: RepaintBoundary(
                                  child: CustomPaint(
                                    size: const Size(124, 240),
                                    painter: _ShoeSolePainter(),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  // ③ 불태우기 오버레이 (실제 노트 종이 하단부터 불규칙 연소 + 숯불·불티·재·연기)
  Widget _buildBurnOverlay() {
    return AnimatedBuilder(
      animation: _burnController,
      builder: (context, _) {
        final p = _burnController.value;
        return ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Container(
            width: double.infinity,
            height: double.infinity,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: [
                  const Color(0xFF1A120E),
                  const Color(0xFF28201D),
                  Colors.grey.shade800,
                ],
              ),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                // 하단부터 불규칙 파형으로 잘려 나가는 실제 노트 종이
                ClipPath(
                  clipper: _BurnPaperClipper(progress: p),
                  child: _buildStaticNotepadSheet(),
                ),
                // 그을음 + 붉은 숯불 경계선 + 불티/잿가루/연기 파티클
                CustomPaint(
                  painter: _BurnOverlayPainter(
                    progress: p,
                    particles: _burnParticles,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ============================================================================
// CustomPainters & Clippers (불태우기 / 강속구 / 짓밟기 리얼 연출)
// ============================================================================

/// 불규칙 연소 경계 Y좌표 계산 (Clipper와 Painter가 동일한 곡선 공유)
double _calcBurnEdgeY(double xRatio, double progress, double height) {
  final baseY = height * (1.06 - progress * 1.24);
  final centerDip = -sin(xRatio * pi) * 28.0 * sin(progress * pi);
  final wave1 = sin(xRatio * 10.5 + progress * 4.2) * 14.0;
  final wave2 = sin(xRatio * 25.0 - progress * 6.5) * 6.5;
  final wave3 = cos(xRatio * 47.0 + progress * 3.0) * 3.0;
  return baseY + centerDip + wave1 + wave2 + wave3;
}

class _BurnPaperClipper extends CustomClipper<Path> {
  final double progress;

  _BurnPaperClipper({required this.progress});

  @override
  Path getClip(Size size) {
    final path = Path()..moveTo(0, 0);
    path.lineTo(size.width, 0);

    const steps = 48;
    for (int i = steps; i >= 0; i--) {
      final xRatio = i / steps;
      final x = xRatio * size.width;
      final y = _calcBurnEdgeY(xRatio, progress, size.height);
      path.lineTo(x, y);
    }
    path.close();
    return path;
  }

  @override
  bool shouldReclip(_BurnPaperClipper oldClipper) =>
      oldClipper.progress != progress;
}

class _BurnOverlayPainter extends CustomPainter {
  final double progress;
  final List<_BurnParticle> particles;

  _BurnOverlayPainter({required this.progress, required this.particles});

  @override
  void paint(Canvas canvas, Size size) {
    const steps = 48;
    final edgePoints = <Offset>[];
    for (int i = 0; i <= steps; i++) {
      final xRatio = i / steps;
      final x = xRatio * size.width;
      final y = _calcBurnEdgeY(xRatio, progress, size.height);
      edgePoints.add(Offset(x, y));
    }

    // 1. 종이 위쪽 열기 그을음 띠
    final scorchPath = Path()..moveTo(edgePoints.first.dx, edgePoints.first.dy);
    for (final pt in edgePoints) {
      scorchPath.lineTo(pt.dx, pt.dy);
    }
    for (int i = edgePoints.length - 1; i >= 0; i--) {
      scorchPath.lineTo(edgePoints[i].dx, edgePoints[i].dy - 26);
    }
    scorchPath.close();

    final scorchPaint = Paint()
      ..color = const Color(0xFF3E2212).withValues(alpha: 0.42)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9);
    canvas.drawPath(scorchPath, scorchPaint);

    final edgePath = Path()..moveTo(edgePoints.first.dx, edgePoints.first.dy);
    for (int i = 1; i < edgePoints.length; i++) {
      edgePath.lineTo(edgePoints[i].dx, edgePoints[i].dy);
    }

    final burnFade = progress > 0.88
        ? ((1.0 - progress) / 0.12).clamp(0.0, 1.0)
        : 1.0;

    if (burnFade > 0.01) {
      // 2. 검게 탄 재 테두리
      canvas.save();
      canvas.translate(0, -4);
      final charPaint = Paint()
        ..color = const Color(0xFF1A1412).withValues(alpha: 0.92 * burnFade)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 9.0
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(edgePath, charPaint);
      canvas.restore();

      // 3. 붉은 숯불 광채
      final glowPaint = Paint()
        ..color = const Color(0xFFFF4500).withValues(alpha: 0.82 * burnFade)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 15.0
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10);
      canvas.drawPath(edgePath, glowPaint);

      // 4. 숯불 심지 라인
      final emberLinePaint = Paint()
        ..color = const Color(0xFFFF6D00).withValues(alpha: 0.96 * burnFade)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.2
        ..strokeCap = StrokeCap.round;
      canvas.drawPath(edgePath, emberLinePaint);

      // 5. 경계선 위 일렁이는 고열 핫스팟
      final hotPaint = Paint()
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5);
      for (int i = 1; i < edgePoints.length; i += 2) {
        final flicker = 0.5 + 0.5 * sin(progress * 38.0 + i * 1.9);
        hotPaint.color = Color.lerp(
          const Color(0xFFFF3D00),
          const Color(0xFFFFF176),
          flicker,
        )!.withValues(alpha: (0.55 + 0.45 * flicker) * burnFade);
        canvas.drawCircle(edgePoints[i], 2.2 + flicker * 2.6, hotPaint);
      }
    }

    // 6. 파티클 (연기 -> 잿가루 -> 불티)
    for (final pt in particles) {
      if (progress < pt.birthProgress) continue;
      final age = (progress - pt.birthProgress) / pt.lifeSpan;
      if (age < 0 || age > 1.0) continue;

      final spawnX = pt.xRatio * size.width;
      final spawnY = _calcBurnEdgeY(pt.xRatio, pt.birthProgress, size.height);
      final dx = sin(age * pi * pt.swayFreq + pt.xRatio * 10) * pt.swayAmp;
      final dy = -age * pt.riseDistance;
      final pos = Offset(spawnX + dx, spawnY + dy);

      final fadeIn = (age / 0.14).clamp(0.0, 1.0);
      final fadeOut = (1.0 - age).clamp(0.0, 1.0);
      final alpha = fadeIn * fadeOut;

      if (pt.type == _BurnParticleType.smoke) {
        final smokePaint = Paint()
          ..color = Colors.grey.shade400.withValues(alpha: alpha * 0.24)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12);
        canvas.drawCircle(pos, pt.size * (0.65 + age * 1.15), smokePaint);
      } else if (pt.type == _BurnParticleType.ash) {
        canvas.save();
        canvas.translate(pos.dx, pos.dy);
        canvas.rotate(age * pt.rotationSpeed);
        final ashPaint = Paint()
          ..color = Color.lerp(
            const Color(0xFF1F1B1A),
            Colors.grey.shade600,
            age,
          )!.withValues(alpha: alpha * 0.85);
        final r = pt.size * (1.0 - age * 0.35);
        final flake = Path()
          ..moveTo(-r, -r * 0.4)
          ..lineTo(r * 0.8, -r * 0.7)
          ..lineTo(r, r * 0.5)
          ..lineTo(-r * 0.5, r * 0.8)
          ..close();
        canvas.drawPath(flake, ashPaint);
        canvas.restore();
      } else {
        final emberGlow = Paint()
          ..color = const Color(0xFFFF5722).withValues(alpha: alpha * 0.7)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
        canvas.drawCircle(pos, pt.size * 1.6, emberGlow);

        final emberCore = Paint()
          ..color = Color.lerp(
            const Color(0xFFFFF59D),
            const Color(0xFFFF3D00),
            age,
          )!.withValues(alpha: alpha);
        canvas.drawCircle(pos, pt.size * (1.0 - age * 0.5), emberCore);
      }
    }
  }

  @override
  bool shouldRepaint(_BurnOverlayPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

/// 접힌 주름선과 입체 음영이 들어간 다각형 종이 뭉치 (경량 그림자 적용)
class _CrumpledPaperPainter extends CustomPainter {
  final int seed;
  final double scuffIntensity;

  _CrumpledPaperPainter({required this.seed, required this.scuffIntensity});

  @override
  void paint(Canvas canvas, Size size) {
    final rng = Random(seed);
    final cx = size.width / 2;
    final cy = size.height / 2;
    final radius = min(cx, cy) * 0.90;

    const vertexCount = 13;
    final outerPts = <Offset>[];
    for (int i = 0; i < vertexCount; i++) {
      final angle = (i / vertexCount) * pi * 2;
      final r = radius * (0.78 + rng.nextDouble() * 0.24);
      outerPts.add(Offset(cx + cos(angle) * r, cy + sin(angle) * r));
    }

    final outerPath = Path()..moveTo(outerPts.first.dx, outerPts.first.dy);
    for (int i = 1; i < outerPts.length; i++) {
      outerPath.lineTo(outerPts[i].dx, outerPts[i].dy);
    }
    outerPath.close();

    // 경량 입체 그림자 (블러 없이 부드럽게 처리해 연타 프레임 유지)
    canvas.save();
    canvas.translate(3, 5);
    canvas.drawPath(
      outerPath,
      Paint()..color = Colors.black.withValues(alpha: 0.16),
    );
    canvas.restore();

    final basePaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.35, -0.35),
        radius: 1.05,
        colors: [
          Color.lerp(
            const Color(0xFFFAFAFA),
            const Color(0xFFD7CCC8),
            scuffIntensity,
          )!,
          Color.lerp(
            const Color(0xFFE4E4E7),
            const Color(0xFFA1887F),
            scuffIntensity,
          )!,
          Color.lerp(
            const Color(0xFFBDBDC2),
            const Color(0xFF795548),
            scuffIntensity,
          )!,
        ],
        stops: const [0.0, 0.58, 1.0],
      ).createShader(Rect.fromCircle(center: Offset(cx, cy), radius: radius));
    canvas.drawPath(outerPath, basePaint);

    canvas.save();
    canvas.clipPath(outerPath);
    final innerCenters = [
      Offset(cx - radius * 0.24, cy - radius * 0.16),
      Offset(cx + radius * 0.26, cy - radius * 0.10),
      Offset(cx + radius * 0.04, cy + radius * 0.26),
    ];

    final facetColors = [
      Colors.white.withValues(alpha: 0.45),
      Colors.black.withValues(alpha: 0.08),
      Colors.black.withValues(alpha: 0.14),
    ];

    for (int i = 0; i < outerPts.length; i++) {
      final p1 = outerPts[i];
      final p2 = outerPts[(i + 1) % outerPts.length];
      final hub = innerCenters[i % innerCenters.length];
      final tri = Path()
        ..moveTo(hub.dx, hub.dy)
        ..lineTo(p1.dx, p1.dy)
        ..lineTo(p2.dx, p2.dy)
        ..close();
      canvas.drawPath(
        tri,
        Paint()..color = facetColors[i % facetColors.length],
      );
    }

    final creaseDark = Paint()
      ..color = Colors.black.withValues(alpha: 0.26)
      ..strokeWidth = 1.3
      ..style = PaintingStyle.stroke;
    final creaseLight = Paint()
      ..color = Colors.white.withValues(alpha: 0.65)
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;

    for (int i = 0; i < outerPts.length; i += 2) {
      final hub = innerCenters[i % innerCenters.length];
      canvas.drawLine(hub, outerPts[i], creaseDark);
      canvas.drawLine(
        hub + const Offset(1, 1),
        outerPts[i] + const Offset(1, 1),
        creaseLight,
      );
    }
    canvas.drawLine(innerCenters[0], innerCenters[1], creaseDark);
    canvas.drawLine(innerCenters[1], innerCenters[2], creaseDark);
    canvas.drawLine(innerCenters[2], innerCenters[0], creaseDark);

    final inkPaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.22)
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(cx - radius * 0.35, cy - radius * 0.25),
      Offset(cx + radius * 0.18, cy - radius * 0.12),
      inkPaint,
    );
    canvas.drawLine(
      Offset(cx - radius * 0.28, cy + radius * 0.08),
      Offset(cx + radius * 0.30, cy - radius * 0.04),
      inkPaint,
    );
    canvas.drawLine(
      Offset(cx - radius * 0.16, cy + radius * 0.30),
      Offset(cx + radius * 0.22, cy + radius * 0.22),
      inkPaint,
    );

    if (scuffIntensity > 0.05) {
      final scuffPaint = Paint()
        ..color = Colors.black.withValues(alpha: scuffIntensity * 0.34)
        ..strokeWidth = 4.0
        ..strokeCap = StrokeCap.round;
      for (int i = -2; i <= 2; i++) {
        final y = cy + i * radius * 0.22;
        canvas.drawLine(
          Offset(cx - radius * 0.45, y - 5),
          Offset(cx + radius * 0.45, y + 5),
          scuffPaint,
        );
      }
    }
    canvas.restore();

    canvas.drawPath(
      outerPath,
      Paint()
        ..color = Colors.grey.shade600
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_CrumpledPaperPainter oldDelegate) =>
      oldDelegate.seed != seed || oldDelegate.scuffIntensity != scuffIntensity;
}

/// 철제 망사 쓰레기통
class _MeshTrashBinPainter extends CustomPainter {
  final double impactFlash;

  _MeshTrashBinPainter({required this.impactFlash});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final topLeft = Offset(w * 0.08, h * 0.12);
    final topRight = Offset(w * 0.92, h * 0.12);
    final botLeft = Offset(w * 0.22, h * 0.92);
    final botRight = Offset(w * 0.78, h * 0.92);

    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w * 0.5, h * 0.94),
        width: w * 0.72,
        height: 16,
      ),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.22)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );

    final bodyPath = Path()
      ..moveTo(topLeft.dx, topLeft.dy)
      ..lineTo(topRight.dx, topRight.dy)
      ..lineTo(botRight.dx, botRight.dy)
      ..lineTo(botLeft.dx, botLeft.dy)
      ..close();

    final bodyPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          const Color(0xFF37474F),
          const Color(0xFF546E7A),
          const Color(0xFF263238),
        ],
      ).createShader(Rect.fromLTWH(0, 0, w, h));
    canvas.drawPath(bodyPath, bodyPaint);

    canvas.save();
    canvas.clipPath(bodyPath);
    final meshPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.24)
      ..strokeWidth = 1.2;
    for (double x = -h; x < w + h; x += 12) {
      canvas.drawLine(Offset(x, 0), Offset(x + h * 0.7, h), meshPaint);
      canvas.drawLine(Offset(x, h), Offset(x + h * 0.7, 0), meshPaint);
    }
    canvas.restore();

    final rimRect = Rect.fromCenter(
      center: Offset(w * 0.5, h * 0.12),
      width: w * 0.84,
      height: 22,
    );
    canvas.drawOval(rimRect, Paint()..color = const Color(0xFF1C262B));

    final rimColor = Color.lerp(
      const Color(0xFF263238),
      Colors.deepOrange,
      impactFlash,
    )!;

    final framePaint = Paint()
      ..color = rimColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2;
    canvas.drawLine(topLeft, botLeft, framePaint);
    canvas.drawLine(topRight, botRight, framePaint);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w * 0.5, h * 0.92),
        width: w * 0.56,
        height: 11,
      ),
      Paint()..color = const Color(0xFF263238),
    );
    canvas.drawOval(rimRect, framePaint..strokeWidth = 4.0);
  }

  @override
  bool shouldRepaint(_MeshTrashBinPainter oldDelegate) =>
      oldDelegate.impactFlash != impactFlash;
}

/// 강속구 직선 잔상·스피드 라인·명중 충격파
class _FastballEffectsPainter extends CustomPainter {
  final double throwT;
  final double easedThrowT;
  final double impactT;
  final double startY;
  final double targetY;
  final List<_BurstParticle> particles;

  _FastballEffectsPainter({
    required this.throwT,
    required this.easedThrowT,
    required this.impactT,
    required this.startY,
    required this.targetY,
    required this.particles,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;

    if (throwT > 0.02 && impactT < 0.15) {
      final trailFade = impactT > 0 ? (1.0 - impactT / 0.15) : 1.0;

      for (int i = 1; i <= 5; i++) {
        final ghostT = (easedThrowT - i * 0.11).clamp(0.0, 1.0);
        if (ghostT <= 0.0) continue;
        final gy = startY + (targetY - startY) * ghostT;
        final gr = (52 - 30 * ghostT) * (1.0 - i * 0.07);
        final alpha = (0.28 - i * 0.048).clamp(0.0, 1.0) * trailFade;
        canvas.drawCircle(
          Offset(cx, gy),
          gr,
          Paint()
            ..color = Colors.grey.shade400.withValues(alpha: alpha)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
        );
      }

      final curY = startY + (targetY - startY) * easedThrowT;
      final streakPaint = Paint()
        ..color = Colors.deepOrange.withValues(alpha: 0.45 * trailFade)
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round;

      for (final dx in [-36.0, -18.0, 18.0, 36.0]) {
        final len = 42.0 + (dx.abs() < 25 ? 24.0 : 0.0);
        canvas.drawLine(
          Offset(cx + dx, (curY - len).clamp(startY * 0.5, curY)),
          Offset(cx + dx * 0.72, curY),
          streakPaint,
        );
      }
    }

    if (impactT > 0.0) {
      final p = Curves.easeOut.transform(impactT);
      final fade = (1.0 - p).clamp(0.0, 1.0);
      final impactCenter = Offset(cx, targetY);

      canvas.drawCircle(
        impactCenter,
        18 + p * 92,
        Paint()
          ..color = Colors.deepOrange.withValues(alpha: fade * 0.7)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.0 * fade,
      );
      canvas.drawCircle(
        impactCenter,
        10 + p * 60,
        Paint()
          ..color = Colors.orangeAccent.withValues(alpha: fade * 0.5)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0 * fade,
      );

      for (final pt in particles) {
        final dist = pt.distance * p;
        final pos = Offset(
          impactCenter.dx + cos(pt.angle) * dist,
          impactCenter.dy + sin(pt.angle) * dist * 0.65 - p * 18,
        );
        canvas.drawCircle(
          pos,
          pt.size * (1.0 - p * 0.4),
          Paint()..color = Colors.grey.shade500.withValues(alpha: fade * 0.85),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_FastballEffectsPainter oldDelegate) =>
      oldDelegate.throwT != throwT || oldDelegate.impactT != impactT;
}

/// 신발 밑창 패턴 실루엣
class _ShoeSolePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final solePath = Path()
      ..moveTo(w * 0.48, h * 0.03)
      ..cubicTo(w * 0.82, h * 0.03, w * 0.94, h * 0.22, w * 0.88, h * 0.44)
      ..cubicTo(w * 0.84, h * 0.56, w * 0.72, h * 0.60, w * 0.74, h * 0.72)
      ..cubicTo(w * 0.78, h * 0.86, w * 0.72, h * 0.97, w * 0.48, h * 0.97)
      ..cubicTo(w * 0.24, h * 0.97, w * 0.20, h * 0.85, w * 0.25, h * 0.70)
      ..cubicTo(w * 0.28, h * 0.58, w * 0.16, h * 0.52, w * 0.13, h * 0.36)
      ..cubicTo(w * 0.10, h * 0.16, w * 0.22, h * 0.03, w * 0.48, h * 0.03)
      ..close();

    canvas.drawPath(
      solePath,
      Paint()..color = const Color(0xFF1F2328).withValues(alpha: 0.92),
    );

    canvas.save();
    canvas.clipPath(solePath);

    final groovePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.24)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round;

    for (double y = h * 0.14; y <= h * 0.50; y += h * 0.075) {
      final chevron = Path()
        ..moveTo(w * 0.14, y)
        ..lineTo(w * 0.50, y + h * 0.035)
        ..lineTo(w * 0.88, y);
      canvas.drawPath(chevron, groovePaint);
    }

    canvas.drawRect(
      Rect.fromCenter(
        center: Offset(w * 0.50, h * 0.61),
        width: w * 0.38,
        height: h * 0.06,
      ),
      Paint()..color = Colors.white.withValues(alpha: 0.14),
    );

    for (double y = h * 0.72; y <= h * 0.90; y += h * 0.065) {
      canvas.drawLine(
        Offset(w * 0.24, y),
        Offset(w * 0.74, y),
        groovePaint..strokeWidth = 4.0,
      );
    }
    canvas.restore();

    canvas.drawPath(
      solePath,
      Paint()
        ..color = Colors.black
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// 짓밟기 바닥 그림자 (그라데이션 기반으로 블러 부하 제거) + 충격파 + 파편
class _StompGroundPainter extends CustomPainter {
  final double shadowScale;
  final double shadowAlpha;
  final double shockwaveT;
  final List<_BurstParticle> scraps;

  _StompGroundPainter({
    required this.shadowScale,
    required this.shadowAlpha,
    required this.shockwaveT,
    required this.scraps,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);

    // MaskFilter.blur 대신 RadialGradient를 사용해 연타 시에도 60fps 유지
    final shadowRect = Rect.fromCenter(
      center: center + const Offset(0, 14),
      width: 175 * shadowScale,
      height: 125 * shadowScale,
    );
    canvas.drawOval(
      shadowRect,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.black.withValues(alpha: shadowAlpha),
            Colors.black.withValues(alpha: shadowAlpha * 0.45),
            Colors.transparent,
          ],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(shadowRect),
    );

    if (shockwaveT > 0.0) {
      final fade = (1.0 - shockwaveT).clamp(0.0, 1.0);
      canvas.drawOval(
        Rect.fromCenter(
          center: center + const Offset(0, 8),
          width: 90 + shockwaveT * 180,
          height: 55 + shockwaveT * 110,
        ),
        Paint()
          ..color = Colors.deepOrange.withValues(alpha: fade * 0.65)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.5 * fade,
      );

      for (final scrap in scraps) {
        final dist = scrap.distance * shockwaveT;
        final pos = Offset(
          center.dx + cos(scrap.angle) * dist,
          center.dy + sin(scrap.angle) * dist * 0.72,
        );
        canvas.save();
        canvas.translate(pos.dx, pos.dy);
        canvas.rotate(scrap.rotation + shockwaveT * 4.0);
        canvas.drawRect(
          Rect.fromCenter(
            center: Offset.zero,
            width: scrap.size * 1.4,
            height: scrap.size * 0.8,
          ),
          Paint()..color = Colors.grey.shade400.withValues(alpha: fade * 0.9),
        );
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(_StompGroundPainter oldDelegate) =>
      oldDelegate.shadowScale != shadowScale ||
      oldDelegate.shadowAlpha != shadowAlpha ||
      oldDelegate.shockwaveT != shockwaveT;
}
