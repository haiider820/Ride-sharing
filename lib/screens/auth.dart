import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:haider_ui/haider_ui.dart';

import '../core/security.dart';
import '../core/validation.dart';
import '../providers.dart';
import '../widgets/route_line.dart';

/// Splash (hero): the route-line is the one living thing. Lasts only as
/// long as the session restore takes (max 2 s), then routes by auth state.
class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> {
  @override
  void initState() {
    super.initState();
    _go();
  }

  Future<void> _go() async {
    final stopwatch = Stopwatch()..start();
    await ref.read(authProvider.notifier).restore();
    final remaining = const Duration(milliseconds: 1200) - stopwatch.elapsed;
    if (remaining > Duration.zero) await Future.delayed(remaining);
    if (!mounted) return;
    final user = ref.read(authProvider);
    Navigator.pushReplacementNamed(
      context,
      user == null ? '/onboarding' : '/home',
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(HaiderSpacing.s24),
          child: Column(
            children: [
              const Spacer(),
              const RouteLine(state: RouteLineState.idle, height: 180),
              const SizedBox(height: HaiderSpacing.s24),
              const Text('CO-Ride', style: HaiderText.display),
              const SizedBox(height: HaiderSpacing.s8),
              Text(
                'Post a trip. Find companions.',
                style: HaiderText.body.copyWith(color: p.inkMuted),
                textAlign: TextAlign.center,
              ),
              const Spacer(),
            ],
          ),
        ),
      ),
    );
  }
}

/// Onboarding (hero): 3 steps, one job — explain the idea. One CTA.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  int _page = 0;

  static const _steps = [
    (
      icon: Icons.post_add_rounded,
      title: 'Post your trip',
      body: 'Going to Rawalpindi tomorrow at 3 PM? Say so in one status.',
    ),
    (
      icon: Icons.group_add_rounded,
      title: 'Choose who joins',
      body: 'See who asks to join, check their profile, then accept.',
    ),
    (
      icon: Icons.chat_bubble_rounded,
      title: 'Chat, then travel',
      body: 'Chat opens after you accept. Agree the pickup, split the cost.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    final step = _steps[_page];
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(HaiderSpacing.s24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const RouteLine(state: RouteLineState.idle, height: 120),
              const SizedBox(height: HaiderSpacing.s32),
              Icon(step.icon, size: 48, color: p.primary),
              const SizedBox(height: HaiderSpacing.s16),
              Text(step.title, style: HaiderText.display),
              const SizedBox(height: HaiderSpacing.s8),
              Text(step.body, style: HaiderText.body),
              const Spacer(),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(
                  _steps.length,
                  (i) => Container(
                    width: i == _page ? 24 : 8,
                    height: 8,
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    decoration: BoxDecoration(
                      color: i == _page ? p.primary : p.border,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: HaiderSpacing.s24),
              HaiderButton(
                label: _page < _steps.length - 1 ? 'Next' : 'Get started',
                onPressed: () {
                  if (_page < _steps.length - 1) {
                    setState(() => _page++);
                  } else {
                    Navigator.pushReplacementNamed(context, '/login');
                  }
                },
              ),
              if (_page < _steps.length - 1) ...[
                const SizedBox(height: HaiderSpacing.s8),
                HaiderButton.ghost(
                  label: 'Skip',
                  onPressed: () =>
                      Navigator.pushReplacementNamed(context, '/login'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Login (Rule 14): full-scene background + frosted card, one title +
/// one CTA, living route-line logo top-left, no fade on success —
/// straight to home. Phone OTP only: no anonymous posting.
class PhoneLoginScreen extends ConsumerStatefulWidget {
  const PhoneLoginScreen({super.key});

  @override
  ConsumerState<PhoneLoginScreen> createState() => _PhoneLoginScreenState();
}

class _PhoneLoginScreenState extends ConsumerState<PhoneLoginScreen> {
  final _phone = TextEditingController();
  String? _error;
  bool _sending = false;

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final normalised = normalisePkPhone(_phone.text);
    if (normalised == null) {
      setState(() => _error = 'Enter a valid Pakistani mobile number, e.g. 0301-2345678.');
      return;
    }
    setState(() {
      _error = null;
      _sending = true;
    });
    try {
      await ref.read(authRepoProvider).sendOtp(normalised);
      if (!mounted) return;
      Navigator.pushNamed(context, '/otp', arguments: normalised);
    } catch (e) {
      setState(() => _error = e.toString().replaceFirst('StateError: ', ''));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Full-scene background: the road at dusk, drawn, no photo.
          CustomPaint(painter: _LoginScenePainter()),
          SafeArea(
            child: Column(
              children: [
                Align(
                  alignment: Alignment.topLeft,
                  child: Padding(
                    padding: const EdgeInsets.all(HaiderSpacing.s16),
                    child: SizedBox(
                      width: 120,
                      height: 48,
                      child: RouteLine(
                        state: RouteLineState.idle,
                        height: 48,
                        color: p.primary,
                        accent: p.accent,
                      ),
                    ),
                  ),
                ),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.all(HaiderSpacing.s24),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(32),
                    child: BackdropFilter(
                      filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                      child: Container(
                        padding: const EdgeInsets.all(HaiderSpacing.s16),
                        decoration: BoxDecoration(
                          color: p.surface.withValues(alpha: 0.82),
                          borderRadius: BorderRadius.circular(32),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.12),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text('Log in to CO-Ride',
                                style: HaiderText.title),
                            const SizedBox(height: HaiderSpacing.s16),
                            HaiderTextField(
                              label: 'Mobile number',
                              hint: '0301-2345678',
                              controller: _phone,
                              keyboardType: TextInputType.phone,
                              errorText: _error,
                              onSubmitted: (_) => _send(),
                            ),
                            const SizedBox(height: HaiderSpacing.s8),
                            Text(
                              'We send a 6-digit code by SMS. Your number is '
                              'only shown to people you travel with.',
                              style: HaiderText.small
                                  .copyWith(color: p.inkMuted),
                            ),
                            const SizedBox(height: HaiderSpacing.s16),
                            HaiderButton(
                              label: 'Send code',
                              loading: _sending,
                              onPressed: _sending ? null : _send,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const Spacer(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LoginScenePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final bg = Paint()..color = const Color(0xFF12102B);
    canvas.drawRect(Offset.zero & size, bg);
    // Dusk sky band.
    final sky = Paint()..color = const Color(0xFF2A1B4A);
    canvas.drawRect(
        Rect.fromLTWH(0, 0, size.width, size.height * 0.45), sky);
    // Sun: one orange disc, low on the horizon.
    canvas.drawCircle(
      Offset(size.width * 0.72, size.height * 0.42),
      36,
      Paint()..color = const Color(0xFFFF8A3D),
    );
    // Road: a dark band with a dashed centre line curving down.
    final road = Paint()..color = const Color(0xFF1E1B3A);
    final path = Path()
      ..moveTo(size.width * 0.35, size.height * 0.45)
      ..quadraticBezierTo(
        size.width * 0.55,
        size.height * 0.7,
        size.width * 0.5,
        size.height,
      )
      ..lineTo(size.width * 0.95, size.height)
      ..quadraticBezierTo(
        size.width * 0.85,
        size.height * 0.7,
        size.width * 0.75,
        size.height * 0.45,
      )
      ..close();
    canvas.drawPath(path, road);
    // Centre dashes.
    final dash = Paint()
      ..color = const Color(0xFF7DD3FC)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 5; i++) {
      final t = 0.5 + i * 0.1;
      final y = size.height * t;
      final x = size.width * (0.55 + (t - 0.5) * 0.1);
      canvas.drawLine(Offset(x, y), Offset(x + 2, y + 12), dash);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// OTP entry: 6 digits, resend after a 60 s cooldown. Demo build accepts
/// any 6-digit code and says so — production uses the FastAPI backend SMS OTP.
class OtpScreen extends ConsumerStatefulWidget {
  const OtpScreen({super.key, required this.phone});

  final String phone;

  @override
  ConsumerState<OtpScreen> createState() => _OtpScreenState();
}

class _OtpScreenState extends ConsumerState<OtpScreen> {
  final _code = TextEditingController();
  final _cooldown = OtpCooldown();
  String? _error;
  bool _verifying = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _cooldown.markSent();
    _timer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => mounted ? setState(() {}) : null,
    );
  }

  @override
  void dispose() {
    _code.dispose();
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _verify() async {
    if (!isValidOtp(_code.text)) {
      setState(() => _error = 'Enter the 6-digit code.');
      return;
    }
    setState(() {
      _error = null;
      _verifying = true;
    });
    try {
      final user = await ref
          .read(authRepoProvider)
          .verifyOtp(widget.phone, _code.text.trim());
      await ref.read(authProvider.notifier).signIn(user);
      if (!mounted) return;
      // Rule 14: no fade, no logo grow — straight on. Profile setup is
      // required before posting/requesting, but the feed stays browsable
      // as a preview, so setup offers a "browse first" way out.
      Navigator.pushNamedAndRemoveUntil(
        context,
        user.isProfileComplete ? '/home' : '/profile-setup',
        (_) => false,
      );
    } catch (e) {
      setState(() => _error = e.toString().replaceFirst('StateError: ', ''));
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
  }

  Future<void> _resend() async {
    if (!_cooldown.canResend) return;
    _cooldown.markSent();
    await ref.read(authRepoProvider).sendOtp(widget.phone);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    final remaining = _cooldown.remaining.inSeconds;
    final isApiMode = ref.watch(isApiModeProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Enter code')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(HaiderSpacing.s24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const RouteLine(state: RouteLineState.waiting, height: 96),
              const SizedBox(height: HaiderSpacing.s24),
              Text(
                'Code sent to ${maskPhone(widget.phone)}',
                style: HaiderText.body,
              ),
              const SizedBox(height: HaiderSpacing.s8),
              Text(
                isApiMode
                    ? 'Enter the 6-digit code sent to your phone by SMS.'
                    : 'Demo build: any 6-digit code works. In production this is '
                        'a real SMS code from the CO-Ride server.',
                style: HaiderText.small.copyWith(color: p.inkMuted),
              ),
              const SizedBox(height: HaiderSpacing.s24),
              HaiderTextField(
                label: '6-digit code',
                hint: '123456',
                controller: _code,
                keyboardType: TextInputType.number,
                errorText: _error,
                onSubmitted: (_) => _verify(),
              ),
              const Spacer(),
              HaiderButton(
                label: 'Verify & continue',
                loading: _verifying,
                onPressed: _verifying ? null : _verify,
              ),
              const SizedBox(height: HaiderSpacing.s8),
              HaiderButton.ghost(
                label: remaining > 0
                    ? 'Resend code in ${remaining}s'
                    : 'Resend code',
                onPressed: remaining > 0 ? null : _resend,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
