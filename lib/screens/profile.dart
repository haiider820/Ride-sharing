import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart'
    show
        CupertinoColors,
        CupertinoIcons,
        CupertinoListSection,
        CupertinoListTile,
        CupertinoListTileChevron,
        CupertinoSwitch;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:haider_ui/haider_ui.dart';
import 'package:image_picker/image_picker.dart';

import '../core/validation.dart';
import '../models/models.dart';
import '../providers.dart';
import '../widgets/common.dart';
import '../widgets/upload_fill_button.dart';
import '../widgets/pill.dart';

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
    // Quietly re-read the profile on the poll: rating, verification and
    // reviews update without leaving the page and without a skeleton.
    ref.listen(badgeTickProvider, (_, __) {
      ref.read(userProfileProvider(id).notifier).refreshQuietly();
    });
    return Scaffold(
      appBar: AppBar(
        title: Text(isMine ? 'My profile' : 'Profile'),
        actions: [
          if (isMine)
            IconButton(
              icon: const Icon(CupertinoIcons.gear),
              tooltip: 'Settings',
              onPressed: () => Navigator.pushNamed(context, '/settings'),
            )
          else
            IconButton(
              icon: const Icon(CupertinoIcons.flag_fill),
              tooltip: 'Report',
              onPressed: () =>
                  Navigator.pushNamed(context, '/report', arguments: id),
            ),
        ],
      ),
      body: ref.watch(userProfileProvider(id)).when(
            skipLoadingOnReload: true,
            skipLoadingOnRefresh: true,
            loading: () => const Padding(
              padding: EdgeInsets.all(HaiderSpacing.s16),
              child: HaiderSkeleton.card(),
            ),
            error: (_, __) => HaiderErrorState(
              message: 'Could not load this profile.',
              onRetry: () => ref.invalidate(userProfileProvider(id)),
            ),
            data: (user) => user == null
                ? const Center(child: Text('This user no longer exists.'))
                : _ProfileBody(user: user, isMine: isMine),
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
    final isFavorite =
        ref.watch(favoritesProvider).valueOrNull?.any((u) => u.id == user.id) ??
            false;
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
                if (user.gender != null) ...[
                  const SizedBox(width: HaiderSpacing.s4),
                  Icon(
                    user.gender == 'male'
                        ? Icons.male_rounded
                        : user.gender == 'female'
                            ? Icons.female_rounded
                            : Icons.person_outline_rounded,
                    size: 20,
                    color: user.gender == 'male'
                        ? const Color(0xFF007AFF)
                        : user.gender == 'female'
                            ? const Color(0xFFFF2D55)
                            : p.inkMuted,
                    semanticLabel: user.gender == 'male'
                        ? 'Male'
                        : user.gender == 'female'
                            ? 'Female'
                            : 'Other',
                  ),
                ],
                if (user.isVerified || user.isDriverVerified) ...[
                  const SizedBox(width: HaiderSpacing.s4),
                  Icon(
                    CupertinoIcons.checkmark_seal_fill,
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
            if (!isAdmin && user.lateCancels > 0)
              Text(
                'Left a ride last-minute ×${user.lateCancels}',
                style: HaiderText.small.copyWith(
                  color: HaiderStatus.of(HaiderStatusKind.warning, p),
                  fontWeight: FontWeight.w600,
                ),
              ),
            if (!isMine) ...[
              const SizedBox(height: HaiderSpacing.s8),
              Wrap(
                alignment: WrapAlignment.center,
                children: [
                  TextButton.icon(
                    onPressed: () async {
                      try {
                        final added = await ref
                            .read(favoritesProvider.notifier)
                            .toggle(user.id);
                        if (context.mounted) {
                          HaiderToast.show(
                            context,
                            added
                                ? '${user.name} added to favourites'
                                : '${user.name} removed from favourites',
                            kind: HaiderStatusKind.success,
                          );
                        }
                      } catch (e) {
                        if (context.mounted) {
                          HaiderToast.show(
                            context,
                            e.toString().replaceFirst('ApiException: ', ''),
                            kind: HaiderStatusKind.danger,
                          );
                        }
                      }
                    },
                    icon: Icon(
                      isFavorite
                          ? CupertinoIcons.heart_fill
                          : CupertinoIcons.heart,
                    ),
                    label: Text(
                      isFavorite ? 'Favourite' : 'Add to favourites',
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pushNamed(
                      context,
                      '/report',
                      arguments: user.id,
                    ),
                    child: const Text('Report this user'),
                  ),
                ],
              ),
            ],
          ],
        ),
        if (isMine) ...[
          const SizedBox(height: HaiderSpacing.s16),
          _GenderCard(user: user),
        ],
        // Reviews live behind this row, not on the profile itself.
        if (!isAdmin) ...[
          const SizedBox(height: HaiderSpacing.s16),
          _ProfileRow(
            icon: CupertinoIcons.star_fill,
            title: 'Reviews',
            subtitle: user.ratingCount > 0
                ? '${user.rating.toStringAsFixed(1)} · ${user.ratingCount} review${user.ratingCount == 1 ? '' : 's'}'
                : 'No reviews yet',
            onTap: () => Navigator.pushNamed(
              context,
              '/reviews',
              arguments: user.id,
            ),
          ),
        ],
        if (isMine) ...[
          const SizedBox(height: HaiderSpacing.s24),
          const _FavoritesList(),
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
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 240),
            child: UploadFillButton(
              label: 'Update photo',
              icon: CupertinoIcons.camera_fill,
              progress: _progress,
              onPressed: _progress == null ? _pick : null,
            ),
          ),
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
    final asyncReviews = ref.watch(reviewsForUserProvider(userId));
    // Follow the poll: the provider swaps in the new list quietly, so a
    // review written on another phone appears without the list blinking.
    ref.listen(badgeTickProvider, (_, __) {
      ref.read(reviewsForUserProvider(userId).notifier).refreshQuietly();
    });
    final muted = HaiderText.small.copyWith(color: context.haider.inkMuted);
    return asyncReviews.when(
      skipLoadingOnReload: true,
      skipLoadingOnRefresh: true,
      loading: () => Text('Loading reviews...', style: muted),
      error: (_, __) => Text('Could not load reviews.', style: muted),
      data: (reviews) {
        if (reviews.isEmpty) {
          return Text('No reviews yet.', style: muted);
        }
        return Column(
          children: reviews.map((r) {
            final reviewer = r.reviewer;
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(HaiderSpacing.s12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (reviewer != null) ...[
                          UserAvatar(user: reviewer, size: 34),
                          const SizedBox(width: HaiderSpacing.s8),
                        ],
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                reviewer?.name ?? 'Traveller',
                                style: HaiderText.body.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                '${'★' * r.rating}${'☆' * (5 - r.rating)}',
                                style: HaiderText.small.copyWith(
                                  color: context.haider.accent,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          timeAgo(r.createdAt),
                          style: HaiderText.small.copyWith(
                            color: context.haider.inkMuted,
                          ),
                        ),
                      ],
                    ),
                    if (r.comment.isNotEmpty) ...[
                      const SizedBox(height: HaiderSpacing.s8),
                      Text(r.comment, style: HaiderText.body),
                    ],
                  ],
                ),
              ),
            );
          }).toList(),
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
            Pill(
              label: widget.isSetup ? 'Complete profile' : 'Save',
              loading: _saving,
              onPressed: _saving ? null : _save,
            ),
            if (widget.isSetup) ...[
              const SizedBox(height: HaiderSpacing.s8),
              Pill.ghost(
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
      // The rating and count changed on the server: reload them now.
      bumpRefresh(ref);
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
        child: FutureBuilder<AppUser?>(
          future: ref.watch(rideRepoProvider).getUser(widget.toUserId),
          builder: (context, snap) {
            final other = snap.data;
            return ListView(
              padding: const EdgeInsets.all(HaiderSpacing.s16),
              children: [
                // Say whose trip this was: a bare star row after login
                // gives no context at all.
                if (other != null) ...[
                  Row(
                    children: [
                      UserAvatar(user: other, size: 48),
                      const SizedBox(width: HaiderSpacing.s12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Trip completed',
                              style: HaiderText.label.copyWith(
                                color: p.primary,
                              ),
                            ),
                            Text(
                              'Your trip with ${other.name} has completed.',
                              style: HaiderText.section,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: HaiderSpacing.s16),
                ],
                const Text('How was the trip?', style: HaiderText.title),
            const SizedBox(height: HaiderSpacing.s16),
            Row(
              children: List.generate(5, (i) {
                final star = i + 1;
                return IconButton(
                  icon: Icon(
                    star <= _rating
                        ? CupertinoIcons.star_fill
                        : CupertinoIcons.star,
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
            Pill(
              label: 'Submit rating',
              loading: _saving,
              onPressed: _saving ? null : _submit,
            ),
          ],
        );
          },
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
        children: [
          CupertinoListSection.insetGrouped(
            header: const Text('Notifications'),
            children: [
              CupertinoListTile(
                title: const Text('Push notifications'),
                subtitle: const Text('New requests, acceptances and messages.'),
                trailing: CupertinoSwitch(
                  value: _push,
                  onChanged: (v) => setState(() => _push = v),
                ),
              ),
            ],
          ),
          CupertinoListSection.insetGrouped(
            header: const Text('Appearance'),
            children: [
              CupertinoListTile(
                title: const Text('Light theme'),
                subtitle: const Text(
                  'Apple-style light interface. Off switches to dark mode.',
                ),
                trailing: CupertinoSwitch(
                  value: ref.watch(lightThemeProvider),
                  onChanged: (v) {
                    ref.read(lightThemeProvider.notifier).state = v;
                    // Saved so the choice survives a restart.
                    ref.read(sessionStoreProvider).saveLightTheme(v);
                  },
                ),
              ),
            ],
          ),
          CupertinoListSection.insetGrouped(
            header: const Text('Privacy'),
            children: [
              CupertinoListTile(
                title: const Text('Show my city on my profile'),
                trailing: CupertinoSwitch(
                  value: _showCity,
                  onChanged: (v) => setState(() => _showCity = v),
                ),
              ),
            ],
          ),
          if (me != null && !me.isAdmin)
            CupertinoListSection.insetGrouped(
              header: const Text('Riding'),
              children: [
                _SettingsLink(
                  icon: CupertinoIcons.creditcard,
                  label: 'Wallet',
                  onTap: () => Navigator.pushNamed(context, '/wallet'),
                ),
                _SettingsLink(
                  icon: CupertinoIcons.car_fill,
                  label: 'Driver centre',
                  onTap: () => Navigator.pushNamed(context, '/driver'),
                ),
                _SettingsLink(
                  icon: CupertinoIcons.exclamationmark_triangle_fill,
                  label: 'Safety & SOS',
                  onTap: () => Navigator.pushNamed(context, '/safety'),
                ),
              ],
            ),
          CupertinoListSection.insetGrouped(
            header: const Text('Blocked users'),
            children: [
              Padding(
                padding: const EdgeInsets.all(HaiderSpacing.s12),
                child: _BlockedList(meId: me?.id),
              ),
            ],
          ),
          CupertinoListSection.insetGrouped(
            header: const Text('About'),
            children: [
              CupertinoListTile(
                title: const Text('Safar'),
                additionalInfo: const Text('Version 1.0'),
                trailing: const CupertinoListTileChevron(),
                onTap: () {
                  showDialog<void>(
                    context: context,
                    builder: (context) => const AlertDialog(
                      title: Text('Safar'),
                      content: Text(
                        'Post a trip, find companions, travel together.\n'
                        'Version 1.0 — carpool matching, fares, wallet, driver '
                        'verification and safety tools.',
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
          CupertinoListSection.insetGrouped(
            children: [
              CupertinoListTile(
                title: const Text(
                  'Log out',
                  style: TextStyle(color: CupertinoColors.systemRed),
                ),
                onTap: () async {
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
    return CupertinoListTile(
      leading: Icon(icon, color: p.primary),
      title: Text(label),
      trailing: const CupertinoListTileChevron(),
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
                  icon: CupertinoIcons.nosign,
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
            Pill(
              label: 'Submit report',
              loading: _saving,
              onPressed: _saving ? null : () => _submit(block: false),
            ),
            const SizedBox(height: HaiderSpacing.s8),
            Pill.danger(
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

/// The people I marked as favourite rider/driver, with a one-tap remove.
class _FavoritesList extends ConsumerWidget {
  const _FavoritesList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.haider;
    final favorites =
        ref.watch(favoritesProvider).valueOrNull ?? const <AppUser>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Text(
            'Favourite riders & drivers',
            style: HaiderText.label.copyWith(color: p.ink),
          ),
        ),
        const SizedBox(height: HaiderSpacing.s8),
        if (favorites.isEmpty)
          Text(
            'No favourites yet. Open someone'"'"'s profile and tap "Add to favourites" to save a rider or driver you trust.',
            style: HaiderText.small.copyWith(color: p.inkMuted),
          )
        else
          ...favorites.map(
            (u) => HaiderListRow(
              title: u.name,
              subtitle: u.ratingCount > 0
                  ? '${u.rating.toStringAsFixed(1)} · ${u.tripCount} trips'
                  : 'New traveller',
              icon: CupertinoIcons.heart_fill,
              trailing: TextButton(
                onPressed: () =>
                    ref.read(favoritesProvider.notifier).toggle(u.id),
                child: const Text('Remove'),
              ),
            ),
          ),
      ],
    );
  }
}

/// Gender row on your own profile: set it (or change it) any time. Blue for
/// men, pink for women, neutral for other.
class _GenderCard extends ConsumerWidget {
  const _GenderCard({required this.user});

  final AppUser user;

  static const _male = Color(0xFF007AFF);
  static const _female = Color(0xFFFF2D55);

  IconData get _icon => switch (user.gender) {
        'male' => Icons.male_rounded,
        'female' => Icons.female_rounded,
        _ => Icons.person_outline_rounded,
      };

  Color _color(HaiderPalette p) => switch (user.gender) {
        'male' => _male,
        'female' => _female,
        _ => p.inkMuted,
      };

  String get _label => switch (user.gender) {
        'male' => 'Male',
        'female' => 'Female',
        'other' => 'Other',
        _ => 'Not set',
      };

  Future<void> _pick(BuildContext context, WidgetRef ref) async {
    final p = context.haider;
    final selected = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                HaiderSpacing.s16,
                0,
                HaiderSpacing.s16,
                HaiderSpacing.s8,
              ),
              child: Text('Your gender', style: HaiderText.title),
            ),
            for (final option in const [
              ('male', 'Male', Icons.male_rounded, _male),
              ('female', 'Female', Icons.female_rounded, _female),
            ])
              ListTile(
                leading: Icon(option.$3, color: option.$4),
                title: Text(option.$2),
                trailing: user.gender == option.$1
                    ? Icon(CupertinoIcons.checkmark, color: option.$4)
                    : null,
                onTap: () => Navigator.pop(context, option.$1),
              ),
            ListTile(
              leading: Icon(Icons.person_outline_rounded, color: p.inkMuted),
              title: const Text('Other'),
              trailing: user.gender == 'other'
                  ? Icon(CupertinoIcons.checkmark, color: p.inkMuted)
                  : null,
              onTap: () => Navigator.pop(context, 'other'),
            ),
            const SizedBox(height: HaiderSpacing.s12),
          ],
        ),
      ),
    );
    if (selected == null) return;
    try {
      await ref
          .read(authProvider.notifier)
          .updateProfile(user.copyWith(gender: selected));
      await ref
          .read(userProfileProvider(user.id).notifier)
          .refreshQuietly();
      if (context.mounted) {
        HaiderToast.show(
          context,
          'Gender updated.',
          kind: HaiderStatusKind.success,
        );
      }
    } catch (e) {
      if (context.mounted) {
        HaiderToast.show(
          context,
          e.toString().replaceFirst('ApiException: ', ''),
          kind: HaiderStatusKind.danger,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.haider;
    return InkWell(
      onTap: () => _pick(context, ref),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(HaiderSpacing.s12),
        decoration: BoxDecoration(
          color: p.surfaceHigh,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(_icon, color: _color(p)),
            const SizedBox(width: HaiderSpacing.s12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Gender', style: HaiderText.body),
                  Text(
                    user.gender == null
                        ? 'Tap to set it - it shows on your profile'
                        : _label,
                    style: HaiderText.small.copyWith(color: p.inkMuted),
                  ),
                ],
              ),
            ),
            Icon(CupertinoIcons.chevron_right, size: 18, color: p.inkMuted),
          ],
        ),
      ),
    );
  }
}

/// One iOS-style grouped row (same shape as the Gender card) for secondary
/// profile actions.
class _ProfileRow extends StatelessWidget {
  const _ProfileRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(HaiderSpacing.s12),
        decoration: BoxDecoration(
          color: p.surfaceHigh,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(icon, color: p.primary),
            const SizedBox(width: HaiderSpacing.s12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: HaiderText.body),
                  Text(
                    subtitle,
                    style: HaiderText.small.copyWith(color: p.inkMuted),
                  ),
                ],
              ),
            ),
            Icon(CupertinoIcons.chevron_right, size: 18, color: p.inkMuted),
          ],
        ),
      ),
    );
  }
}
