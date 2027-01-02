import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../config.dart';

/// The 18 transparent mascot poses bundled in assets/mascot/.
/// Names match the approved v3.7.0 preview (no cream disc behind them).
abstract final class MascotPose {
  static const wave = 'wave';
  static const map = 'map';
  static const wait = 'wait';
  static const arrived = 'arrived';
  static const assistant = 'assistant';
  static const search = 'search';
  static const heart = 'heart';
  static const guide = 'guide';
  static const train = 'train';
  static const settings = 'settings';
  static const phone = 'phone';
  static const thinking = 'thinking';
  static const sleepy = 'sleepy';
  static const celebrate = 'celebrate';
  static const book = 'book';
  static const cool = 'cool';
  static const rain = 'rain';
  static const sign = 'sign';

  static const all = [
    wave,
    map,
    wait,
    arrived,
    assistant,
    search,
    heart,
    guide,
    train,
    settings,
    phone,
    thinking,
    sleepy,
    celebrate,
    book,
    cool,
    rain,
    sign,
  ];
}

/// A living mascot: it visibly idles (bob ±6.5% of its size, sway/tilt and
/// breathing scale), and tapping it makes it jump with a squash while
/// swapping to [altPose] (tap again to swap back).
///
/// When the platform asks for reduced motion
/// ([MediaQueryData.disableAnimations]) the idle loop and the jump are
/// skipped entirely — the pose still swaps instantly on tap.
class Mascot extends StatefulWidget {
  final String pose;

  /// Pose shown after a tap. Defaults to [MascotPose.celebrate].
  final String altPose;
  final double size;
  final String semanticLabel;

  /// False for repeated small avatars (chat bubbles): static image, no
  /// animation controllers, tap still swaps the pose.
  final bool alive;

  const Mascot({
    super.key,
    required this.pose,
    this.altPose = MascotPose.celebrate,
    this.size = 72,
    this.semanticLabel = 'YBS mascot',
    this.alive = true,
  });

  @override
  State<Mascot> createState() => _MascotState();
}

class _MascotState extends State<Mascot> with TickerProviderStateMixin {
  late final AnimationController _idle = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  );
  late final AnimationController _tap = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );
  bool _swapped = false;
  bool _reduceMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = !widget.alive || MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion) {
      _idle.stop();
      _idle.value = 0;
      _tap.stop();
      _tap.value = 0;
    } else if (!_idle.isAnimating) {
      _idle.repeat();
    }
  }

  @override
  void dispose() {
    _idle.dispose();
    _tap.dispose();
    super.dispose();
  }

  void _onTap() {
    setState(() => _swapped = !_swapped);
    if (!_reduceMotion) _tap.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final pose = _swapped ? widget.altPose : widget.pose;
    final image = Image.asset(
      'assets/mascot/$pose.png',
      key: ValueKey('mascot-image-$pose'),
      width: widget.size,
      height: widget.size,
      fit: BoxFit.contain,
      // A missing/corrupt asset must never crash a page.
      errorBuilder: (_, __, ___) => Icon(
        Icons.directions_bus_rounded,
        size: widget.size * 0.8,
        color: AppColors.brand,
      ),
    );
    return Semantics(
      button: true,
      label: widget.semanticLabel,
      onTap: _onTap,
      child: GestureDetector(
        key: const ValueKey('mascot-tap'),
        behavior: HitTestBehavior.opaque,
        onTap: _onTap,
        child: SizedBox(
          // Hit area is never smaller than 48dp even for small poses.
          width: math.max(widget.size, 48),
          height: math.max(widget.size, 48),
          child: Center(
            child: AnimatedBuilder(
              animation: Listenable.merge([_idle, _tap]),
              builder: (_, child) {
                if (_reduceMotion) return child!;
                final t = _idle.value * 2 * math.pi;
                // Idle: bob ±6.5% of size, sway sideways, gentle tilt,
                // breathing scale — all out of phase so it feels alive
                // rather than mechanically looping.
                var dy = math.sin(t) * widget.size * 0.065;
                final dx = math.sin(t * 0.5 + 0.6) * widget.size * 0.02;
                final tilt = math.sin(t * 0.5) * 0.045;
                var scaleX = 1 + math.sin(t + 1.2) * 0.018;
                var scaleY = 1 + math.sin(t + 1.2) * 0.026;
                // Tap: jump up then land with a squash.
                final j = _tap.value;
                if (j > 0) {
                  dy -= math.sin(j * math.pi) * widget.size * 0.22;
                  final squash = math.sin(j * math.pi * 2) * 0.10;
                  scaleX += squash;
                  scaleY -= squash;
                }
                return Transform.translate(
                  offset: Offset(dx, dy),
                  child: Transform.rotate(
                    angle: tilt,
                    child: Transform.scale(
                      scaleX: scaleX,
                      scaleY: scaleY,
                      child: child,
                    ),
                  ),
                );
              },
              child: image,
            ),
          ),
        ),
      ),
    );
  }
}

/// Page header from the approved preview: big ink title + muted subtitle
/// on the left, the page's living mascot on the right.
class MascotPageHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final String pose;
  final String altPose;
  final double mascotSize;

  const MascotPageHeader({
    super.key,
    required this.title,
    this.subtitle,
    required this.pose,
    this.altPose = MascotPose.celebrate,
    this.mascotSize = 72,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: AppColors.text,
                  height: 1.15,
                ),
              ),
              if (subtitle != null && subtitle!.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  subtitle!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.slate600,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 8),
        Mascot(pose: pose, altPose: altPose, size: mascotSize),
      ],
    );
  }
}
