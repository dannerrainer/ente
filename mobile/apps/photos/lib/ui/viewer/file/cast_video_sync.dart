import "dart:async";

import "package:native_video_player/native_video_player.dart";
import "package:photos/models/file/file.dart";
import "package:photos/services/local_cast_service.dart";

/// While the TV shows [file], the phone player is a muted remote control:
/// its play, pause and seek go to the TV.
class CastVideoSync {
  final NativeVideoPlayerController _controller;
  final EnteFile _file;
  final Future<void> Function() _restoreVolume;
  final _cast = LocalCastService.instance;
  late final StreamSubscription<PlaybackEvent> _events;
  Timer? _seekTimer;
  bool _isActive = false;
  bool _isTvPlaying = false;
  Duration _lastPosition = Duration.zero;
  final _sinceLastPosition = Stopwatch();

  // A position change larger than the playback time since the last change is a seek.
  static const _seekThreshold = Duration(milliseconds: 1500);

  CastVideoSync(this._controller, this._file, this._restoreVolume) {
    _events = _controller.events.listen(_onEvent);
    _cast.shownTag.addListener(_onShownTagChanged);
    _onShownTagChanged();
  }

  void dispose() {
    _cast.shownTag.removeListener(_onShownTagChanged);
    _events.cancel().ignore();
    _seekTimer?.cancel();
  }

  void _onShownTagChanged() {
    final isActive = _cast.shownTag.value == _file.tag;
    if (isActive == _isActive) return;
    _isActive = isActive;
    _seekTimer?.cancel();
    if (isActive) {
      // The TV starts the video from the beginning when it loads it.
      _isTvPlaying = true;
      unawaited(_startWithTv());
    } else {
      unawaited(_restoreVolume());
    }
  }

  Future<void> _startWithTv() async {
    _lastPosition = Duration.zero;
    _sinceLastPosition.reset();
    await _controller.setVolume(0);
    await _controller.seekTo(Duration.zero);
    await _controller.play();
  }

  void _onEvent(PlaybackEvent event) {
    if (!_isActive) return;
    if (event is PlaybackStatusChangedEvent) _sinceLastPosition.reset();
    switch (event) {
      case PlaybackStatusChangedEvent(status: PlaybackStatus.playing)
          when !_isTvPlaying:
        _isTvPlaying = true;
        _cast.seek(_controller.playbackPosition);
        _cast.play();
      // A stop comes from a load or the video end, not from the user.
      case PlaybackStatusChangedEvent(status: PlaybackStatus.paused)
          when _isTvPlaying:
        _isTvPlaying = false;
        _cast.pause();
      case PlaybackPositionChangedEvent():
        _onPositionChanged(
          Duration(milliseconds: event.positionInMilliseconds),
        );
      case VolumeChangedEvent(volume: > 0):
        _controller.setVolume(0).ignore();
      default:
    }
  }

  void _onPositionChanged(Duration position) {
    final isPlaying = _controller.playbackStatus == PlaybackStatus.playing;
    final expected =
        _lastPosition +
        (isPlaying ? _sinceLastPosition.elapsed : Duration.zero);
    _lastPosition = position;
    _sinceLastPosition
      ..reset()
      ..start();
    if ((position - expected).abs() < _seekThreshold) return;
    // Dragging the seek bar sends many positions. Only the last one goes to the TV.
    _seekTimer?.cancel();
    _seekTimer = Timer(const Duration(milliseconds: 300), () {
      if (_isActive) _cast.seek(_controller.playbackPosition);
    });
  }
}
