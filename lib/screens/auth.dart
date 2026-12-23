import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:haider_ui/haider_ui.dart';

import '../core/validation.dart';
import '../providers.dart';
import '../widgets/route_line.dart';
import '../widgets/pill.dart';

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

class _SplashScreenState extends ConsumerState<SplashScreen>
    with SingleTickerProviderStateMixin {
  /// Total length of the wordmark animation (the design spec is ~2 s).
  static const _introMs = 2000;
  late final AnimationController _intro;
  late final List<Animation<double>> _letters;
  late final Animation<double> _tagline;

  @override
  void initState() {
    super.initState();
    // Ported one-to-one from the animated wordmark design: each glyph runs
    // 550 ms of ease-out-expo, staggered 230 ms, then the tagline follows.
    _intro = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: _introMs),
    );
    const start = 150.0;
    const step = 230.0;
    const run = 550.0;
    _letters = List.generate(5, (i) {
      final from = (start + i * step) / _introMs;
      final to = (start + i * step + run) / _introMs;
      return CurvedAnimation(
        parent: _intro,
        curve: Interval(from, to, curve: const Cubic(0.22, 1, 0.36, 1)),
      );
    });
    _tagline = CurvedAnimation(
      parent: _intro,
      curve: const Interval(0.78, 0.98, curve: Curves.easeOut),
    );
    _intro.forward();
    _go();
  }

  @override
  void dispose() {
    _intro.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    final stopwatch = Stopwatch()..start();
    try {
      await ref.read(authProvider.notifier).restore();
    } catch (_) {
      // A failed restore must never trap the user on the splash.
    }
    final remaining = const Duration(milliseconds: 2100) - stopwatch.elapsed;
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
    // The splash is a brand moment, so it keeps its own ink-and-amber look
    // in both themes (opaque: the home screen must never show through).
    const ink = Color(0xFF0B0B10);
    const paper = Color(0xFFF5F5F7);
    return Scaffold(
      backgroundColor: ink,
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0, -0.25),
            radius: 1.15,
            colors: [Color(0xFF23222E), ink],
          ),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < _letters.length; i++) ...[
                    if (i > 0) const SizedBox(width: 4),
                    _AnimatedGlyph(
                      animation: _letters[i],
                      child: Image.asset(
                        'assets/brand/letters/safar_$i.png',
                        height: 92,
                        fit: BoxFit.contain,
                        semanticLabel: i == 0 ? 'Safar' : null,
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: HaiderSpacing.s12),
              FadeTransition(
                opacity: _tagline,
                child: Text(
                  'Post a trip. Find companions.',
                  style: TextStyle(
                    fontSize: 15,
                    color: paper.withValues(alpha: 0.55),
                  ),
                ),
              ),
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
      icon: CupertinoIcons.plus_square,
      title: 'Post your trip',
      body: 'Going to Rawalpindi tomorrow at 3 PM? Say so in one status.',
    ),
    (
      icon: CupertinoIcons.person_badge_plus,
      title: 'Choose who joins',
      body: 'See who asks to join, check their profile, then accept.',
    ),
    (
      icon: CupertinoIcons.bubble_left_fill,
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
              Pill(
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
                Pill.ghost(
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
      backgroundColor: p.background,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            HaiderSpacing.s24,
            HaiderSpacing.s32,
            HaiderSpacing.s24,
            HaiderSpacing.s24,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Image.asset(
                  p.isLight
                      ? 'assets/brand/safar_wordmark_dark.png'
                      : 'assets/brand/safar_wordmark_light.png',
                  height: 30,
                  fit: BoxFit.contain,
                  semanticLabel: 'Safar',
                ),
              ),
              const SizedBox(height: HaiderSpacing.s48),
              ...children,
            ],
          ),
        ),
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
  bool _showPassword = false;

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
        _PasswordField(
          controller: _password,
          visible: _showPassword,
          onToggle: () => setState(() => _showPassword = !_showPassword),
          hint: 'Your password',
          textInputAction: TextInputAction.done,
          errorText: _error,
          onSubmitted: (_) => _submit(),
        ),
        const SizedBox(height: HaiderSpacing.s16),
        Pill(
          label: 'Log in',
          loading: _busy,
          onPressed: _busy ? null : _submit,
        ),
        const SizedBox(height: HaiderSpacing.s8),
        Pill.ghost(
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
  String? _gender;
  String? _error;
  bool _busy = false;
  bool _showPassword = false;
  bool _showConfirm = false;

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
        (_confirm.text != _password.text ? 'Passwords do not match.' : null) ??
        (_gender == null ? 'Choose your gender.' : null);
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
            gender: _gender,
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
        Text(
          'Gender',
          style: HaiderText.label.copyWith(color: p.ink),
        ),
        const SizedBox(height: HaiderSpacing.s8),
        Row(
          children: [
            Expanded(
              child: _GenderOption(
                label: 'Male',
                icon: Icons.male_rounded,
                color: const Color(0xFF007AFF),
                selected: _gender == 'male',
                onTap: () => setState(() => _gender = 'male'),
              ),
            ),
            const SizedBox(width: HaiderSpacing.s8),
            Expanded(
              child: _GenderOption(
                label: 'Female',
                icon: Icons.female_rounded,
                color: const Color(0xFFFF2D55),
                selected: _gender == 'female',
                onTap: () => setState(() => _gender = 'female'),
              ),
            ),
            const SizedBox(width: HaiderSpacing.s8),
            Expanded(
              child: _GenderOption(
                label: 'Other',
                icon: Icons.person_outline_rounded,
                color: p.inkMuted,
                selected: _gender == 'other',
                onTap: () => setState(() => _gender = 'other'),
              ),
            ),
          ],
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
        _PasswordField(
          controller: _password,
          visible: _showPassword,
          onToggle: () => setState(() => _showPassword = !_showPassword),
          hint: 'At least 8 characters',
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: HaiderSpacing.s16),
        _PasswordField(
          label: 'Confirm password',
          controller: _confirm,
          visible: _showConfirm,
          onToggle: () => setState(() => _showConfirm = !_showConfirm),
          hint: 'Repeat your password',
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _submit(),
        ),
        if (_error != null) ...[
          const SizedBox(height: HaiderSpacing.s8),
          Text(
            _error!,
            style: HaiderText.small.copyWith(
              color: HaiderStatus.of(HaiderStatusKind.danger, p),
            ),
          ),
        ],
        const SizedBox(height: HaiderSpacing.s16),
        Pill(
          label: 'Create account',
          loading: _busy,
          onPressed: _busy ? null : _submit,
        ),
        const SizedBox(height: HaiderSpacing.s8),
        Pill.ghost(
          label: 'I already have an account',
          onPressed: _busy
              ? null
              : () => Navigator.pushReplacementNamed(context, '/login'),
        ),
      ],
    );
  }
}


/// One gender choice: blue for men, pink for women, neutral for other.
class _GenderOption extends StatelessWidget {
  const _GenderOption({
    required this.label,
    required this.icon,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(vertical: HaiderSpacing.s12),
          decoration: BoxDecoration(
            color: selected ? color.withValues(alpha: 0.12) : p.surfaceHigh,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? color : Colors.transparent,
              width: 1.5,
            ),
          ),
          child: Column(
            children: [
              Icon(icon, size: 26, color: selected ? color : p.inkMuted),
              const SizedBox(height: HaiderSpacing.s4),
              Text(
                label,
                style: HaiderText.small.copyWith(
                  color: selected ? color : p.ink,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One glyph of the animated wordmark: the exact motion from the design
/// spec - rise 22 px, scale 0.94 -> 1 and unblur 4 px -> 0, driven by its
/// own staggered animation.
class _AnimatedGlyph extends StatelessWidget {
  const _AnimatedGlyph({required this.animation, required this.child});

  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) {
        final t = animation.value;
        final blur = (1 - t) * 4;
        return Opacity(
          opacity: t.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, 22 * (1 - t)),
            child: Transform.scale(
              scale: 0.94 + 0.06 * t,
              child: ImageFiltered(
                imageFilter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
                child: child,
              ),
            ),
          ),
        );
      },
      child: child,
    );
  }
}

/// Password field with an eye toggle (the kit field has no suffix slot, so
/// the button sits beside it).
class _PasswordField extends StatelessWidget {
  const _PasswordField({
    required this.controller,
    required this.visible,
    required this.onToggle,
    this.label = 'Password',
    this.hint,
    this.textInputAction,
    this.errorText,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final bool visible;
  final VoidCallback onToggle;
  final String label;
  final String? hint;
  final TextInputAction? textInputAction;
  final String? errorText;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: HaiderTextField(
            label: label,
            hint: hint,
            controller: controller,
            obscureText: !visible,
            textInputAction: textInputAction,
            errorText: errorText,
            onSubmitted: onSubmitted,
          ),
        ),
        const SizedBox(width: HaiderSpacing.s4),
        IconButton(
          tooltip: visible ? 'Hide password' : 'Show password',
          icon: Icon(
            visible ? CupertinoIcons.eye_slash_fill : CupertinoIcons.eye_fill,
          ),
          onPressed: onToggle,
        ),
      ],
    );
  }
}
