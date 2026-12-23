import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../config.dart';

/// Poses of မောင်ဝါ, the YBS AI bus mascot.
///
/// The PNGs are padded, transparent 3D character renders with a single
/// mouth, bundled under `assets/mascot/`. [aspect] is the source image
/// width/height. Rendering always uses [BoxFit.contain], so arms, signs
/// and other pose details are never cropped by the square layout box.
enum MascotPose {
  wave('assets/mascot/wave.png', 549 / 523),
  guide('assets/mascot/guide.png', 572 / 532),
  assistant('assets/mascot/assistant.png', 549 / 553),
  celebrate('assets/mascot/celebrate.png', 589 / 675),
  sleepy('assets/mascot/sleepy.png', 562 / 551),
  sign('assets/mascot/sign.png', 512 / 538),
  thinking('assets/mascot/thinking.png', 589 / 708),
  map('assets/mascot/map.png', 589 / 693),
  wait('assets/mascot/wait.png', 565 / 659),
  search('assets/mascot/search.png', 563 / 748),
  heart('assets/mascot/heart.png', 587 / 752),
  settings('assets/mascot/settings.png', 551 / 744),
  arrived('assets/mascot/arrived.png', 648 / 629),
  train('assets/mascot/train.png', 616 / 620),
  book('assets/mascot/book.png', 567 / 562),
  rain('assets/mascot/rain.png', 652 / 705),
  cool('assets/mascot/cool.png', 543 / 590),
  phone('assets/mascot/phone.png', 585 / 586);

  const MascotPose(this.asset, this.aspect);
  final String asset;
  final double aspect;
}

/// The living 3D mascot: clearly visible continuous idle motion
/// (bob, sway, breathing scale) so the character is always alive by
/// itself, a faster head-bob while [speaking], and on tap a happy
/// jump/squash plus a temporary swap to a cute reaction pose with a
/// sparkle burst.
///
/// Motion respects [MediaQueryData.disableAnimations] and [animated]:
/// with motion off the mascot is the still pose image (tap still
/// fires [onTap]).
class Mascot extends StatefulWidget {
  final MascotPose pose;
  final double size;
  final VoidCallback? onTap;

  /// Idle motion. Turn off for tiny repeated avatars (chat messages)
  /// so a long list does not run dozens of controllers.
  final bool animated;

  /// While true (e.g. Burmese voice is playing) the mascot does a
  /// faster, smaller head-bob as if talking.
  final bool speaking;

  /// Screen-reader label; defaults to the mascot's Burmese name.
  final String semanticsLabel;

  const Mascot({
    super.key,
    this.pose = MascotPose.wave,
    this.size = 120,
    this.onTap,
    this.animated = true,
    this.speaking = false,
    this.semanticsLabel = 'မောင်ဝါ ကားလေး',
  });

  @override
  State<Mascot> createState() => _MascotState();
}

class _MascotState extends State<Mascot> with TickerProviderStateMixin {
  late final AnimationController _idle = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );
  late final AnimationController _jump = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 480),
  );
  late final AnimationController _speak = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
  );

  bool _motionEnabled = false;

  /// Temporary cute pose shown after a tap, then back to [Mascot.pose].
  MascotPose? _reactionPose;
  Timer? _reactionTimer;

  static MascotPose _reactionFor(MascotPose pose) => switch (pose) {
        MascotPose.celebrate => MascotPose.heart,
        MascotPose.heart => MascotPose.cool,
        MascotPose.cool => MascotPose.celebrate,
        MascotPose.sleepy => MascotPose.wave,
        MascotPose.thinking => MascotPose.celebrate,
        _ => MascotPose.celebrate,
      };

  /// Idle amplitude as a fraction of size, per pose flavor.
  double get _idleAmplitude => switch (widget.pose) {
        MascotPose.sleepy => 0.035,
        MascotPose.celebrate => 0.10,
        MascotPose.cool => 0.05,
        _ => 0.07,
      };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMotion();
  }

  @override
  void didUpdateWidget(Mascot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animated != widget.animated ||
        oldWidget.speaking != widget.speaking ||
        oldWidget.pose != widget.pose) {
      _syncMotion();
    }
  }

  void _syncMotion() {
    final enabled =
        widget.animated && !MediaQuery.of(context).disableAnimations;
    _motionEnabled = enabled;
    if (enabled) {
      if (!_idle.isAnimating) _idle.repeat();
      if (widget.speaking && !_speak.isAnimating) {
        _speak.repeat(reverse: true);
      }
    } else {
      for (final controller in [_idle, _jump, _speak]) {
        controller.stop();
        controller.value = 0;
      }
    }
    if (!widget.speaking && _speak.isAnimating) {
      _speak.stop();
      _speak.value = 0;
    }
  }

  @override
  void dispose() {
    _reactionTimer?.cancel();
    _idle.dispose();
    _jump.dispose();
    _speak.dispose();
    super.dispose();
  }

  void _handleTap() {
    if (_motionEnabled) {
      _jump.forward(from: 0);
      // Change into a different cute form for a moment.
      setState(() => _reactionPose = _reactionFor(widget.pose));
      _reactionTimer?.cancel();
      _reactionTimer = Timer(const Duration(milliseconds: 1200), () {
        if (mounted) setState(() => _reactionPose = null);
      });
    }
    widget.onTap?.call();
  }

  Widget _poseImage() {
    return Image.asset(
      (_reactionPose ?? widget.pose).asset,
      width: widget.size,
      height: widget.size,
      // The 3D poses are padded and must be shown whole: contain, never
      // cover/fill, so nothing is cropped or distorted.
      fit: BoxFit.contain,
      // A missing asset must never crash a screen: fall back to the
      // classic bus icon in the brand colour.
      errorBuilder: (_, __, ___) => Icon(
        Icons.directions_bus_rounded,
        size: widget.size * 0.8,
        color: AppColors.brand,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;

    return Semantics(
      image: true,
      button: widget.onTap != null,
      label: widget.semanticsLabel,
      child: GestureDetector(
        onTap: _handleTap,
        child: SizedBox(
          width: size,
          height: size,
          child: AnimatedBuilder(
            animation: Listenable.merge([_idle, _jump, _speak]),
            builder: (context, _) {
              // Clearly visible continuous idle: bob + sway + breathe,
              // driven by a full sine cycle so motion never pauses.
              final phase = _idle.value * math.pi * 2;
              final amp = _motionEnabled ? _idleAmplitude : 0.0;
              var dy = -math.sin(phase) * size * amp;
              var dx = math.cos(phase) * size * 0.015 * (amp / 0.07);
              var tilt = math.sin(phase) * 0.06 * (amp / 0.07);
              final breathe = 1 + math.sin(phase) * 0.03 * (amp / 0.07);
              var scaleX = breathe;
              var scaleY = 2 - breathe;
              // Talking: faster small head-bob.
              if (widget.speaking && _motionEnabled) {
                dy -= math.sin(_speak.value * math.pi) * size * 0.018;
                tilt += math.sin(_speak.value * math.pi * 2) * 0.01;
              }
              // Tap: one happy jump with squash-and-stretch.
              if (_jump.isAnimating || _jump.value > 0) {
                final t = _jump.value;
                dy -= math.sin(t * math.pi) * size * 0.16;
                final squash = math.sin(t * math.pi * 2) * 0.06;
                scaleX *= 1 + squash;
                scaleY *= 1 - squash;
                tilt += math.sin(t * math.pi) * 0.05;
              }

              final jumping = _jump.isAnimating || _jump.value > 0;
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Transform.translate(
                    offset: Offset(dx, dy),
                    child: Transform.rotate(
                      angle: tilt,
                      child: Transform.scale(
                        scaleX: scaleX,
                        scaleY: scaleY,
                        child: _poseImage(),
                      ),
                    ),
                  ),
                  // Sparkle/heart burst while reacting to a tap.
                  if (jumping && _reactionPose != null)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: _SparkleBurst(progress: _jump.value),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Small hearts/sparkles that pop out around the mascot on tap.
class _SparkleBurst extends StatelessWidget {
  final double progress;
  const _SparkleBurst({required this.progress});

  @override
  Widget build(BuildContext context) {
    final t = progress.clamp(0.0, 1.0);
    final opacity = (1 - t).clamp(0.0, 1.0);
    const spots = [
      Alignment(-0.9, -0.9),
      Alignment(0.9, -0.8),
      Alignment(-1.0, 0.1),
      Alignment(1.0, 0.2),
      Alignment(0.0, -1.1),
    ];
    const icons = [
      Icons.favorite_rounded,
      Icons.auto_awesome_rounded,
      Icons.star_rounded,
      Icons.favorite_rounded,
      Icons.auto_awesome_rounded,
    ];
    return Stack(
      clipBehavior: Clip.none,
      children: [
        for (var i = 0; i < spots.length; i++)
          Align(
            alignment: Alignment(
              spots[i].x * (0.5 + t * 0.7),
              spots[i].y * (0.5 + t * 0.7) - t * 0.3,
            ),
            child: Opacity(
              opacity: opacity,
              child: Icon(
                icons[i],
                size: 14 + t * 10,
                color: i.isEven ? Colors.pinkAccent : AppColors.brand,
              ),
            ),
          ),
      ],
    );
  }
}

/// Mascot with a speech bubble beside it — the greeting pattern used
/// on Home, the chooser, Settings and empty states.
class MascotBubble extends StatelessWidget {
  final MascotPose pose;
  final String text;
  final double mascotSize;
  final VoidCallback? onTapMascot;
  final bool speaking;

  const MascotBubble({
    super.key,
    this.pose = MascotPose.wave,
    required this.text,
    this.mascotSize = 110,
    this.onTapMascot,
    this.speaking = false,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Mascot(
          pose: pose,
          size: mascotSize,
          onTap: onTapMascot,
          speaking: speaking,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(6),
                topRight: Radius.circular(24),
                bottomLeft: Radius.circular(24),
                bottomRight: Radius.circular(24),
              ),
              border: Border.all(color: AppColors.borderLight),
              boxShadow: [
                BoxShadow(
                  color: AppColors.brand.withValues(alpha: 0.08),
                  blurRadius: 14,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 15,
                height: 1.45,
                fontWeight: FontWeight.w600,
                color: AppColors.text,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
