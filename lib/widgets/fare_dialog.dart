import 'package:flutter/material.dart';
import 'package:haider_ui/haider_ui.dart';

import 'money_stepper.dart';
import 'pill.dart';

/// Compact fare editor used for rider negotiation (and anywhere a fare is
/// changed without a full form). Returns the new fare, or null on cancel.
Future<double?> showFareDialog(
  BuildContext context, {
  required double? current,
  double? min,
  double? max,
}) {
  final fare = TextEditingController(
    text: (current ?? min ?? 0).toStringAsFixed(0),
  );
  return showDialog<double>(
    context: context,
    builder: (context) => Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Your fare', style: HaiderText.title),
            const SizedBox(height: HaiderSpacing.s16),
            MoneyStepper(
              label: 'Offered fare (Rs)',
              controller: fare,
              min: min,
              max: max,
            ),
            const SizedBox(height: HaiderSpacing.s24),
            Row(
              children: [
                Expanded(
                  child: Pill.secondary(
                    label: 'Cancel',
                    onPressed: () => Navigator.pop(context),
                  ),
                ),
                const SizedBox(width: HaiderSpacing.s8),
                Expanded(
                  child: Pill(
                    label: 'Update fare',
                    onPressed: () => Navigator.pop(
                      context,
                      double.tryParse(fare.text.trim()),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  ).whenComplete(fare.dispose);
}
