import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

/// Streams ONE idle video from its https link (billing_cafe
/// `phase_plan/tv_idle_videos.md`). A plain `VideoPlayerController.networkUrl`,
/// nothing saved on the TV.
///
/// With [loop] true (the Admin saved only one video) the same player repeats
/// the video by itself and never reports [onEnded], so the TV's video decoder
/// is opened once and kept. With [loop] false it plays the video once and
/// reports back exactly once: [onEnded] at the end, or [onError] with a reason
/// (bad link, unsupported file, or not playing after [stallTimeout]).
/// [onStarted] fires when the first frame plays, so the loop can hide the logo.
///
/// 1.0.10 (bug: a low-end TV box played once, then only the logo): Flutter
/// creates the next player BEFORE it disposes the old one, so for a moment two
/// players want the hardware decoder and the box gave the new one nothing.
/// [DecoderHandoff] makes a new player wait until the old one is released.
typedef IdleVideoPlayerBuilder = Widget Function({
  Key? key,
  required String url,
  required bool sound,
  required bool loop,
  required VoidCallback onStarted,
  required VoidCallback onEnded,
  required void Function(String reason) onError,
});

Widget buildIdleVideoPlayer({
  Key? key,
  required String url,
  required bool sound,
  required bool loop,
  required VoidCallback onStarted,
  required VoidCallback onEnded,
  required void Function(String reason) onError,
}) =>
    IdleVideoPlayer(
      key: key,
      url: url,
      sound: sound,
      loop: loop,
      onStarted: onStarted,
      onEnded: onEnded,
      onError: onError,
    );

/// One video decoder at a time: a player that is closing hands over to the
/// next one only when its controller is fully released.
class DecoderHandoff {
  DecoderHandoff({this.maxWait = const Duration(seconds: 3)});

  /// Never wait longer than this (a release that hangs must not freeze the loop).
  final Duration maxWait;
  Future<void> _released = Future<void>.value();

  /// Completes when the previous player has released its decoder (or after [maxWait]).
  Future<void> waitTurn() => _released.timeout(maxWait, onTimeout: () {});

  /// A player is closing; [release] completes when its decoder is free.
  void releasing(Future<void> release) {
    _released = release.catchError((Object _) {});
  }
}

/// Shared by every idle video player in the app (there is only ever one on screen).
final DecoderHandoff idleVideoDecoder = DecoderHandoff();

class IdleVideoPlayer extends StatefulWidget {
  const IdleVideoPlayer({
    super.key,
    required this.url,
    required this.sound,
    required this.loop,
    required this.onStarted,
    required this.onEnded,
    required this.onError,
    this.stallTimeout = const Duration(seconds: 20),
  });

  final String url;
  final bool sound;
  final bool loop;
  final VoidCallback onStarted;
  final VoidCallback onEnded;
  final void Function(String reason) onError;
  final Duration stallTimeout;

  @override
  State<IdleVideoPlayer> createState() => _IdleVideoPlayerState();
}

class _IdleVideoPlayerState extends State<IdleVideoPlayer> {
  VideoPlayerController? _controller; // null until the previous player let go
  Timer? _stallTimer;
  bool _started = false;
  bool _reported = false; // onEnded / onError, at most once
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    await idleVideoDecoder.waitTurn();
    if (_disposed) return;
    if (kDebugMode) debugPrint('[TV] idle video player created: ${widget.url.split('/').last}');
    final controller = VideoPlayerController.networkUrl(Uri.parse(widget.url));
    _controller = controller;
    controller
      ..setLooping(widget.loop)
      ..setVolume(widget.sound ? 1.0 : 0.0)
      ..addListener(_onTick);
    // A link that answers but never starts (codec the box can't play, stalled
    // connection) must not freeze the loop on this video.
    _stallTimer = Timer(widget.stallTimeout, () {
      if (!_started) _report(() => widget.onError('not playing after ${widget.stallTimeout.inSeconds} s'));
    });
    try {
      await controller.initialize();
      if (_disposed) return;
      await controller.play();
      if (mounted) setState(() {});
    } catch (e) {
      _report(() => widget.onError('could not open: $e'));
    }
  }

  @override
  void didUpdateWidget(covariant IdleVideoPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    final c = _controller;
    if (c == null) return; // _open() reads widget.* when it gets its turn
    // Sound switched in the admin panel: change the volume, never restart.
    if (oldWidget.sound != widget.sound) c.setVolume(widget.sound ? 1.0 : 0.0);
    // Admin went from one video to several (or back): stop / start repeating.
    if (oldWidget.loop != widget.loop) c.setLooping(widget.loop);
  }

  void _onTick() {
    final c = _controller;
    if (!mounted || c == null) return;
    final value = c.value;
    if (value.hasError) {
      _report(() => widget.onError(value.errorDescription ?? 'playback error'));
      return;
    }
    if (!_started && value.isPlaying && value.position > Duration.zero) {
      _started = true;
      _stallTimer?.cancel();
      widget.onStarted();
    }
    if (!widget.loop &&
        value.isInitialized &&
        value.duration > Duration.zero &&
        (value.isCompleted || value.position >= value.duration)) {
      _report(widget.onEnded);
    }
  }

  void _report(VoidCallback callback) {
    if (_reported || _disposed) return;
    _reported = true;
    _stallTimer?.cancel();
    callback();
  }

  @override
  void dispose() {
    _disposed = true;
    _stallTimer?.cancel();
    final c = _controller;
    if (c != null) {
      c.removeListener(_onTick);
      idleVideoDecoder.releasing(c.dispose());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return const SizedBox.shrink();
    return ColoredBox(
      color: Colors.black,
      child: Center(
        child: AspectRatio(
          aspectRatio: c.value.aspectRatio,
          child: VideoPlayer(c),
        ),
      ),
    );
  }
}
