import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:haider_ui/haider_ui.dart';

/// Fare field with round − / + buttons, clamped to the allowed band, so
/// bidding never needs typing. The text field stays editable for an exact
/// number.
class MoneyStepper extends StatelessWidget {
  const MoneyStepper({
    super.key,
    required this.controller,
    this.min,
    this.max,
    this.step = 10,
    this.label = 'Fare (Rs)',
    this.hint = 'e.g. 500',
  });

  final TextEditingController controller;
  final double? min;
  final double? max;
  final double step;
  final String label;
  final String hint;

  void _nudge(int direction) {
    final current = double.tryParse(controller.text.trim()) ?? min ?? 0;
    var next = current + direction * step;
    if (min != null && next < min!) next = min!;
    if (max != null && next > max!) next = max!;
    if (next < 0) next = 0;
    controller.text = next.toStringAsFixed(0);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: HaiderText.label.copyWith(color: p.inkMuted)),
        const SizedBox(height: HaiderSpacing.s8),
        Row(
          children: [
            _RoundStep(icon: CupertinoIcons.minus, onTap: () => _nudge(-1)),
            const SizedBox(width: HaiderSpacing.s8),
            Expanded(
              child: TextField(
                controller: controller,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                style: HaiderText.section.copyWith(fontWeight: FontWeight.w700),
                decoration: InputDecoration(
                  hintText: hint,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: HaiderSpacing.s8,
                    vertical: HaiderSpacing.s12,
                  ),
                ),
              ),
            ),
            const SizedBox(width: HaiderSpacing.s8),
            _RoundStep(icon: CupertinoIcons.plus, onTap: () => _nudge(1)),
          ],
        ),
        if (min != null || max != null) ...[
          const SizedBox(height: HaiderSpacing.s4),
          Text(
            'Allowed: Rs ${min?.toStringAsFixed(0) ?? '0'} - '
            'Rs ${max?.toStringAsFixed(0) ?? '...'}',
            style: HaiderText.small.copyWith(color: p.inkMuted),
          ),
        ],
      ],
    );
  }
}

class _RoundStep extends StatelessWidget {
  const _RoundStep({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    return InkWell(
      onTap: onTap,
      customBorder: const CircleBorder(),
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(shape: BoxShape.circle, color: p.primary),
        child: Icon(icon, size: 18, color: p.background),
      ),
    );
  }
}
