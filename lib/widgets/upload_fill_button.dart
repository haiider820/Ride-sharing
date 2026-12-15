import 'package:flutter/material.dart';
import 'package:haider_ui/haider_ui.dart';

/// Button whose background fills from left to right with real upload
/// progress and shows the percentage, so the screen never looks frozen.
class UploadFillButton extends StatelessWidget {
  const UploadFillButton({
    super.key,
    required this.label,
    required this.icon,
    required this.progress,
    required this.onPressed,
  });

  final String label;
  final IconData icon;

  /// Null when idle; 0..1 while bytes are uploading.
  final double? progress;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    final busy = progress != null;
    final pct = ((progress ?? 0) * 100).round();
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (busy)
          SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: p.primary,
              value: progress,
            ),
          )
        else
          Icon(icon, size: 20, color: p.ink),
        const SizedBox(width: HaiderSpacing.s8),
        Flexible(
          child: Text(
            busy ? 'Uploading… $pct%' : label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: HaiderText.button.copyWith(color: p.ink),
          ),
        ),
      ],
    );
    return Semantics(
      button: true,
      enabled: onPressed != null && !busy,
      label: busy ? 'Uploading $pct percent' : label,
      child: Material(
        color: p.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(HaiderRadius.r12),
          side: BorderSide(color: p.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: busy ? null : onPressed,
          child: SizedBox(
            height: HaiderSize.buttonHeight,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (busy)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: progress!.clamp(0.0, 1.0),
                      heightFactor: 1,
                      child: ColoredBox(color: p.primary),
                    ),
                  ),
                Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: HaiderSpacing.s12,
                      vertical: HaiderSpacing.s4,
                    ),
                    decoration: BoxDecoration(
                      color: p.surface.withValues(alpha: 0.94),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: content,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
