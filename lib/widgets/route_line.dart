import 'dart:math' as math;

import 'package:flutter/material.dart';

/// CO-Ride's own living thing (DESIGN.md Rule 9): an animated route-line.
/// A dashed road curves across the view and a pin travels along it.
/// States: [RouteLineState.idle] (slow drift), [waiting] (pin pauses and
/// pulses at the start), [success] (pin arrives and a ring blooms).
/// CustomPainter — no copied Rive starter, no mascot from another app.
/// Used on splash + empty states ONLY (hero screens); never on work screens.
enum RouteLineState { idle, waiting, success }

class RouteLine extends StatefulWidget {
  const RouteLine({
    super.key,
    this.state = RouteLineState.idle,
    this.height = 180,
    this.color,
    this.accent,
  });

  final RouteLineState state;
  final double height;
  final Color? color;
  final Color? accent;

  @override
  State<RouteLine> createState() => _RouteLineState();
}

class _RouteLineState extends State<RouteLine>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.of(context).disableAnimations;
    if (reduced) {
      // Reduced motion: still image of the route, no travel.
      return SizedBox(
        height: widget.height,
        child: CustomPaint(
          painter: _RouteLinePainter(
            progress: 0.5,
            state: widget.state,
            color: widget.color ?? Theme.of(context).colorScheme.primary,
            accent: widget.accent ?? Theme.of(context).colorScheme.secondary,
            pulse: 0,
          ),
        ),
      );
    }
    return SizedBox(
      height: widget.height,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final t = _controller.value;
          final progress = widget.state == RouteLineState.waiting
              ? 0.0
              : widget.state == RouteLineState.success
                  ? 1.0
                  : t;
          final pulse = widget.state == RouteLineState.waiting
              ? (0.5 + 0.5 * math.sin(t * math.pi * 4))
              : 0.0;
          return CustomPaint(
            painter: _RouteLinePainter(
              progress: progress,
              state: widget.state,
              color: widget.color ?? Theme.of(context).colorScheme.primary,
              accent:
                  widget.accent ?? Theme.of(context).colorScheme.secondary,
              pulse: pulse,
            ),
          );
        },
      ),
    );
  }
}

class _RouteLinePainter extends CustomPainter {
  _RouteLinePainter({
    required this.progress,
    required this.state,
    required this.color,
    required this.accent,
    required this.pulse,
  });

  final double progress;
  final RouteLineState state;
  final Color color;
  final Color accent;
  final double pulse;

  Offset _pointOnCurve(Size size, double t) {
    // Gentle S-curve across the view.
    final x = size.width * 0.08 + t * size.width * 0.84;
    final y = size.height * 0.5 +
        math.sin(t * math.pi) * -size.height * 0.18 +
        math.sin(t * math.pi * 2) * size.height * 0.06;
    return Offset(x, y);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final roadPaint = Paint()
      ..color = color.withValues(alpha: 0.35)
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    // Dashed road: draw the curve as short segments.
    const steps = 48;
    for (var i = 0; i < steps; i += 2) {
      final a = _pointOnCurve(size, i / steps);
      final b = _pointOnCurve(size, (i + 1) / steps);
      canvas.drawLine(a, b, roadPaint);
    }

    // Start + end markers.
    final start = _pointOnCurve(size, 0);
    final end = _pointOnCurve(size, 1);
    canvas.drawCircle(start, 6, Paint()..color = accent);
    canvas.drawCircle(end, 6, Paint()..color = accent);
    canvas.drawCircle(
      end,
      11,
      Paint()
        ..color = accent.withValues(alpha: 0.25)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );

    // Travelling pin.
    final pin = _pointOnCurve(size, progress.clamp(0, 1));
    if (state == RouteLineState.waiting && pulse > 0) {
      canvas.drawCircle(
        pin,
        10 + pulse * 8,
        Paint()
          ..color = color.withValues(alpha: 0.35 * (1 - pulse))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
    if (state == RouteLineState.success) {
      canvas.drawCircle(
        pin,
        16,
        Paint()
          ..color = color.withValues(alpha: 0.4)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
    final pinPaint = Paint()..color = color;
    canvas.drawCircle(pin, 8, pinPaint);
    canvas.drawCircle(pin, 3, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_RouteLinePainter old) =>
      old.progress != progress || old.pulse != pulse || old.state != state;
}
