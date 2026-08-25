import 'dart:async';

import 'package:better_player_plus/better_player_plus.dart';
import 'package:flutter/material.dart';

void main() {
  runApp(const VideoPlayerApp());
}

class VideoPlayerApp extends StatelessWidget {
  const VideoPlayerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Live TV Player',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.red),
        useMaterial3: true,
      ),
      home: const VideoPlayerPage(),
    );
  }
}

class VideoPlayerPage extends StatefulWidget {
  const VideoPlayerPage({super.key});

  @override
  State<VideoPlayerPage> createState() => _VideoPlayerPageState();
}

class _VideoPlayerPageState extends State<VideoPlayerPage> {
  final TextEditingController _urlController = TextEditingController();
  final TextEditingController _licenseUrlController = TextEditingController();

  late final BetterPlayerController _playerController;
  String _status = 'Enter Live DASH and Widevine license URLs to start';
  bool _isLoading = false;
  bool _hasError = false;

  @override
  void initState() {
    super.initState();
    _playerController = BetterPlayerController(
      BetterPlayerConfiguration(
        autoPlay: true,
        autoDispose: false,
        aspectRatio: 16 / 9,
        fit: BoxFit.contain,
        allowedScreenSleep: false,
        handleLifecycle: true,
        eventListener: _onPlayerEvent,
        controlsConfiguration: BetterPlayerControlsConfiguration(
          playerTheme: BetterPlayerTheme.custom,
          customControlsBuilder: (controller, onControlsVisibilityChanged, _) =>
              LiveTimeShiftControls(
                controller: controller,
                onControlsVisibilityChanged: onControlsVisibilityChanged,
              ),
        ),
      ),
    );
  }

  void _onPlayerEvent(BetterPlayerEvent event) {
    if (!mounted) return;

    final eventType = event.betterPlayerEventType;

    setState(() {
      switch (eventType) {
        case BetterPlayerEventType.setupDataSource:
          _status = 'Loading live channel...';
        case BetterPlayerEventType.initialized:
          _status = 'Live channel ready';
          _isLoading = false;
        case BetterPlayerEventType.play:
          _status = 'Playing live';
          _isLoading = false;
        case BetterPlayerEventType.pause:
          _status = 'Paused';
        case BetterPlayerEventType.bufferingStart:
          _status = 'Buffering...';
        case BetterPlayerEventType.bufferingEnd:
          _status = 'Playing live';
          _isLoading = false;
        case BetterPlayerEventType.exception:
          _status =
              'Error: ${event.parameters?['exception'] ?? 'Unable to play live channel'}';
          _isLoading = false;
          _hasError = true;
        default:
          return;
      }
    });
  }

  Future<void> _loadVideo() async {
    final url = _urlController.text.trim();
    final licenseUrl = _licenseUrlController.text.trim();

    if (url.isEmpty) {
      setState(() {
        _status = 'Live DASH Stream URL is required';
        _hasError = true;
      });
      return;
    }

    if (licenseUrl.isEmpty) {
      setState(() {
        _status = 'Widevine License Server URL is required';
        _hasError = true;
      });
      return;
    }

    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _isLoading = true;
      _hasError = false;
      _status = 'Loading live channel...';
    });

    try {
      final dataSource = BetterPlayerDataSource.network(
        url,
        liveStream: true,
        videoFormat: BetterPlayerVideoFormat.dash,
        drmConfiguration: BetterPlayerDrmConfiguration(
          drmType: BetterPlayerDrmType.widevine,
          licenseUrl: licenseUrl,
          headers: const <String, String>{
            'Content-Type': 'application/octet-stream',
          },
        ),
      );
      await _playerController.setupDataSource(dataSource);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _hasError = true;
        _status = 'Error: $error';
      });
    }
  }

  @override
  void dispose() {
    _playerController.dispose(forceDispose: true);
    _urlController.dispose();
    _licenseUrlController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Live TV Player')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: ColoredBox(
              color: Colors.black,
              child: BetterPlayer(controller: _playerController),
            ),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _urlController,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              labelText: 'Live DASH Stream URL',
              hintText: 'https://example.com/stream.mpd',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _licenseUrlController,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              labelText: 'Widevine License Server URL',
              hintText: 'https://example.com/widevine/license',
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _isLoading ? null : _loadVideo,
            icon: _isLoading
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.live_tv),
            label: Text(_isLoading ? 'Loading...' : 'Play live TV'),
          ),
          const SizedBox(height: 12),
          Text(
            _status,
            style: TextStyle(
              color: _hasError ? Theme.of(context).colorScheme.error : null,
            ),
          ),
        ],
      ),
    );
  }
}

class LiveTimeShiftControls extends StatefulWidget {
  const LiveTimeShiftControls({
    required this.controller,
    required this.onControlsVisibilityChanged,
    super.key,
  });

  final BetterPlayerController controller;
  final void Function(bool visible) onControlsVisibilityChanged;

  @override
  State<LiveTimeShiftControls> createState() => _LiveTimeShiftControlsState();
}

class _LiveTimeShiftControlsState extends State<LiveTimeShiftControls> {
  static const _liveEdgeThreshold = Duration(seconds: 3);
  static const _liveSeekSafetyOffset = Duration(seconds: 1);

  Timer? _hideTimer;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  double? _dragPositionMs;
  bool _controlsVisible = true;
  bool _isDragging = false;
  bool _isBuffering = false;
  bool _isPlaying = false;
  bool _resumeAfterDrag = false;
  late bool _needsInitialLiveSeek;

  bool get _canTimeShift => _duration.inMilliseconds > 0;

  @override
  void initState() {
    super.initState();
    final value = widget.controller.videoPlayerController?.value;
    final duration = value?.duration;
    _position = value?.position ?? Duration.zero;
    _duration = duration != null && duration.inMilliseconds > 0
        ? duration
        : Duration.zero;
    _isPlaying = value?.isPlaying ?? false;
    _isBuffering = value?.isBuffering ?? false;
    _needsInitialLiveSeek = value?.initialized != true;
    widget.controller.addEventsListener(_onPlayerEvent);
    _startHideTimer();
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    widget.controller.removeEventsListener(_onPlayerEvent);
    super.dispose();
  }

  void _onPlayerEvent(BetterPlayerEvent event) {
    if (!mounted) return;

    final eventType = event.betterPlayerEventType;
    if (eventType == BetterPlayerEventType.progress) {
      final progress = event.parameters?['progress'];
      final duration = event.parameters?['duration'];
      if (progress is! Duration || duration is! Duration) return;

      final hasDuration = duration.inMilliseconds > 0;
      final shouldStartAtLive = _needsInitialLiveSeek && hasDuration;
      setState(() {
        if (!_isDragging) {
          _position = progress;
        }
        _duration = hasDuration ? duration : Duration.zero;
        if (shouldStartAtLive) {
          _needsInitialLiveSeek = false;
        }
      });

      if (shouldStartAtLive) {
        unawaited(_goLive(ensurePlaying: true));
      }
      return;
    }

    setState(() {
      switch (eventType) {
        case BetterPlayerEventType.setupDataSource:
          _position = Duration.zero;
          _duration = Duration.zero;
          _dragPositionMs = null;
          _needsInitialLiveSeek = true;
        case BetterPlayerEventType.play:
          _isPlaying = true;
        case BetterPlayerEventType.pause:
          _isPlaying = false;
        case BetterPlayerEventType.bufferingStart:
          _isBuffering = true;
        case BetterPlayerEventType.bufferingEnd:
          _isBuffering = false;
        default:
          return;
      }
    });
  }

  void _startHideTimer() {
    _hideTimer?.cancel();
    if (!_controlsVisible || _isDragging) return;
    _hideTimer = Timer(const Duration(seconds: 4), () {
      if (!mounted) return;
      _setControlsVisible(false);
    });
  }

  void _setControlsVisible(bool visible) {
    if (_controlsVisible == visible) {
      if (visible) _startHideTimer();
      return;
    }

    setState(() => _controlsVisible = visible);
    widget.onControlsVisibilityChanged(visible);
    if (visible) {
      _startHideTimer();
    } else {
      _hideTimer?.cancel();
    }
  }

  void _toggleControls() => _setControlsVisible(!_controlsVisible);

  Future<void> _togglePlayPause() async {
    _setControlsVisible(true);
    if (widget.controller.isPlaying() ?? false) {
      await widget.controller.pause();
    } else {
      await widget.controller.play();
    }
  }

  Future<void> _seekTo(double positionMs) async {
    if (!_canTimeShift) return;

    final durationMs = _duration.inMilliseconds;
    final targetMs = positionMs.round().clamp(0, durationMs);
    final target = Duration(milliseconds: targetMs);
    setState(() {
      _position = target;
      _dragPositionMs = null;
      _isDragging = false;
    });

    await widget.controller.seekTo(target);
    if (!mounted) return;
    if (_resumeAfterDrag) {
      await widget.controller.play();
      if (!mounted) return;
    }
    _resumeAfterDrag = false;
    _startHideTimer();
  }

  Future<void> _goLive({bool ensurePlaying = true}) async {
    if (!_canTimeShift) return;

    final safeTarget = _duration > _liveSeekSafetyOffset
        ? _duration - _liveSeekSafetyOffset
        : _duration;
    setState(() {
      _position = safeTarget;
      _dragPositionMs = null;
      _isDragging = false;
    });
    await widget.controller.seekTo(safeTarget);
    if (!mounted) return;
    if (ensurePlaying && !(widget.controller.isPlaying() ?? false)) {
      await widget.controller.play();
      if (!mounted) return;
    }
    _startHideTimer();
  }

  void _onDragStart(double value) {
    _hideTimer?.cancel();
    _resumeAfterDrag = widget.controller.isPlaying() ?? false;
    if (_resumeAfterDrag) {
      unawaited(widget.controller.pause());
    }
    setState(() {
      _isDragging = true;
      _dragPositionMs = value;
    });
  }

  void _toggleFullScreen() {
    if (widget.controller.isFullScreen) {
      widget.controller.exitFullScreen();
    } else {
      widget.controller.enterFullScreen();
    }
    if (mounted) setState(() {});
  }

  String _formatDuration(Duration duration) {
    final totalSeconds = duration.inSeconds.abs();
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    final minuteText = minutes.toString().padLeft(2, '0');
    final secondText = seconds.toString().padLeft(2, '0');

    if (hours > 0) {
      return '${hours.toString().padLeft(2, '0')}:$minuteText:$secondText';
    }
    return '$minuteText:$secondText';
  }

  Widget _buildControlPanel() {
    final durationMs = _duration.inMilliseconds.toDouble();
    final currentPositionMs =
        _dragPositionMs ?? _position.inMilliseconds.toDouble();
    final sliderValue = durationMs > 0
        ? currentPositionMs.clamp(0.0, durationMs).toDouble()
        : 0.0;
    final shownBehind = durationMs > 0
        ? Duration(milliseconds: (durationMs - sliderValue).round())
        : Duration.zero;
    final shownAtLive = shownBehind <= _liveEdgeThreshold;

    return ColoredBox(
      color: Colors.black.withValues(alpha: 0.72),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 2, 8, 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                activeTrackColor: Colors.red,
                inactiveTrackColor: Colors.white38,
                thumbColor: Colors.red,
                overlayColor: Colors.red.withValues(alpha: 0.2),
                trackHeight: 3,
              ),
              child: Slider(
                min: 0,
                max: durationMs > 0 ? durationMs : 1,
                value: sliderValue,
                onChangeStart: _canTimeShift ? _onDragStart : null,
                onChanged: _canTimeShift
                    ? (value) => setState(() => _dragPositionMs = value)
                    : null,
                onChangeEnd: _canTimeShift ? _seekTo : null,
              ),
            ),
            Row(
              children: [
                IconButton(
                  tooltip: _isPlaying ? 'Pause' : 'Play',
                  onPressed: _togglePlayPause,
                  color: Colors.white,
                  icon: Icon(_isPlaying ? Icons.pause : Icons.play_arrow),
                ),
                Text(
                  !_canTimeShift
                      ? 'DVR unavailable'
                      : shownAtLive
                      ? 'LIVE'
                      : '-${_formatDuration(shownBehind)}',
                  style: TextStyle(
                    color: shownAtLive ? Colors.red : Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Go Live',
                  onPressed: _canTimeShift && !shownAtLive ? _goLive : null,
                  color: Colors.red,
                  disabledColor: Colors.white38,
                  icon: const Icon(Icons.live_tv),
                ),
                IconButton(
                  tooltip: widget.controller.isFullScreen
                      ? 'Exit full screen'
                      : 'Full screen',
                  onPressed: _toggleFullScreen,
                  color: Colors.white,
                  icon: Icon(
                    widget.controller.isFullScreen
                        ? Icons.fullscreen_exit
                        : Icons.fullscreen,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget controls = Align(
      alignment: Alignment.bottomCenter,
      child: _buildControlPanel(),
    );
    if (widget.controller.isFullScreen) {
      controls = SafeArea(top: false, child: controls);
    }

    return Positioned.fill(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _toggleControls,
        child: Stack(
          children: [
            IgnorePointer(
              ignoring: !_controlsVisible,
              child: AnimatedOpacity(
                opacity: _controlsVisible ? 1 : 0,
                duration: const Duration(milliseconds: 200),
                child: controls,
              ),
            ),
            if (_isBuffering)
              const Center(
                child: CircularProgressIndicator(color: Colors.white),
              ),
          ],
        ),
      ),
    );
  }
}
