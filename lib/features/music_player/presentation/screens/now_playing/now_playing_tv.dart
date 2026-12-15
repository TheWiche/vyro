import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../../core/platform/vyro_device.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_motion.dart';
import '../../../../../core/theme/vyro_typography.dart';
import '../../../../../shared/widgets/vyro_art.dart';
import '../../../data/models/vyro_audio_track.dart';
import '../../bloc/music_player_state.dart';
import 'now_playing_desktop_keys.dart';
import 'now_playing_next_up.dart';
import 'now_playing_queue.dart';
import 'now_playing_queue_lift.dart';
import 'now_playing_styles.dart';
import 'now_playing_tv_controls.dart';

/// Height reserved under the progress line for the "Siguiente" card.
const double _nextUpSlot = 92;

/// Idle time after which the revealed TV controls fade away again.
const Duration kNowPlayingTvAutoHide = Duration(seconds: 6);

/// TV "calm" Now Playing: just the cover, the song name and a thin progress
/// line. OK / D-pad / a media key reveals the controls (transport with
/// -10 s / +10 s, "more" tools and the queue); they fade out after
/// [kNowPlayingTvAutoHide] without input, and Back hides them before it leaves
/// the screen. No blur, no looping animations, a single cover image.
class NowPlayingTvLayout extends StatefulWidget {
  final MusicPlayerState state;
  final VyroAudioTrack track;
  final VyroThemeTokens tokens;
  final Color wash;

  const NowPlayingTvLayout({
    super.key,
    required this.state,
    required this.track,
    required this.tokens,
    required this.wash,
  });

  @override
  State<NowPlayingTvLayout> createState() => _NowPlayingTvLayoutState();
}

class _NowPlayingTvLayoutState extends State<NowPlayingTvLayout>
    with SingleTickerProviderStateMixin {
  late final AnimationController _fade;
  late final CurvedAnimation _curve;
  final FocusNode _calmNode = FocusNode(debugLabel: 'now-playing-calm');
  final FocusNode _playNode = FocusNode(debugLabel: 'now-playing-play');
  Timer? _hideTimer;
  bool _controls = false;
  bool _more = false;
  bool _lowerFocused = false;

  @override
  void initState() {
    super.initState();
    _fade = AnimationController(vsync: this, duration: VyroMotion.base);
    _curve = CurvedAnimation(
      parent: _fade,
      curve: VyroMotion.settle,
      reverseCurve: Curves.easeInCubic,
    );
    HardwareKeyboard.instance.addHandler(_onAnyKey);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _fade.duration = nowPlayingMotion(widget.tokens, VyroMotion.base);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onAnyKey);
    _hideTimer?.cancel();
    _curve.dispose();
    _fade.dispose();
    _calmNode.dispose();
    _playNode.dispose();
    super.dispose();
  }

  // --- reveal / hide -------------------------------------------------------

  void _reveal() {
    if (!_controls) {
      setState(() => _controls = true);
      _fade.forward();
    }
    _arm();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _controls) _playNode.requestFocus();
    });
  }

  void _hide() {
    if (!_controls) return;
    _hideTimer?.cancel();
    setState(() {
      _controls = false;
      _more = false;
    });
    _fade.reverse();
    _calmNode.requestFocus();
  }

  /// (Re)starts the idle countdown while the controls are showing.
  void _arm() {
    _hideTimer?.cancel();
    if (!_controls) return;
    _hideTimer = Timer(kNowPlayingTvAutoHide, _onIdle);
  }

  void _onIdle() {
    if (!mounted || !_controls) return;
    // Never hide under the user's hands: queue/menu focused, a row lifted, or
    // another route (sheet, dialog) on top.
    final onTop = ModalRoute.of(context)?.isCurrent ?? true;
    if (_lowerFocused || VyroQueueLiftController.anyLifted || !onTop) {
      _arm();
      return;
    }
    _hide();
  }

  /// Any key press while the controls show keeps them alive.
  bool _onAnyKey(KeyEvent event) {
    if (_controls && event is! KeyUpEvent) _arm();
    return false;
  }

  bool _isSelect(LogicalKeyboardKey k) =>
      k == LogicalKeyboardKey.select ||
      k == LogicalKeyboardKey.enter ||
      k == LogicalKeyboardKey.numpadEnter ||
      k == LogicalKeyboardKey.gameButtonA;

  bool _isDirection(LogicalKeyboardKey k) =>
      k == LogicalKeyboardKey.arrowDown ||
      k == LogicalKeyboardKey.arrowUp ||
      k == LogicalKeyboardKey.arrowLeft ||
      k == LogicalKeyboardKey.arrowRight;

  bool _isMedia(LogicalKeyboardKey k) =>
      k == LogicalKeyboardKey.mediaPlayPause ||
      k == LogicalKeyboardKey.mediaPlay ||
      k == LogicalKeyboardKey.mediaPause ||
      k == LogicalKeyboardKey.mediaTrackNext ||
      k == LogicalKeyboardKey.mediaTrackPrevious ||
      k == LogicalKeyboardKey.mediaFastForward ||
      k == LogicalKeyboardKey.mediaRewind;

  /// Calm state: OK / a direction reveals the controls (and is consumed);
  /// media keys reveal them too but still reach [VyroMediaKeys].
  KeyEventResult _onCalmKey(FocusNode node, KeyEvent event) {
    if (_controls || event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (_isSelect(key) || _isDirection(key)) {
      _reveal();
      return KeyEventResult.handled;
    }
    if (_isMedia(key)) {
      _reveal();
      return KeyEventResult.ignored;
    }
    return KeyEventResult.ignored;
  }

  // --- layout --------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final tokens = widget.tokens;
    final track = widget.track;
    final insets = VyroDevice.tvSafeInsets(context);

    return PopScope(
      canPop: !_controls,
      onPopInvokedWithResult: (didPop, _) {
        // A lifted queue row owns Back (it cancels the move).
        if (!didPop && !VyroQueueLiftController.anyLifted) _hide();
      },
      child: NowPlayingDesktopKeys(
        onClose: () => Navigator.of(context).maybePop(),
        child: Focus(
          focusNode: _calmNode,
          autofocus: true,
          // It owns the keys while the controls are hidden, but it spans the
          // whole screen: left in the traversal order it became the closest
          // "target below / beside" of every button and stole D-pad focus.
          skipTraversal: true,
          onKeyEvent: _onCalmKey,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            // Pointer-only shortcut: keep it out of the semantics tree so it
            // does not swallow the labels of everything inside.
            excludeFromSemantics: true,
            onTap: _controls ? null : _reveal,
            // Backdrop and content are separate layers: the gradient repaints
            // on its own while it cross-fades between songs, and never drags
            // the (heavier) content with it.
            child: Stack(
              fit: StackFit.expand,
              children: [
                RepaintBoundary(
                  child: AnimatedContainer(
                    duration: nowPlayingMotion(
                      tokens,
                      const Duration(milliseconds: 600),
                    ),
                    curve: VyroMotion.settle,
                    decoration: BoxDecoration(
                      // Cover colour washes in from the top-left and settles
                      // into the app background.
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          widget.wash,
                          Color.lerp(widget.wash, tokens.background, 0.6)!,
                          tokens.background,
                        ],
                        stops: const [0.0, 0.5, 1.0],
                      ),
                    ),
                  ),
                ),
                RepaintBoundary(
                  child: SafeArea(
                    minimum: insets,
                    child: LayoutBuilder(
                      builder: (context, c) => _buildBody(context, c, track),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    BoxConstraints c,
    VyroAudioTrack track,
  ) {
    final tokens = widget.tokens;
    final scale = MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.6);
    final cover = math.min(c.maxHeight * 0.86, c.maxWidth * 0.46);
    final titleSize = (c.maxHeight * 0.075).clamp(30.0, 54.0);
    final artistSize = (titleSize * 0.55).clamp(18.0, 30.0);
    // Space the (title + artist + progress) block can take, so the revealed
    // controls fit below it without overflowing.
    // Roomy screens reserve a slot for "Siguiente" under the progress line;
    // short screens / big text float it over the corner instead.
    final inlineNext = c.maxHeight >= 640 && scale < 1.3;
    final slot = inlineNext ? _nextUpSlot : 0.0;
    final blockReserve =
        (titleSize * 2.2 + artistSize * 1.3 + 21) * scale + 96 + slot;
    // Always room for the transport row (18 + 72 + 10) plus a sliver of queue.
    final lowerHeight = (c.maxHeight - blockReserve).clamp(120.0, 560.0);
    final rightWidth = math.max(0.0, c.maxWidth - cover - 48);

    return Row(
      children: [
        SizedBox(
          width: cover,
          child: Center(child: _buildCover(track, cover)),
        ),
        const SizedBox(width: 48),
        SizedBox(
          width: rightWidth,
          child: Stack(
            children: [
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildHeader(track, titleSize, artistSize),
                  const SizedBox(height: 22),
                  NowPlayingTvProgress(tokens: tokens),
                  // "Siguiente" sits right under the progress line, in a slot
                  // that is always reserved so the block never jumps when the
                  // card slides in, and that stays visible with controls on.
                  if (inlineNext)
                    SizedBox(
                      height: slot,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: NowPlayingNextUp(
                          tokens: tokens,
                          maxWidth: math.min(480.0, rightWidth),
                        ),
                      ),
                    ),
                  _buildLower(track, lowerHeight),
                ],
              ),
              if (!inlineNext)
                Positioned(
                  left: 0,
                  bottom: 0,
                  child: AnimatedOpacity(
                    duration: nowPlayingMotion(tokens, VyroMotion.fast),
                    opacity: _controls ? 0 : 1,
                    child: NowPlayingNextUp(
                      tokens: tokens,
                      maxWidth: math.min(440.0, rightWidth),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCover(VyroAudioTrack track, double size) {
    return SizedBox(
      width: size,
      height: size,
      child: AnimatedSwitcher(
        duration: nowPlayingMotion(widget.tokens, VyroMotion.base),
        child: VyroArt(
          key: ValueKey('art_${track.path}'),
          artworkPath: track.artworkPath,
          thumbnailUrl: track.thumbnailUrl,
          size: size,
          radius: 28,
          // The only TV cover allowed above 720 px (sharp full-screen art).
          cacheSize: 1080,
          fallbackIcon: Icons.music_note_rounded,
        ),
      ),
    );
  }

  Widget _buildHeader(VyroAudioTrack track, double titleSize, double artSize) {
    final tokens = widget.tokens;
    return NowPlayingSwap(
      id: track.path,
      tokens: tokens,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            track.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: VyroTypography.headingLarge.copyWith(
              fontSize: titleSize,
              fontWeight: FontWeight.w800,
              letterSpacing: -1,
              height: 1.1,
              color: tokens.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            track.displayArtist,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: VyroTypography.bodyLarge.copyWith(
              fontSize: artSize,
              color: tokens.textSecondary,
            ),
          ),
          // Fixed slot so pausing never shifts the block.
          SizedBox(
            height: 32,
            child: widget.state.isPlaying
                ? null
                : Align(
                    alignment: Alignment.bottomLeft,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.pause_rounded,
                          size: 20,
                          color: tokens.textSecondary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'En pausa',
                          style: VyroTypography.label.copyWith(
                            fontSize: 15,
                            color: tokens.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildLower(VyroAudioTrack track, double height) {
    final tokens = widget.tokens;
    final lower = SizedBox(
      height: height,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 18),
          NowPlayingTvControls(
            tokens: tokens,
            state: widget.state,
            playNode: _playNode,
            moreOpen: _more,
            onToggleMore: () {
              setState(() => _more = !_more);
              _arm();
            },
          ),
          const SizedBox(height: 10),
          Expanded(
            child: Focus(
              canRequestFocus: false,
              skipTraversal: true,
              onFocusChange: (v) => _lowerFocused = v,
              child: AnimatedSwitcher(
                duration: nowPlayingMotion(tokens, VyroMotion.fast),
                child: _more
                    ? NowPlayingTvTools(
                        key: const ValueKey('tv_tools'),
                        tokens: tokens,
                        state: widget.state,
                        track: track,
                      )
                    : NowPlayingDesktopQueue(
                        key: const ValueKey('tv_queue'),
                        tokens: tokens,
                      ),
              ),
            ),
          ),
        ],
      ),
    );
    // Flexible: if the text block turns out taller than estimated (big text
    // scale), the lower section shrinks instead of overflowing.
    return Flexible(
      child: AnimatedBuilder(
        animation: _curve,
        child: lower,
        builder: (context, child) {
          if (!_controls && _fade.isDismissed) return const SizedBox.shrink();
          return SizeTransition(
            sizeFactor: _curve,
            alignment: Alignment.topCenter,
            child: FadeTransition(opacity: _curve, child: child),
          );
        },
      ),
    );
  }
}
