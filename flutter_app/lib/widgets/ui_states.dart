import 'package:flutter/material.dart';

import '../config.dart';
import '../theme.dart';
import 'mascot.dart';

class YbsLoadingView extends StatelessWidget {
  final String message;
  const YbsLoadingView({super.key, this.message = 'ဖတ်နေပါသည်...'});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      label: message,
      // The visible text below already reads the same; announcing both
      // made screen readers say the loading message twice.
      child: ExcludeSemantics(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Mascot(pose: MascotPose.sleepy, size: 104),
                const SizedBox(height: 10),
                const SizedBox(
                  width: 120,
                  child: LinearProgressIndicator(minHeight: 5),
                ),
                const SizedBox(height: 12),
                Text(
                  message,
                  style: const TextStyle(
                    color: AppColors.slate600,
                    fontSize: 14,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class YbsEmptyView extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  const YbsEmptyView({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    // Scrollable so large system fonts / short landscape screens scroll
    // instead of overflowing the centred column.
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Mascot(pose: MascotPose.thinking, size: 104),
            const SizedBox(height: 10),
            Text(title, style: UI.sectionTitle, textAlign: TextAlign.center),
            const SizedBox(height: 6),
            Text(
              message,
              style: const TextStyle(color: AppColors.slate600, fontSize: 14),
              textAlign: TextAlign.center,
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 18),
              YbsActionButton(label: actionLabel!, onPressed: onAction!),
            ],
          ],
        ),
      ),
    );
  }
}

class YbsErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  final String retryLabel;

  const YbsErrorView({
    super.key,
    this.message =
        'အချက်အလက် ရယူ၍မရပါ။ Internet connection ကို စစ်ပြီး ထပ်ကြိုးစားပါ။',
    required this.onRetry,
    this.retryLabel = 'ထပ်ကြိုးစားမည်',
  });

  @override
  Widget build(BuildContext context) {
    return YbsEmptyView(
      icon: Icons.cloud_off_outlined,
      title: 'အချက်အလက် မရရှိပါ',
      message: message,
      actionLabel: retryLabel,
      onAction: onRetry,
    );
  }
}

class YbsActionButton extends StatelessWidget {
  final String label;
  final VoidCallback onPressed;
  final IconData? icon;

  const YbsActionButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return icon == null
        ? FilledButton(onPressed: onPressed, child: Text(label))
        : FilledButton.icon(
            onPressed: onPressed,
            icon: Icon(icon),
            label: Text(label),
          );
  }
}

/// Success state (preview screen 13): celebrate mascot on a soft
/// emerald wash.
class YbsSuccessView extends StatelessWidget {
  final String title;
  final String message;
  const YbsSuccessView({super.key, required this.title, required this.message});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: AppColors.emeraldLight,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Mascot(pose: MascotPose.celebrate, size: 72),
              const SizedBox(width: 14),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title, style: UI.sectionTitle),
                    const SizedBox(height: 4),
                    Text(
                      message,
                      style: const TextStyle(
                        color: AppColors.slate600,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
