import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:haider_ui/haider_ui.dart';

import '../models/models.dart';
import '../providers.dart';
import '../widgets/common.dart';
import '../widgets/route_line.dart';
import 'chat.dart';
import 'profile.dart';
import 'status.dart';

/// Home shell: bottom tabs Home / My Rides / Requests / Chats / Profile.
/// The feed is the home tab; "Post a status" is the one primary button.
class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      const FeedScreen(),
      const MyRidesScreen(),
      const RequestsScreen(),
      const ChatListScreen(),
      const ProfileScreen(),
    ];
    return Scaffold(
      body: IndexedStack(index: _tab, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_rounded),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.directions_car_rounded),
            label: 'My Rides',
          ),
          NavigationDestination(
            icon: Icon(Icons.group_add_rounded),
            label: 'Requests',
          ),
          NavigationDestination(
            icon: Icon(Icons.chat_bubble_rounded),
            label: 'Chats',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_rounded),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}

/// Home feed (work screen — no living thing, only list motion).
/// Filters: destination, origin city, date window. Sort: soonest first.
class FeedScreen extends ConsumerWidget {
  const FeedScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final feed = ref.watch(feedProvider);
    final filter = ref.watch(feedFilterProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('CO-Ride'),
        actions: [
          IconButton(
            icon: const Icon(Icons.search_rounded),
            tooltip: 'Search',
            onPressed: () => _showFilters(context, ref),
          ),
        ],
      ),
      body: Column(
        children: [
          _ProfileGateBanner(),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: HaiderSpacing.s16,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Live statuses near you',
                    style: HaiderText.section,
                  ),
                ),
                if (filter.destinationQuery.isNotEmpty ||
                    filter.originQuery.isNotEmpty ||
                    filter.packageOkOnly)
                  HaiderButton.ghost(
                    label: 'Clear filters',
                    onPressed: () {
                      ref.read(feedFilterProvider.notifier).state =
                          const FeedFilter();
                    },
                  ),
              ],
            ),
          ),
          const SizedBox(height: HaiderSpacing.s8),
          Expanded(
            child: feed.when(
              loading: () => const _FeedSkeleton(),
              error: (e, _) => HaiderErrorState(
                message: 'Could not load statuses. Try again.',
                onRetry: () => ref.refresh(feedProvider),
              ),
              data: (statuses) {
                if (statuses.isEmpty) {
                  return _EmptyFeed(
                    onPost: () => Navigator.pushNamed(context, '/post'),
                  );
                }
                return RefreshIndicator(
                  onRefresh: () async => ref.refresh(feedProvider),
                  child: ListView.separated(
                    padding: const EdgeInsets.all(HaiderSpacing.s16),
                    itemCount: statuses.length,
                    separatorBuilder: (_, __) =>
                        const SizedBox(height: HaiderSpacing.s12),
                    itemBuilder: (context, i) {
                      final s = statuses[i];
                      return _FeedRow(status: s);
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
      bottomNavigationBar: Padding(
        padding: const EdgeInsets.fromLTRB(
          HaiderSpacing.s16,
          HaiderSpacing.s8,
          HaiderSpacing.s16,
          HaiderSpacing.s16,
        ),
        child: _PostStatusButton(),
      ),
    );
  }

  void _showFilters(BuildContext context, WidgetRef ref) {
    final filter = ref.read(feedFilterProvider);
    final dest = TextEditingController(text: filter.destinationQuery);
    final origin = TextEditingController(text: filter.originQuery);
    var packageOkOnly = filter.packageOkOnly;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) => Padding(
          padding: EdgeInsets.only(
            left: HaiderSpacing.s16,
            right: HaiderSpacing.s16,
            top: HaiderSpacing.s16,
            bottom:
                MediaQuery.of(context).viewInsets.bottom + HaiderSpacing.s16,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Find a status', style: HaiderText.title),
              const SizedBox(height: HaiderSpacing.s16),
              HaiderTextField(
                label: 'Destination city',
                hint: 'Rawalpindi',
                controller: dest,
              ),
              const SizedBox(height: HaiderSpacing.s16),
              HaiderTextField(
                label: 'Origin city',
                hint: 'Lahore',
                controller: origin,
              ),
              const SizedBox(height: HaiderSpacing.s16),
              const Text('Packages', style: HaiderText.label),
              const SizedBox(height: HaiderSpacing.s8),
              Wrap(
                spacing: HaiderSpacing.s8,
                children: [
                  HaiderChoiceChip(
                    label: 'All rides',
                    selected: !packageOkOnly,
                    onSelected: (_) =>
                        setSheetState(() => packageOkOnly = false),
                  ),
                  HaiderChoiceChip(
                    label: 'Package OK only',
                    selected: packageOkOnly,
                    onSelected: (_) =>
                        setSheetState(() => packageOkOnly = true),
                  ),
                ],
              ),
              const SizedBox(height: HaiderSpacing.s16),
              HaiderButton(
                label: 'Apply filters',
                onPressed: () {
                  ref.read(feedFilterProvider.notifier).state =
                      filter.copyWith(
                    destinationQuery: dest.text.trim(),
                    originQuery: origin.text.trim(),
                    packageOkOnly: packageOkOnly,
                  );
                  Navigator.pop(context);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Post-status button with PROFILE GATING (UI level): the feed is a
/// read-only preview until the profile is complete. A locked tap explains
/// why and routes to Edit Profile — the repository enforces the same rule.
class _PostStatusButton extends ConsumerWidget {
  const _PostStatusButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(authProvider);
    final complete = me?.isProfileComplete ?? false;
    return HaiderButton(
      label: complete ? 'Post a status' : 'Post a status (locked)',
      icon: complete ? Icons.add_rounded : Icons.lock_rounded,
      onPressed: () {
        if (complete) {
          Navigator.pushNamed(context, '/post');
        } else {
          HaiderToast.show(
            context,
            'Complete your profile first to post a status.',
            kind: HaiderStatusKind.warning,
          );
          Navigator.pushNamed(context, '/edit-profile');
        }
      },
    );
  }
}

/// Banner shown on the feed while the profile is incomplete: the feed
/// stays readable (preview), but posting/requesting are locked.
class _ProfileGateBanner extends ConsumerWidget {
  const _ProfileGateBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(authProvider);
    if (me == null || me.isProfileComplete) return const SizedBox.shrink();
    final p = context.haider;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        HaiderSpacing.s16,
        HaiderSpacing.s8,
        HaiderSpacing.s16,
        HaiderSpacing.s8,
      ),
      child: InkWell(
        onTap: () => Navigator.pushNamed(context, '/edit-profile'),
        borderRadius: BorderRadius.circular(HaiderRadius.r12),
        child: Container(
          padding: const EdgeInsets.all(HaiderSpacing.s12),
          decoration: BoxDecoration(
            color: p.primarySoft,
            borderRadius: BorderRadius.circular(HaiderRadius.r12),
            border: Border.all(color: p.border),
          ),
          child: Row(
            children: [
              Icon(Icons.person_add_rounded, size: 20, color: p.primary),
              const SizedBox(width: HaiderSpacing.s8),
              Expanded(
                child: Text(
                  'Browsing preview — complete your profile to post or request.',
                  style: HaiderText.small,
                ),
              ),
              Icon(Icons.chevron_right_rounded,
                  size: 20, color: p.inkMuted),
            ],
          ),
        ),
      ),
    );
  }
}

class _FeedRow extends ConsumerWidget {
  const _FeedRow({required this.status});

  final RideStatus status;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final posterAsync = ref.watch(_posterProvider(status.userId));
    return posterAsync.when(
      data: (poster) => poster == null
          ? const SizedBox.shrink()
          : StatusCard(
              status: status,
              poster: poster,
              onTap: () => Navigator.pushNamed(
                context,
                '/status',
                arguments: status.id,
              ),
            ),
      loading: () => const HaiderSkeleton.card(),
      error: (_, __) => const SizedBox.shrink(),
    );
  }
}

final _posterProvider = FutureProvider.family<AppUser?, String>((ref, id) async {
  return ref.watch(rideRepoProvider).getUser(id);
});

class _FeedSkeleton extends StatelessWidget {
  const _FeedSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: const EdgeInsets.all(HaiderSpacing.s16),
      itemCount: 3,
      separatorBuilder: (_, __) => const SizedBox(height: HaiderSpacing.s12),
      itemBuilder: (_, __) => const HaiderSkeleton.card(),
    );
  }
}

class _EmptyFeed extends StatelessWidget {
  const _EmptyFeed({required this.onPost});

  final VoidCallback onPost;

  @override
  Widget build(BuildContext context) {
    // Own empty state (Rule 9): CO-Ride's route-line, not the starter buddy.
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(HaiderSpacing.s24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const RouteLine(state: RouteLineState.waiting, height: 120),
            const SizedBox(height: HaiderSpacing.s24),
            const Text('No live statuses yet',
                textAlign: TextAlign.center, style: HaiderText.title),
            const SizedBox(height: HaiderSpacing.s8),
            Text(
              'Be the first to post a trip — someone heading your way will find you.',
              textAlign: TextAlign.center,
              style: HaiderText.muted
                  .copyWith(color: context.haider.inkMuted),
            ),
            const SizedBox(height: HaiderSpacing.s24),
            HaiderButton(label: 'Post a status', onPressed: onPost),
          ],
        ),
      ),
    );
  }
}

/// Post a status (work screen, form). One job, one primary button.
/// Companion limit 1–6, departure must be in the future.
class PostStatusScreen extends ConsumerStatefulWidget {
  const PostStatusScreen({super.key, this.existing});

  final RideStatus? existing;

  @override
  ConsumerState<PostStatusScreen> createState() => _PostStatusScreenState();
}

class _PostStatusScreenState extends ConsumerState<PostStatusScreen> {
  late final TextEditingController _origin;
  late final TextEditingController _destination;
  late final TextEditingController _notes;
  late final TextEditingController _vehicle;
  DateTime _departure = DateTime.now().add(const Duration(days: 1, hours: 3));
  int _limit = 2;
  GenderPreference _gender = GenderPreference.any;
  bool _hasVehicle = false;
  bool _fareSplit = false;
  bool _acceptsPackage = false;
  late final TextEditingController _pkgTerms;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _origin = TextEditingController(text: e?.originText ?? '');
    _destination = TextEditingController(text: e?.destinationText ?? '');
    _notes = TextEditingController(text: e?.notes ?? '');
    _vehicle = TextEditingController(text: e?.vehicleDetails ?? '');
    if (e != null) {
      _departure = e.departureTime;
      _limit = e.companionLimit;
      _gender = e.genderPreference;
      _hasVehicle = e.hasVehicle;
      _fareSplit = e.fareSplit;
      _acceptsPackage = e.acceptsPackage;
    }
    _pkgTerms = TextEditingController(text: e?.packageTerms ?? '');
  }

  @override
  void dispose() {
    _origin.dispose();
    _destination.dispose();
    _notes.dispose();
    _vehicle.dispose();
    _pkgTerms.dispose();
    super.dispose();
  }

  Future<void> _pickDateTime() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _departure,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 30)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_departure),
    );
    if (time == null) return;
    setState(() {
      _departure = DateTime(
        date.year, date.month, date.day, time.hour, time.minute,
      );
    });
  }

  Future<void> _save() async {
    final me = ref.read(authProvider);
    if (me == null) {
      setState(() => _error = 'Log in first to post a status.');
      return;
    }
    setState(() {
      _error = null;
      _saving = true;
    });
    try {
      final repo = ref.read(rideRepoProvider);
      if (widget.existing == null) {
        await repo.postStatus(
          RideStatus(
            id: '',
            userId: me.id,
            originText: _origin.text,
            destinationText: _destination.text,
            departureTime: _departure,
            notes: _notes.text,
            companionLimit: _limit,
            genderPreference: _gender,
            hasVehicle: _hasVehicle,
            vehicleDetails: _hasVehicle ? _vehicle.text : null,
            fareSplit: _fareSplit,
            acceptsPackage: _acceptsPackage,
            packageTerms: _acceptsPackage ? _pkgTerms.text : '',
            createdAt: DateTime.now(),
          ),
        );
      } else {
        await repo.updateStatus(
          widget.existing!.copyWith(
            originText: _origin.text,
            destinationText: _destination.text,
            departureTime: _departure,
            notes: _notes.text,
            companionLimit: _limit,
            genderPreference: _gender,
            hasVehicle: _hasVehicle,
            vehicleDetails: _hasVehicle ? _vehicle.text : null,
            fareSplit: _fareSplit,
            acceptsPackage: _acceptsPackage,
            packageTerms: _acceptsPackage ? _pkgTerms.text : '',
          ),
        );
      }
      ref.invalidate(feedProvider);
      if (!mounted) return;
      Navigator.pop(context);
      HaiderToast.show(context, 'Status posted', kind: HaiderStatusKind.success);
    } catch (e) {
      setState(() => _error = e.toString().replaceFirst('StateError: ', ''));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    final isEdit = widget.existing != null;
    return Scaffold(
      appBar: AppBar(title: Text(isEdit ? 'Edit status' : 'Post a status')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(HaiderSpacing.s16),
          children: [
            HaiderTextField(
              label: 'From (area or landmark)',
              hint: 'DHA Phase 5, Lahore',
              controller: _origin,
              helper: 'General area only — never your exact home address.',
            ),
            const SizedBox(height: HaiderSpacing.s16),
            HaiderTextField(
              label: 'To (destination city)',
              hint: 'Rawalpindi',
              controller: _destination,
            ),
            const SizedBox(height: HaiderSpacing.s16),
            SwitchListTile(
              title: Text('Also willing to carry a package?', style: HaiderText.body),
              subtitle: Text(
                'Someone can ask you to take a parcel on this trip. You decide per request.',
                style: HaiderText.small.copyWith(color: p.inkMuted),
              ),
              value: _acceptsPackage,
              onChanged: (v) => setState(() => _acceptsPackage = v),
              contentPadding: EdgeInsets.zero,
            ),
            if (_acceptsPackage) ...[
              HaiderTextField(
                label: 'Package terms (short note)',
                hint: 'Boot space for one parcel up to 15 kg. No fragile items.',
                controller: _pkgTerms,
                maxLines: 2,
                helper: 'Say what you will and will not carry. No cash, no valuables, nothing illegal — ever.',
              ),
            ],
            const SizedBox(height: HaiderSpacing.s16),
            Text('Departure', style: HaiderText.label.copyWith(color: p.ink)),
            const SizedBox(height: HaiderSpacing.s8),
            HaiderButton.secondary(
              label: formatDeparture(_departure),
              icon: Icons.calendar_today_rounded,
              onPressed: _pickDateTime,
            ),
            const SizedBox(height: HaiderSpacing.s16),
            Text('Companions', style: HaiderText.label.copyWith(color: p.ink)),
            const SizedBox(height: HaiderSpacing.s8),
            Row(
              children: List.generate(6, (i) {
                final n = i + 1;
                return Padding(
                  padding: const EdgeInsets.only(right: HaiderSpacing.s8),
                  child: HaiderChoiceChip(
                    label: '$n',
                    selected: _limit == n,
                    onSelected: (_) => setState(() => _limit = n),
                  ),
                );
              }),
            ),
            const SizedBox(height: HaiderSpacing.s16),
            Text('Who can join', style: HaiderText.label.copyWith(color: p.ink)),
            const SizedBox(height: HaiderSpacing.s8),
            Wrap(
              spacing: HaiderSpacing.s8,
              children: GenderPreference.values.map((g) {
                return HaiderChoiceChip(
                  label: g.label,
                  selected: _gender == g,
                  onSelected: (_) => setState(() => _gender = g),
                );
              }).toList(),
            ),
            const SizedBox(height: HaiderSpacing.s16),
            SwitchListTile(
              title: Text('I have a vehicle', style: HaiderText.body),
              value: _hasVehicle,
              onChanged: (v) => setState(() => _hasVehicle = v),
              contentPadding: EdgeInsets.zero,
            ),
            if (_hasVehicle)
              HaiderTextField(
                label: 'Vehicle',
                hint: 'Honda City',
                controller: _vehicle,
              ),
            SwitchListTile(
              title: Text('Split the fare', style: HaiderText.body),
              subtitle: Text(
                'Share fuel and toll costs with companions.',
                style: HaiderText.small.copyWith(color: p.inkMuted),
              ),
              value: _fareSplit,
              onChanged: (v) => setState(() => _fareSplit = v),
              contentPadding: EdgeInsets.zero,
            ),
            const SizedBox(height: HaiderSpacing.s8),
            HaiderTextField(
              label: 'Notes (optional)',
              hint: 'Anything companions should know',
              controller: _notes,
              maxLines: 3,
            ),
            if (_error != null) ...[
              const SizedBox(height: HaiderSpacing.s16),
              Row(
                children: [
                  Icon(Icons.error_rounded,
                      size: 16,
                      color: HaiderStatus.of(HaiderStatusKind.danger, p)),
                  const SizedBox(width: HaiderSpacing.s8),
                  Expanded(
                    child: Text(
                      _error!,
                      style: HaiderText.small.copyWith(
                        color: HaiderStatus.of(HaiderStatusKind.danger, p),
                      ),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: HaiderSpacing.s24),
            HaiderButton(
              label: isEdit ? 'Save changes' : 'Post status',
              loading: _saving,
              onPressed: _saving ? null : _save,
            ),
            const SizedBox(height: HaiderSpacing.s8),
            Text(
              'Your exact pickup point stays private until you accept a request.',
              style: HaiderText.small.copyWith(color: p.inkMuted),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
