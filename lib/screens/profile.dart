import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:haider_ui/haider_ui.dart';

import '../core/validation.dart';
import '../models/models.dart';
import '../providers.dart';
import '../widgets/common.dart';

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
          if (!isMine)
            IconButton(
              icon: const Icon(Icons.flag_rounded),
              tooltip: 'Report',
              onPressed: () => Navigator.pushNamed(
                context,
                '/report',
                arguments: id,
              ),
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
    return ListView(
      padding: const EdgeInsets.all(HaiderSpacing.s16),
      children: [
        Row(
          children: [
            UserAvatar(user: user, size: 64),
            const SizedBox(width: HaiderSpacing.s16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(user.name, style: HaiderText.title),
                      ),
                      if (user.isVerified) ...[
                        const SizedBox(width: HaiderSpacing.s4),
                        Icon(Icons.verified_rounded,
                            size: 20, color: p.primary),
                      ],
                    ],
                  ),
                  if (user.city != null)
                    Text(user.city!,
                        style: HaiderText.small.copyWith(color: p.inkMuted)),
                  Text(
                    user.ratingCount > 0
                        ? '${user.rating.toStringAsFixed(1)} · ${user.ratingCount} reviews · ${user.tripCount} trips'
                        : 'No reviews yet',
                    style: HaiderText.small.copyWith(color: p.inkMuted),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (user.bio != null && user.bio!.isNotEmpty) ...[
          const SizedBox(height: HaiderSpacing.s16),
          Text(user.bio!, style: HaiderText.body),
        ],
        if (!user.isProfileComplete && isMine) ...[
          const SizedBox(height: HaiderSpacing.s16),
          HaiderBadge(
            label: 'Profile incomplete — add your name and photo',
            kind: HaiderStatusKind.warning,
            icon: Icons.warning_rounded,
          ),
        ],
        const SizedBox(height: HaiderSpacing.s24),
        if (isMine) ...[
          HaiderButton(
            label: user.isProfileComplete
                ? 'Edit profile'
                : 'Complete your profile',
            onPressed: () => Navigator.pushNamed(context, '/edit-profile'),
          ),
          const SizedBox(height: HaiderSpacing.s8),
          HaiderButton.secondary(
            label: 'Settings',
            onPressed: () => Navigator.pushNamed(context, '/settings'),
          ),
          const SizedBox(height: HaiderSpacing.s8),
          HaiderButton.ghost(
            label: 'Log out',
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
        ] else ...[
          HaiderButton.secondary(
            label: 'Report this user',
            onPressed: () => Navigator.pushNamed(
              context,
              '/report',
              arguments: user.id,
            ),
          ),
        ],
        const SizedBox(height: HaiderSpacing.s24),
        const Text('Reviews', style: HaiderText.section),
        const SizedBox(height: HaiderSpacing.s8),
        _ReviewsList(userId: user.id),
      ],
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
            style:
                HaiderText.small.copyWith(color: context.haider.inkMuted),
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

/// Edit profile — also the mandatory setup step after OTP login.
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
  late final TextEditingController _photo;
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
    _photo = TextEditingController(text: me?.photoUrl ?? '');
  }

  @override
  void dispose() {
    _name.dispose();
    _city.dispose();
    _bio.dispose();
    _photo.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final me = ref.read(authProvider);
    if (me == null) return;
    final nameErr = validateDisplayName(_name.text);
    // Photo is a required gating field: name + photo + phone-verified
    // is what unlocks posting and requesting.
    final photoErr = _photo.text.trim().isEmpty ? 'A photo is required.' : null;
    final cityErr = _city.text.trim().isEmpty
        ? null
        : validateCity(_city.text);
    if (nameErr != null || photoErr != null || cityErr != null) {
      setState(() => _error = nameErr ?? photoErr ?? cityErr);
      return;
    }
    setState(() {
      _error = null;
      _saving = true;
    });
    try {
      await ref.read(authProvider.notifier).updateProfile(
            me.copyWith(
              name: _name.text.trim(),
              city: _city.text.trim(),
              bio: _bio.text.trim().isEmpty ? null : _bio.text.trim(),
              photoUrl:
                  _photo.text.trim().isEmpty ? null : _photo.text.trim(),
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
                'One step before you ride. Your name, photo and verified '
                'phone are how other travellers decide to trust you.',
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
              label: 'Home city (optional)',
              hint: 'Lahore',
              controller: _city,
            ),
            const SizedBox(height: HaiderSpacing.s16),
            HaiderTextField(
              label: 'Photo URL',
              hint: 'https://…',
              controller: _photo,
              helper: 'Required — other travellers decide by your photo.',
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
      await ref.read(rideRepoProvider).submitReview(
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
      Navigator.pop(context);
      HaiderToast.show(context, 'Thanks — review submitted.',
          kind: HaiderStatusKind.success);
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
              style: HaiderText.small
                  .copyWith(color: context.haider.inkMuted),
            ),
            value: _push,
            onChanged: (v) => setState(() => _push = v),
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
                    'Demo build — no real SMS is sent and no data leaves the device.',
                  ),
                ),
              );
            },
          ),
        ],
      ),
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
            style:
                HaiderText.small.copyWith(color: context.haider.inkMuted),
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
                      await ref
                          .read(rideRepoProvider)
                          .unblockUser(meId!, id);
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
      await ref.read(rideRepoProvider).reportUser(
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
