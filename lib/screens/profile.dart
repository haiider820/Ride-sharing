import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:haider_ui/haider_ui.dart';
import 'package:image_picker/image_picker.dart';

import '../core/validation.dart';
import '../models/models.dart';
import '../providers.dart';
import '../widgets/common.dart';
import '../widgets/upload_fill_button.dart';

/// Profile (work screen): own or another user's identity, rating history,
/// trip count. Rating starts at 0 and only moves through real reviews.
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key, this.userId});

  final String? userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(authProvider);
    final id = userId ?? me?.id;
    if (id == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Profile')),
        body: const Center(child: Text('Log in to see your profile.')),
      );
    }
    final isMine = me?.id == id;
    return Scaffold(
      appBar: AppBar(
        title: Text(isMine ? 'My profile' : 'Profile'),
        actions: [
          if (isMine)
            IconButton(
              icon: const Icon(Icons.settings_rounded),
              tooltip: 'Settings',
              onPressed: () => Navigator.pushNamed(context, '/settings'),
            )
          else
            IconButton(
              icon: const Icon(Icons.flag_rounded),
              tooltip: 'Report',
              onPressed: () =>
                  Navigator.pushNamed(context, '/report', arguments: id),
            ),
        ],
      ),
      body: FutureBuilder<AppUser?>(
        future: ref.watch(rideRepoProvider).getUser(id),
        builder: (context, snap) {
          final user = snap.data;
          if (user == null) {
            return const Padding(
              padding: EdgeInsets.all(HaiderSpacing.s16),
              child: HaiderSkeleton.card(),
            );
          }
          return _ProfileBody(user: user, isMine: isMine);
        },
      ),
    );
  }
}

class _ProfileBody extends ConsumerWidget {
  const _ProfileBody({required this.user, required this.isMine});

  final AppUser user;
  final bool isMine;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.haider;
    // Admins run the platform: reviews, wallet, driver centre and SOS are
    // rider features and have no meaning for them.
    final isAdmin = user.isAdmin;
    return ListView(
      padding: const EdgeInsets.all(HaiderSpacing.s16),
      children: [
        Column(
          children: [
            // The face first...
            UserAvatar(user: user, size: 96),
            // ...and the way to change it right under it.
            if (isMine) ...[
              const SizedBox(height: HaiderSpacing.s8),
              const _AvatarUploadButton(),
            ],
            const SizedBox(height: HaiderSpacing.s16),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    user.name,
                    style: HaiderText.title,
                    textAlign: TextAlign.center,
                  ),
                ),
                if (user.isVerified || user.isDriverVerified) ...[
                  const SizedBox(width: HaiderSpacing.s4),
                  Icon(
                    Icons.verified_rounded,
                    size: 20,
                    color: p.primary,
                    semanticLabel: user.isDriverVerified
                        ? 'Verified driver'
                        : 'Verified',
                  ),
                ],
                if (isMine)
                  TextButton(
                    onPressed: () =>
                        Navigator.pushNamed(context, '/edit-profile'),
                    child: Text(
                      user.isProfileComplete ? 'Edit profile' : 'Complete profile',
                    ),
                  ),
              ],
            ),
            if (user.city != null)
              Text(
                user.city!,
                style: HaiderText.small.copyWith(color: p.inkMuted),
              ),
            if (!isAdmin && user.isDriverVerified)
              Text(
                'Verified driver${user.vehicleModel == null ? '' : ' · ${user.vehicleModel}'}',
                style: HaiderText.small.copyWith(color: p.primary),
              ),
            if (!isAdmin)
              Text(
                user.ratingCount > 0
                    ? '${user.rating.toStringAsFixed(1)} · ${user.ratingCount} reviews · ${user.tripCount} trips'
                    : 'No reviews yet',
                style: HaiderText.small.copyWith(color: p.inkMuted),
              ),
            if (!isMine) ...[
              const SizedBox(height: HaiderSpacing.s8),
              TextButton(
                onPressed: () => Navigator.pushNamed(
                  context,
                  '/report',
                  arguments: user.id,
                ),
                child: const Text('Report this user'),
              ),
            ],
          ],
        ),
        // Reviews live behind this button, not on the profile itself.
        if (!isAdmin) ...[
          const SizedBox(height: HaiderSpacing.s24),
          Center(
            child: HaiderButton.secondary(
              label: user.ratingCount > 0
                  ? 'Reviews · ${user.rating.toStringAsFixed(1)} (${user.ratingCount})'
                  : 'Reviews',
              icon: Icons.star_rounded,
              expand: false,
              onPressed: () => Navigator.pushNamed(
                context,
                '/reviews',
                arguments: user.id,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Upload/replace the profile photo straight from the profile screen.
class _AvatarUploadButton extends ConsumerStatefulWidget {
  const _AvatarUploadButton();

  @override
  ConsumerState<_AvatarUploadButton> createState() =>
      _AvatarUploadButtonState();
}

class _AvatarUploadButtonState extends ConsumerState<_AvatarUploadButton> {
  double? _progress;
  String? _error;

  Future<void> _pick() async {
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1024,
        imageQuality: 85,
      );
      if (picked == null) return;
      setState(() {
        _progress = 0;
        _error = null;
      });
      await ref.read(extrasRepoProvider).uploadAvatar(
        picked.path,
        onProgress: (progress) {
          if (mounted) setState(() => _progress = progress);
        },
      );
      // The new photo URL lives on the account, so re-read it.
      await ref.read(authProvider.notifier).refresh();
      if (mounted) {
        HaiderToast.show(context, 'Photo updated',
            kind: HaiderStatusKind.success);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = e
            .toString()
            .replaceFirst('StateError: ', '')
            .replaceFirst('ApiException: ', ''));
      }
    } finally {
      if (mounted) setState(() => _progress = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    return Column(
      children: [
        UploadFillButton(
          label: 'Update photo',
          icon: Icons.photo_camera_rounded,
          progress: _progress,
          onPressed: _progress == null ? _pick : null,
        ),
        if (_error != null) ...[
          const SizedBox(height: HaiderSpacing.s4),
          Text(
            _error!,
            style: HaiderText.small.copyWith(
              color: HaiderStatus.of(HaiderStatusKind.danger, p),
            ),
          ),
        ],
      ],
    );
  }
}

/// Full reviews list for a user (opened from the profile's Reviews button).
class ReviewsScreen extends ConsumerWidget {
  const ReviewsScreen({super.key, required this.userId});

  final String userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('Reviews')),
      body: ListView(
        padding: const EdgeInsets.all(HaiderSpacing.s16),
        children: [_ReviewsList(userId: userId)],
      ),
    );
  }
}

class _ReviewsList extends ConsumerWidget {
  const _ReviewsList({required this.userId});

  final String userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FutureBuilder<List<Review>>(
      future: ref.watch(rideRepoProvider).reviewsForUser(userId),
      builder: (context, snap) {
        final reviews = snap.data ?? [];
        if (reviews.isEmpty) {
          return Text(
            'No reviews yet.',
            style: HaiderText.small.copyWith(color: context.haider.inkMuted),
          );
        }
        return Column(
          children: reviews
              .map(
                (r) => HaiderListRow(
                  title: '${'★' * r.rating}${'☆' * (5 - r.rating)}',
                  subtitle: r.comment.isEmpty ? null : r.comment,
                  icon: Icons.star_rounded,
                  trailingText: timeAgo(r.createdAt),
                ),
              )
              .toList(),
        );
      },
    );
  }
}

/// Edit profile — also the one-step setup after sign-up.
/// Name + city are required; photo URL and bio are optional.
/// Completing it unlocks Post Status and Request to Join immediately,
/// with no app restart (providers re-read the user).
class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key, this.isSetup = false});

  final bool isSetup;

  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  late final TextEditingController _name;
  late final TextEditingController _city;
  late final TextEditingController _bio;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final me = ref.read(authProvider);
    _name = TextEditingController(
      text: me?.name == 'Traveller' ? '' : (me?.name ?? ''),
    );
    _city = TextEditingController(text: me?.city ?? '');
    _bio = TextEditingController(text: me?.bio ?? '');
  }

  @override
  void dispose() {
    _name.dispose();
    _city.dispose();
    _bio.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final me = ref.read(authProvider);
    if (me == null) return;
    final nameErr = validateDisplayName(_name.text);
    // Name + city are the gating fields; photo and bio are optional.
    final cityErr = validateCity(_city.text);
    if (nameErr != null || cityErr != null) {
      setState(() => _error = nameErr ?? cityErr);
      return;
    }
    setState(() {
      _error = null;
      _saving = true;
    });
    try {
      await ref
          .read(authProvider.notifier)
          .updateProfile(
            me.copyWith(
              name: _name.text.trim(),
              city: _city.text.trim(),
              bio: _bio.text.trim().isEmpty ? null : _bio.text.trim(),
            ),
          );
      if (!mounted) return;
      if (widget.isSetup) {
        Navigator.pushNamedAndRemoveUntil(context, '/home', (_) => false);
      } else {
        Navigator.pop(context);
      }
      HaiderToast.show(
        context,
        'Profile saved — posting and requesting are now unlocked.',
        kind: HaiderStatusKind.success,
      );
    } catch (e) {
      setState(() => _error = e.toString().replaceFirst('StateError: ', ''));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isSetup ? 'Set up your profile' : 'Edit profile'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(HaiderSpacing.s16),
          children: [
            if (widget.isSetup) ...[
              Text(
                'One step before you ride. Your name and city help other '
                'travellers know who they are travelling with.',
                style: HaiderText.body.copyWith(color: p.inkMuted),
              ),
              const SizedBox(height: HaiderSpacing.s24),
            ],
            HaiderTextField(
              label: 'Full name',
              hint: 'Ayesha Khan',
              controller: _name,
            ),
            const SizedBox(height: HaiderSpacing.s16),
            HaiderTextField(
              label: 'Home city',
              hint: 'Lahore',
              controller: _city,
            ),
            const SizedBox(height: HaiderSpacing.s16),
            HaiderTextField(
              label: 'Bio (optional)',
              hint: 'Weekend traveller, Lahore to Islamabad.',
              controller: _bio,
              maxLines: 2,
            ),
            if (_error != null) ...[
              const SizedBox(height: HaiderSpacing.s16),
              Text(
                _error!,
                style: HaiderText.small.copyWith(
                  color: HaiderStatus.of(HaiderStatusKind.danger, p),
                ),
              ),
            ],
            const SizedBox(height: HaiderSpacing.s24),
            HaiderButton(
              label: widget.isSetup ? 'Complete profile' : 'Save',
              loading: _saving,
              onPressed: _saving ? null : _save,
            ),
            if (widget.isSetup) ...[
              const SizedBox(height: HaiderSpacing.s8),
              HaiderButton.ghost(
                label: 'Browse rides first',
                onPressed: () => Navigator.pushNamedAndRemoveUntil(
                  context,
                  '/home',
                  (_) => false,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Rate & review a finished trip. One review per ride per user, only for
/// a trip you were part of — enforced in the repository.
class RateReviewScreen extends ConsumerStatefulWidget {
  const RateReviewScreen({
    super.key,
    required this.rideStatusId,
    required this.toUserId,
  });

  final String rideStatusId;
  final String toUserId;

  @override
  ConsumerState<RateReviewScreen> createState() => _RateReviewScreenState();
}

class _RateReviewScreenState extends ConsumerState<RateReviewScreen> {
  int _rating = 5;
  final _comment = TextEditingController();
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final me = ref.read(authProvider);
    if (me == null) return;
    setState(() {
      _error = null;
      _saving = true;
    });
    try {
      await ref
          .read(rideRepoProvider)
          .submitReview(
            Review(
              id: '',
              rideStatusId: widget.rideStatusId,
              fromUserId: me.id,
              toUserId: widget.toUserId,
              rating: _rating,
              comment: _comment.text,
              createdAt: DateTime.now(),
            ),
          );
      if (!mounted) return;
      Navigator.pop(context, true);
      HaiderToast.show(
        context,
        'Thanks — review submitted.',
        kind: HaiderStatusKind.success,
      );
    } catch (e) {
      setState(() => _error = e.toString().replaceFirst('StateError: ', ''));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    return Scaffold(
      appBar: AppBar(title: const Text('Rate your trip')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(HaiderSpacing.s16),
          children: [
            const Text('How was the trip?', style: HaiderText.title),
            const SizedBox(height: HaiderSpacing.s16),
            Row(
              children: List.generate(5, (i) {
                final star = i + 1;
                return IconButton(
                  icon: Icon(
                    star <= _rating
                        ? Icons.star_rounded
                        : Icons.star_border_rounded,
                    size: 32,
                  ),
                  color: p.accent,
                  tooltip: '$star star${star == 1 ? '' : 's'}',
                  onPressed: () => setState(() => _rating = star),
                );
              }),
            ),
            const SizedBox(height: HaiderSpacing.s16),
            HaiderTextField(
              label: 'Comment (optional)',
              hint: 'On time, easy to talk to.',
              controller: _comment,
              maxLines: 3,
            ),
            if (_error != null) ...[
              const SizedBox(height: HaiderSpacing.s16),
              Text(
                _error!,
                style: HaiderText.small.copyWith(
                  color: HaiderStatus.of(HaiderStatusKind.danger, p),
                ),
              ),
            ],
            const SizedBox(height: HaiderSpacing.s24),
            HaiderButton(
              label: 'Submit rating',
              loading: _saving,
              onPressed: _saving ? null : _submit,
            ),
          ],
        ),
      ),
    );
  }
}

/// Settings (work screen): notifications, privacy, blocked users.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _push = true;
  bool _showCity = true;

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(authProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(HaiderSpacing.s16),
        children: [
          const Text('Notifications', style: HaiderText.section),
          SwitchListTile(
            title: Text('Push notifications', style: HaiderText.body),
            subtitle: Text(
              'New requests, acceptances and messages.',
              style: HaiderText.small.copyWith(color: context.haider.inkMuted),
            ),
            value: _push,
            onChanged: (v) => setState(() => _push = v),
            contentPadding: EdgeInsets.zero,
          ),
          const SizedBox(height: HaiderSpacing.s24),
          const Text('Appearance', style: HaiderText.section),
          SwitchListTile(
            title: Text('Light theme', style: HaiderText.body),
            subtitle: Text(
              'A bright paper theme for daylight. Off keeps the dark road theme.',
              style: HaiderText.small.copyWith(color: context.haider.inkMuted),
            ),
            value: ref.watch(lightThemeProvider),
            onChanged: (v) {
              ref.read(lightThemeProvider.notifier).state = v;
              // Saved so the choice survives a restart.
              ref.read(sessionStoreProvider).saveLightTheme(v);
            },
            contentPadding: EdgeInsets.zero,
          ),
          const SizedBox(height: HaiderSpacing.s24),
          const Text('Privacy', style: HaiderText.section),
          SwitchListTile(
            title: Text('Show my city on my profile', style: HaiderText.body),
            value: _showCity,
            onChanged: (v) => setState(() => _showCity = v),
            contentPadding: EdgeInsets.zero,
          ),
          if (me != null && !me.isAdmin) ...[
            const SizedBox(height: HaiderSpacing.s24),
            const Text('Riding', style: HaiderText.section),
            _SettingsLink(
              icon: Icons.account_balance_wallet_rounded,
              label: 'Wallet',
              onTap: () => Navigator.pushNamed(context, '/wallet'),
            ),
            _SettingsLink(
              icon: Icons.directions_car_rounded,
              label: 'Driver centre',
              onTap: () => Navigator.pushNamed(context, '/driver'),
            ),
            _SettingsLink(
              icon: Icons.sos_rounded,
              label: 'Safety & SOS',
              onTap: () => Navigator.pushNamed(context, '/safety'),
            ),
          ],
          const SizedBox(height: HaiderSpacing.s24),
          const Text('Blocked users', style: HaiderText.section),
          const SizedBox(height: HaiderSpacing.s8),
          _BlockedList(meId: me?.id),
          const SizedBox(height: HaiderSpacing.s24),
          HaiderButton.ghost(
            label: 'About CO-Ride',
            onPressed: () {
              showDialog<void>(
                context: context,
                builder: (context) => const AlertDialog(
                  title: Text('CO-Ride'),
                  content: Text(
                    'Post a trip, find companions, travel together.\n'
                    'Version 1.0 — carpool matching, fares, wallet, driver '
                    'verification and safety tools.',
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: HaiderSpacing.s24),
          // Signing out lives here, not on the profile page.
          HaiderButton.secondary(
            label: 'Log out',
            icon: Icons.logout_rounded,
            onPressed: () async {
              await ref.read(authProvider.notifier).signOut();
              if (context.mounted) {
                Navigator.pushNamedAndRemoveUntil(
                  context,
                  '/login',
                  (_) => false,
                );
              }
            },
          ),
        ],
      ),
    );
  }
}

/// A settings row that opens another screen (squared icon + label).
class _SettingsLink extends StatelessWidget {
  const _SettingsLink({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: p.primary),
      title: Text(label, style: HaiderText.body),
      trailing: Icon(Icons.chevron_right_rounded, color: p.inkMuted),
      onTap: onTap,
    );
  }
}

class _BlockedList extends ConsumerWidget {
  const _BlockedList({required this.meId});

  final String? meId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (meId == null) return const SizedBox.shrink();
    return FutureBuilder<Set<String>>(
      future: ref.watch(rideRepoProvider).blockedBy(meId!),
      builder: (context, snap) {
        final blocked = snap.data ?? {};
        if (blocked.isEmpty) {
          return Text(
            'Nobody blocked. Blocked users can never see or request your statuses.',
            style: HaiderText.small.copyWith(color: context.haider.inkMuted),
          );
        }
        return Column(
          children: blocked
              .map(
                (id) => HaiderListRow(
                  title: id,
                  icon: Icons.block_rounded,
                  trailing: TextButton(
                    onPressed: () async {
                      await ref.read(rideRepoProvider).unblockUser(meId!, id);
                      bumpRefresh(ref);
                    },
                    child: const Text('Unblock'),
                  ),
                ),
              )
              .toList(),
        );
      },
    );
  }
}

/// Report / block flow: categories from the spec. A report never reveals
/// the reporter's identity to the reported user; blocking hides both
/// users from each other immediately.
class ReportScreen extends ConsumerStatefulWidget {
  const ReportScreen({super.key, required this.reportedUserId});

  final String reportedUserId;

  @override
  ConsumerState<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends ConsumerState<ReportScreen> {
  ReportReason _reason = ReportReason.harassment;
  final _details = TextEditingController();
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  Future<void> _submit({required bool block}) async {
    final me = ref.read(authProvider);
    if (me == null) return;
    setState(() {
      _error = null;
      _saving = true;
    });
    try {
      await ref
          .read(rideRepoProvider)
          .reportUser(
            Report(
              id: '',
              reporterId: me.id,
              reportedUserId: widget.reportedUserId,
              reason: _reason,
              details: _details.text,
              createdAt: DateTime.now(),
            ),
          );
      if (block) {
        await ref
            .read(rideRepoProvider)
            .blockUser(me.id, widget.reportedUserId);
      }
      ref.invalidate(feedProvider);
      if (!mounted) return;
      Navigator.pop(context);
      HaiderToast.show(
        context,
        block ? 'Reported and blocked.' : 'Report sent. Thanks.',
        kind: HaiderStatusKind.success,
      );
    } catch (e) {
      setState(() => _error = e.toString().replaceFirst('StateError: ', ''));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    return Scaffold(
      appBar: AppBar(title: const Text('Report user')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(HaiderSpacing.s16),
          children: [
            const Text('What happened?', style: HaiderText.title),
            const SizedBox(height: HaiderSpacing.s16),
            Wrap(
              spacing: HaiderSpacing.s8,
              runSpacing: HaiderSpacing.s8,
              children: ReportReason.values.map((r) {
                return HaiderChoiceChip(
                  label: r.label,
                  selected: _reason == r,
                  onSelected: (_) => setState(() => _reason = r),
                );
              }).toList(),
            ),
            const SizedBox(height: HaiderSpacing.s16),
            HaiderTextField(
              label: 'Details (optional)',
              hint: 'What happened, briefly',
              controller: _details,
              maxLines: 3,
            ),
            if (_error != null) ...[
              const SizedBox(height: HaiderSpacing.s16),
              Text(
                _error!,
                style: HaiderText.small.copyWith(
                  color: HaiderStatus.of(HaiderStatusKind.danger, p),
                ),
              ),
            ],
            const SizedBox(height: HaiderSpacing.s24),
            HaiderButton(
              label: 'Submit report',
              loading: _saving,
              onPressed: _saving ? null : () => _submit(block: false),
            ),
            const SizedBox(height: HaiderSpacing.s8),
            HaiderButton.danger(
              label: 'Report and block',
              onPressed: _saving ? null : () => _submit(block: true),
            ),
            const SizedBox(height: HaiderSpacing.s8),
            Text(
              'Blocking hides you from each other immediately — they can never see or request your statuses again.',
              style: HaiderText.small.copyWith(color: p.inkMuted),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
