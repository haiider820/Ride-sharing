import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:haider_ui/haider_ui.dart';

import '../core/validation.dart';
import '../providers.dart';
import '../widgets/route_line.dart';

String _friendlyError(Object error) {
  final text = error.toString();
  for (final prefix in const [
    'StateError: ',
    'Bad state: ',
    'ApiException: ',
    'Exception: ',
  ]) {
    if (text.startsWith(prefix)) return text.substring(prefix.length);
  }
  return text;
}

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
    try {
      await ref.read(authProvider.notifier).restore();
    } catch (_) {
      // A failed restore must never trap the user on the splash.
    }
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

/// Shared full-scene auth frame: drawn road at dusk, frosted card.
class _AuthFrame extends StatelessWidget {
  const _AuthFrame({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          CustomPaint(painter: _LoginScenePainter()),
          SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(HaiderSpacing.s24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: Alignment.topLeft,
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
                  const SizedBox(height: HaiderSpacing.s48),
                  ClipRRect(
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
                          children: children,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Login (Rule 14): email + password, one primary CTA. No fade on success —
/// straight to home, or profile setup when the city is still missing.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final emailErr = validateEmail(_email.text);
    if (emailErr != null) {
      setState(() => _error = emailErr);
      return;
    }
    if (_password.text.isEmpty) {
      setState(() => _error = 'Enter your password.');
      return;
    }
    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      final user = await ref.read(authRepoProvider).signIn(
            email: _email.text,
            password: _password.text,
          );
      await ref.read(authProvider.notifier).signIn(user);
      if (!mounted) return;
      Navigator.pushNamedAndRemoveUntil(
        context,
        user.isProfileComplete ? '/home' : '/profile-setup',
        (_) => false,
      );
    } catch (e) {
      if (mounted) setState(() => _error = _friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    return _AuthFrame(
      children: [
        const Text('Welcome back', style: HaiderText.title),
        const SizedBox(height: HaiderSpacing.s8),
        Text(
          'Log in with your email and password.',
          style: HaiderText.small.copyWith(color: p.inkMuted),
        ),
        const SizedBox(height: HaiderSpacing.s16),
        HaiderTextField(
          label: 'Email',
          hint: 'you@example.com',
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: HaiderSpacing.s16),
        HaiderTextField(
          label: 'Password',
          hint: 'Your password',
          controller: _password,
          obscureText: true,
          textInputAction: TextInputAction.done,
          errorText: _error,
          onSubmitted: (_) => _submit(),
        ),
        const SizedBox(height: HaiderSpacing.s16),
        HaiderButton(
          label: 'Log in',
          loading: _busy,
          onPressed: _busy ? null : _submit,
        ),
        const SizedBox(height: HaiderSpacing.s8),
        HaiderButton.ghost(
          label: 'New here? Create an account',
          onPressed: _busy
              ? null
              : () => Navigator.pushReplacementNamed(context, '/signup'),
        ),
      ],
    );
  }
}

/// Sign up: name, email and password. A missing city sends the new user
/// to the one-step profile setup before posting is unlocked.
class SignupScreen extends ConsumerStatefulWidget {
  const SignupScreen({super.key});

  @override
  ConsumerState<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends ConsumerState<SignupScreen> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final error = validateDisplayName(_name.text) ??
        validateEmail(_email.text) ??
        validatePassword(_password.text) ??
        (_confirm.text != _password.text ? 'Passwords do not match.' : null);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      final user = await ref.read(authRepoProvider).signUp(
            name: _name.text,
            email: _email.text,
            password: _password.text,
          );
      await ref.read(authProvider.notifier).signIn(user);
      if (!mounted) return;
      Navigator.pushNamedAndRemoveUntil(
        context,
        user.isProfileComplete ? '/home' : '/profile-setup',
        (_) => false,
      );
    } catch (e) {
      if (mounted) setState(() => _error = _friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    return _AuthFrame(
      children: [
        const Text('Create your account', style: HaiderText.title),
        const SizedBox(height: HaiderSpacing.s8),
        Text(
          'One account, then post a trip or ask to join one.',
          style: HaiderText.small.copyWith(color: p.inkMuted),
        ),
        const SizedBox(height: HaiderSpacing.s16),
        HaiderTextField(
          label: 'Full name',
          hint: 'Ayesha Khan',
          controller: _name,
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: HaiderSpacing.s16),
        HaiderTextField(
          label: 'Email',
          hint: 'you@example.com',
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: HaiderSpacing.s16),
        HaiderTextField(
          label: 'Password',
          hint: 'At least 8 characters',
          controller: _password,
          obscureText: true,
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: HaiderSpacing.s16),
        HaiderTextField(
          label: 'Confirm password',
          hint: 'Repeat your password',
          controller: _confirm,
          obscureText: true,
          textInputAction: TextInputAction.done,
          errorText: _error,
          onSubmitted: (_) => _submit(),
        ),
        const SizedBox(height: HaiderSpacing.s16),
        HaiderButton(
          label: 'Create account',
          loading: _busy,
          onPressed: _busy ? null : _submit,
        ),
        const SizedBox(height: HaiderSpacing.s8),
        HaiderButton.ghost(
          label: 'I already have an account',
          onPressed: _busy
              ? null
              : () => Navigator.pushReplacementNamed(context, '/login'),
        ),
      ],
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
