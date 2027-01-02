import 'package:flutter/material.dart';
import '../config.dart';

class RouteBadge extends StatelessWidget {
  final String routeId;
  final Color color;
  final VoidCallback? onTap;
  final bool small;
  const RouteBadge({
    super.key,
    required this.routeId,
    required this.color,
    this.onTap,
    this.small = false,
  });

  @override
  Widget build(BuildContext context) {
    // White text fails on light route colours; pick by luminance.
    final fg = color.computeLuminance() > 0.35
        ? AppColors.slate800
        : Colors.white;
    // No `alignment:` here: Container+alignment expands to the widest
    // constraint it is given, so a badge inside a Wrap/Column stretched
    // into a full-width bar (home nearest-stops screenshot). Intrinsic
    // width only: minWidth + horizontal padding around the text.
    final badge = Container(
      constraints: BoxConstraints(minWidth: small ? 36 : 52),
      height: small ? 28 : 40,
      padding: EdgeInsets.symmetric(horizontal: small ? 8 : 14),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(10),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 2,
            offset: Offset(0, 1),
          ),
        ],
      ),
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: Text(
          routeId,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: fg,
            fontWeight: FontWeight.w800,
            fontSize: small ? 12.5 : 15,
          ),
        ),
      ),
    );
    if (onTap == null) return badge;
    // Tappable badges are only 28/40dp tall visually; give them a real
    // 48dp hit area and a button label for screen readers.
    return Semantics(
      button: true,
      label: 'YBS $routeId',
      onTap: onTap,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: Center(widthFactor: 1, heightFactor: 1, child: badge),
        ),
      ),
    );
  }
}

class Pill extends StatelessWidget {
  final String text;
  final Color? bg;
  final Color? fg;
  final IconData? icon;
  const Pill(this.text, {super.key, this.bg, this.fg, this.icon});

  @override
  Widget build(BuildContext context) {
    // Cap the width: as a non-flex Row child a pill receives unbounded
    // width, which the Flexible text below cannot lay out in.
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 240),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: bg ?? AppColors.borderLight,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 13, color: fg ?? AppColors.textSecondary),
              const SizedBox(width: 4),
            ],
            // Flexible+ellipsis: a long pill in a Row (distance, status)
            // used to overflow narrow phones instead of shrinking.
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Roboto',
                  fontFamilyFallback: const ['Noto Sans Myanmar', 'Padauk'],
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: fg ?? AppColors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
