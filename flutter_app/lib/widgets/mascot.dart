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

/// The living 3D mascot: a gentle breathing bounce/tilt, a faster
/// head-bob while [speaking], and a happy jump/squash when tapped.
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
    duration: const Duration(milliseconds: 1600),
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
      if (!_idle.isAnimating) _idle.repeat(reverse: true);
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
    _idle.dispose();
    _jump.dispose();
    _speak.dispose();
    super.dispose();
  }

  void _handleTap() {
    if (_motionEnabled) {
      _jump.forward(from: 0);
    }
    widget.onTap?.call();
  }

  Widget _poseImage() {
    return Image.asset(
      widget.pose.asset,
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
              // Gentle breathing bounce and tilt.
              final breathe = Curves.easeInOut.transform(_idle.value);
              var dy = -size * 0.02 * breathe;
              var tilt = math.sin(_idle.value * math.pi) * 0.012;
              var scaleX = 1.0;
              var scaleY = 1.0;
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
                scaleX = 1 + squash;
                scaleY = 1 - squash;
                tilt += math.sin(t * math.pi) * 0.05;
              }

              return Transform.translate(
                offset: Offset(0, dy),
                child: Transform.rotate(
                  angle: tilt,
                  child: Transform.scale(
                    scaleX: scaleX,
                    scaleY: scaleY,
                    child: _poseImage(),
                  ),
                ),
              );
            },
          ),
        ),
      ),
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
