import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../config.dart';

/// Poses of မောင်ဝါ, the YBS AI bus mascot (v4).
///
/// The PNGs are single-mouth character crops with a transparent
/// background, bundled under `assets/mascot/`. [aspect] is the source
/// image width/height, used to map eye/arm positions (given as
/// fractions of the image box) onto the rendered rect.
enum MascotPose {
  wave('assets/mascot/wave.png', 490 / 530),
  guide('assets/mascot/guide.png', 490 / 530),
  assistant('assets/mascot/assistant.png', 490 / 530),
  celebrate('assets/mascot/celebrate.png', 490 / 560),
  sleepy('assets/mascot/sleepy.png', 490 / 560),
  sign('assets/mascot/sign.png', 490 / 560);

  const MascotPose(this.asset, this.aspect);
  final String asset;
  final double aspect;
}

/// Eye centres as fractions (x, y) of each pose's image box, measured
/// on the source PNGs. Poses missing here (sleepy — eyes already
/// closed) never blink. Tweak these if a pose crop changes.
const Map<MascotPose, List<Offset>> _eyeCentres = {
  MascotPose.wave: [Offset(0.405, 0.42), Offset(0.63, 0.405)],
  MascotPose.guide: [Offset(0.44, 0.425), Offset(0.66, 0.41)],
  MascotPose.assistant: [Offset(0.32, 0.455), Offset(0.585, 0.47)],
  MascotPose.celebrate: [Offset(0.42, 0.425), Offset(0.64, 0.41)],
  MascotPose.sign: [Offset(0.285, 0.485), Offset(0.51, 0.50)],
};

// Layered wave pose: body with the waving arm erased, plus the arm as
// its own layer so the arm itself can rotate around the shoulder.
// Source image is 490x530; the arm layer was cropped from
// (410, 205) to (490, 330) and its shoulder pivot sits at about
// (418, 300) in source coords, i.e. (8, 95) inside the 80x125 layer.
const String _waveBaseAsset = 'assets/mascot/wave-base.png';
const String _waveArmAsset = 'assets/mascot/wave-arm.png';
const double _armLeftFrac = 410 / 490;
const double _armTopFrac = 205 / 530;
const double _armWidthFrac = 80 / 490;
const double _armHeightFrac = 125 / 530;
// Pivot (8, 95) in an 80x125 layer, as Alignment coords:
// x = 8/80*2-1 = -0.8, y = 95/125*2-1 = 0.52.
const Alignment _armPivot = Alignment(-0.8, 0.52);

/// The living mascot: the character itself moves — eyes blink, the
/// wave pose's arm waves around its shoulder — on top of a gentle
/// breathing bounce, and it jumps/squashes when tapped.
///
/// Motion respects [MediaQueryData.disableAnimations] and [animated]:
/// with motion off the mascot is the still pose image (tap still
/// fires [onTap]).
class Mascot extends StatefulWidget {
  final MascotPose pose;
  final double size;
  final VoidCallback? onTap;

  /// Character-part + idle motion. Turn off for tiny repeated avatars
  /// (chat messages) so a long list does not run dozens of controllers.
  final bool animated;

  /// While true (e.g. Burmese voice is playing) the mascot does a
  /// faster, smaller head-bob as if talking. Blink rate is unchanged.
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
  // One full blink cycle: eyes stay open for most of the 3 s, then
  // close and reopen inside the last 10% (~300 ms) of the cycle.
  late final AnimationController _blink = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3000),
  );
  late final AnimationController _arm = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 800),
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
      if (!_blink.isAnimating) _blink.repeat();
      if (widget.pose == MascotPose.wave && !_arm.isAnimating) {
        _arm.repeat(reverse: true);
      }
      if (widget.speaking && !_speak.isAnimating) {
        _speak.repeat(reverse: true);
      }
    } else {
      for (final c in [_idle, _jump, _blink, _arm, _speak]) {
        c.stop();
        c.value = 0;
      }
    }
    if (!widget.speaking && _speak.isAnimating) {
      _speak.stop();
      _speak.value = 0;
    }
    if (widget.pose != MascotPose.wave && _arm.isAnimating) {
      _arm.stop();
      _arm.value = 0;
    }
  }

  @override
  void dispose() {
    _idle.dispose();
    _jump.dispose();
    _blink.dispose();
    _arm.dispose();
    _speak.dispose();
    super.dispose();
  }

  void _handleTap() {
    if (_motionEnabled) {
      _jump.forward(from: 0);
    }
    widget.onTap?.call();
  }

  /// 0 = eyes open, 1 = fully closed, from the blink cycle phase.
  double get _blinkClosedness {
    final phase = _blink.value;
    if (phase < 0.90) return 0;
    final local = (phase - 0.90) / 0.10; // 0..1 across the blink
    return math.sin(local * math.pi);
  }

  Widget _poseImage(String asset, double width, double height) {
    return Image.asset(
      asset,
      width: width,
      height: height,
      fit: BoxFit.fill,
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
    // Rendered image rect inside the square box: every pose is taller
    // than wide (aspect < 1), so height fills the box and width is
    // centred. Eye/arm fractions map onto this rect.
    final imgH = size;
    final imgW = size * widget.pose.aspect;
    final offsetX = (size - imgW) / 2;
    final imgRect = Rect.fromLTWH(offsetX, 0, imgW, imgH);
    final eyes = _eyeCentres[widget.pose];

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
            animation: Listenable.merge([_idle, _jump, _blink, _arm, _speak]),
            builder: (context, _) {
              // Gentle breathing — deliberately subtle so the blink
              // and arm motion are the stars.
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

              final layeredWave =
                  _motionEnabled && widget.pose == MascotPose.wave;
              // Arm wave: -14°..+10° around the shoulder, eased.
              final armAngle =
                  (-14 + 24 * Curves.easeInOut.transform(_arm.value)) *
                  math.pi /
                  180;

              return Transform.translate(
                offset: Offset(0, dy),
                child: Transform.rotate(
                  angle: tilt,
                  child: Transform.scale(
                    scaleX: scaleX,
                    scaleY: scaleY,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned.fromRect(
                          rect: imgRect,
                          child: _poseImage(
                            layeredWave ? _waveBaseAsset : widget.pose.asset,
                            imgW,
                            imgH,
                          ),
                        ),
                        if (layeredWave)
                          Positioned(
                            left: offsetX + _armLeftFrac * imgW,
                            top: _armTopFrac * imgH,
                            width: _armWidthFrac * imgW,
                            height: _armHeightFrac * imgH,
                            child: Transform.rotate(
                              angle: armAngle,
                              alignment: _armPivot,
                              child: _poseImage(
                                _waveArmAsset,
                                _armWidthFrac * imgW,
                                _armHeightFrac * imgH,
                              ),
                            ),
                          ),
                        if (_motionEnabled && eyes != null)
                          Positioned.fill(
                            child: CustomPaint(
                              painter: _BlinkPainter(
                                eyes: eyes,
                                imgRect: imgRect,
                                closedness: _blinkClosedness,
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
        ),
      ),
    );
  }
}

/// Draws dark eyelids over the eyes as they close. The windshield is
/// dark slate, so a matching ellipse reads as the eye shutting.
class _BlinkPainter extends CustomPainter {
  final List<Offset> eyes;
  final Rect imgRect;
  final double closedness;

  const _BlinkPainter({
    required this.eyes,
    required this.imgRect,
    required this.closedness,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (closedness <= 0.01) return;
    final paint = Paint()..color = const Color(0xFF141E2C);
    final lidW = imgRect.width * 0.14;
    final lidH = imgRect.height * 0.08 * closedness;
    for (final eye in eyes) {
      final centre = Offset(
        imgRect.left + eye.dx * imgRect.width,
        imgRect.top + eye.dy * imgRect.height,
      );
      canvas.drawOval(
        Rect.fromCenter(center: centre, width: lidW, height: lidH),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_BlinkPainter oldDelegate) =>
      oldDelegate.closedness != closedness ||
      oldDelegate.imgRect != imgRect ||
      oldDelegate.eyes != eyes;
}

/// Mascot with a speech bubble beside it — the v4 greeting pattern used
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
