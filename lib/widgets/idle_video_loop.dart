import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'idle_video_player.dart';

/// Where the idle loop is in its list. Kept by the SCREEN, not by
/// [IdleVideoLoop], so it survives the loop being removed while orders show:
/// when the board empties again, play goes on with the NEXT video.
class IdleLoopPosition {
  /// Index (in the current list) of the video to play next.
  int nextIndex = 0;
}

/// Plays the Admin's idle videos one after another, on repeat, while the TV has
/// no order (billing_cafe `phase_plan/tv_idle_videos.md`). Streams only: one
/// player at a time, the old one disposed before the next starts.
///
/// Safe against the TV's redraws: the screen rebuilds every second and passes a
/// new list object each time. This widget keeps its player across rebuilds (the
/// screen gives it a fixed key) and only reacts in [didUpdateWidget] when the
/// list CONTENT changes; a sound change only changes the volume.
///
/// Never stuck or blank: [fallback] (the logo) shows until a video's first frame
/// plays. A video that fails gets ONE immediate retry (a TV box can briefly
/// refuse a new player), then it is skipped and reported through [onProblem];
/// when every video failed in a row it shows [fallback] and tries again after
/// [allFailedRetry]. With a single video the player repeats it by itself
/// (`loop: true`), so the decoder is opened once.
class IdleVideoLoop extends StatefulWidget {
  const IdleVideoLoop({
    super.key,
    required this.urls,
    required this.sound,
    required this.position,
    required this.fallback,
    required this.onProblem,
    this.playerBuilder = buildIdleVideoPlayer,
    this.allFailedRetry = const Duration(minutes: 1),
  });

  final List<String> urls;
  final bool sound;
  final IdleLoopPosition position;
  final Widget fallback;
  final void Function(String message) onProblem;
  final IdleVideoPlayerBuilder playerBuilder;
  final Duration allFailedRetry;

  @override
  State<IdleVideoLoop> createState() => _IdleVideoLoopState();
}

class _IdleVideoLoopState extends State<IdleVideoLoop> {
  String? _url; // what is playing now (null = showing the fallback)
  int _playCount = 0; // a new key per play = a fresh player, even for the same link
  bool _started = false;
  int _failsInRow = 0;
  bool _retriedThis = false; // the current video already had its one retry
  Timer? _retryTimer;

  @override
  void initState() {
    super.initState();
    _advance();
  }

  /// The next link in play order, advancing the shared position.
  String? _takeNext() {
    final urls = widget.urls;
    if (urls.isEmpty) return null;
    final i = widget.position.nextIndex % urls.length;
    widget.position.nextIndex = (i + 1) % urls.length;
    return urls[i];
  }

  /// Moves to the next video (fields only; callers decide whether to setState).
  void _advance() {
    _url = _takeNext();
    _playCount++;
    _started = false;
    _retriedThis = false;
  }

  void _playNext() {
    if (!mounted) return;
    setState(_advance);
  }

  void _onStarted() {
    if (!mounted) return;
    _failsInRow = 0;
    setState(() => _started = true);
  }

  void _onEnded() {
    _failsInRow = 0;
    _playNext();
  }

  void _onError(String url, String reason) {
    if (!mounted) return;
    widget.onProblem('${url.split('/').last}: $reason');
    if (!_retriedThis) {
      // One more try of the same video with a fresh player.
      setState(() {
        _retriedThis = true;
        _playCount++;
        _started = false;
      });
      return;
    }
    _failsInRow++;
    if (_failsInRow >= widget.urls.length) {
      // Every video failed in a row: logo, then one retry later.
      _failsInRow = 0;
      if (mounted) {
        setState(() {
          _url = null;
          _started = false;
        });
      }
      _retryTimer?.cancel();
      _retryTimer = Timer(widget.allFailedRetry, _playNext);
      return;
    }
    _playNext();
  }

  @override
  void didUpdateWidget(covariant IdleVideoLoop oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The 1-second redraws (and repeated snapshots) end here.
    if (listEquals(oldWidget.urls, widget.urls)) return;
    _failsInRow = 0;
    final current = _url;
    if (current != null && widget.urls.contains(current)) {
      // Still in the list: keep playing it; continue after it in the NEW order.
      widget.position.nextIndex = (widget.urls.indexOf(current) + 1) % widget.urls.length;
      return;
    }
    // The playing video was removed (or nothing was playing): start the next one.
    // No setState here: build() always runs right after didUpdateWidget.
    _retryTimer?.cancel();
    if (widget.urls.isNotEmpty) {
      widget.position.nextIndex %= widget.urls.length;
    }
    _advance();
  }

  @override
  void dispose() {
    _retryTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final url = _url;
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.fallback,
        if (url != null)
          // Laid out (so it loads) but invisible until its first frame plays.
          Opacity(
            opacity: _started ? 1 : 0,
            child: widget.playerBuilder(
              key: ValueKey('idle-video-play-$_playCount'),
              url: url,
              sound: widget.sound,
              loop: widget.urls.length == 1,
              onStarted: _onStarted,
              onEnded: _onEnded,
              onError: (reason) => _onError(url, reason),
            ),
          ),
      ],
    );
  }
}
