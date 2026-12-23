import 'package:flutter/material.dart';
import 'package:haider_ui/haider_ui.dart';

/// The kit's button clipped to a full capsule: the rounded, Apple-style
/// pill the app uses everywhere. Same API as [HaiderButton] so call sites
/// read the same; ghost buttons are left unclipped (they have no face).
class Pill extends StatelessWidget {
  const Pill({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.expand = true,
  }) : kind = HaiderButtonKind.primary;

  const Pill.secondary({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.expand = true,
  }) : kind = HaiderButtonKind.secondary;

  const Pill.ghost({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.expand = false,
  }) : kind = HaiderButtonKind.ghost;

  const Pill.danger({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.expand = true,
  }) : kind = HaiderButtonKind.danger;

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool loading;
  final bool expand;
  final HaiderButtonKind kind;

  @override
  Widget build(BuildContext context) {
    final button = HaiderButton(
      label: label,
      onPressed: onPressed,
      kind: kind,
      icon: icon,
      loading: loading,
      expand: expand,
    );
    if (kind == HaiderButtonKind.ghost) return button;
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: button,
    );
  }
}
