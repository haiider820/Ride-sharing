import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:haider_ui/haider_ui.dart';
import 'package:latlong2/latlong.dart';

import '../core/location.dart';
import '../models/models.dart';
import '../providers.dart';
import '../widgets/common.dart';
import '../widgets/route_line.dart';
import 'admin.dart';
import 'chat.dart';
import 'place_picker.dart';
import 'profile.dart';
import 'status.dart';

/// Home shell: bottom tabs Home / My Rides / Requests / Chats / Profile.
/// The feed is the home tab; "Post a status" is the one primary button.
class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell>
    with WidgetsBindingObserver {
  int _tab = 0;
  Timer? _poll;
  late final PageController _pageController;
  late final _LiveLocationTracker _tracker;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    _tracker = _LiveLocationTracker(ref);
    WidgetsBinding.instance.addObserver(this);
    _startPoll();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _tracker.sync(ref.read(activeTrackingRideIdsProvider));
    });
  }

  // There is no push channel, so poll the badges (unread counts, pending
  // requests) while the app is in the foreground. Deliberately NOT a full
  // refresh: that would reload lists and wipe half-filled forms.
  void _startPoll() {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) bumpBadges(ref);
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    _tracker.dispose();
    _pageController.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Only the badges: the app also resumes after the image picker or
      // any other external activity, and a full refresh there reloads
      // providers and wipes half-filled forms.
      if (mounted) bumpBadges(ref);
      _startPoll();
      // Permission may have been granted while the app was away.
      _tracker.resume();
      _tracker.sync(ref.read(activeTrackingRideIdsProvider));
    } else {
      _poll?.cancel();
      _poll = null;
      _tracker.pause();
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(authProvider);
    final isAdmin = me?.isAdmin ?? false;
    // Admins get only admin-relevant screens: the dashboard and their
    // account. Rider tabs (feed, rides, requests, chats) are for users.
    final pages = isAdmin
        ? <Widget>[const AdminScreen(), const ProfileScreen()]
        : <Widget>[
            const FeedScreen(),
            const MyRidesScreen(),
            const RequestsScreen(),
            const ChatListScreen(),
            const ProfileScreen(),
          ];
    final tab = _tab.clamp(0, pages.length - 1);

    // Live location is shared for every active ride where this account is
    // the driver or an accepted companion, not only while the map is open.
    ref.listen(activeTrackingRideIdsProvider, (_, next) {
      _tracker.sync(next);
    });
    _tracker.sync(ref.watch(activeTrackingRideIdsProvider));

    final unreadChats =
        isAdmin ? 0 : (ref.watch(unreadChatsProvider).valueOrNull ?? 0);
    final pendingRequests =
        isAdmin ? 0 : (ref.watch(pendingIncomingProvider).valueOrNull ?? 0);
    return Scaffold(
      // PageView gives both navigation taps and left/right swipes; the
      // keep-alive wrapper preserves each tab's scroll and form state.
      body: PageView(
        controller: _pageController,
        onPageChanged: (i) {
          if (i == _tab) return;
          // No refresh here: switching tabs must never hit the server. The
          // pages are kept alive and each Riverpod provider keeps its last
          // value, so a tab shows instantly what it already loaded.
          setState(() => _tab = i);
        },
        children: [
          for (final page in pages) _KeepAlivePage(child: page),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) {
          if (i == _tab) return;
          setState(() => _tab = i);
          _pageController.animateToPage(
            i,
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
          );
        },
        destinations: isAdmin
            ? const [
                NavigationDestination(
                  icon: Icon(Icons.admin_panel_settings_rounded),
                  label: 'Admin',
                ),
                NavigationDestination(
                  icon: Icon(Icons.person_rounded),
                  label: 'Profile',
                ),
              ]
            : [
                const NavigationDestination(
                  icon: Icon(Icons.home_rounded),
                  label: 'Home',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.directions_car_rounded),
                  label: 'My Rides',
                ),
                NavigationDestination(
                  icon: Badge(
                    isLabelVisible: pendingRequests > 0,
                    label: Text('$pendingRequests'),
                    child: const Icon(Icons.group_add_rounded),
                  ),
                  label: 'Requests',
                ),
                NavigationDestination(
                  icon: Badge(
                    isLabelVisible: unreadChats > 0,
                    label: Text('$unreadChats'),
                    child: const Icon(Icons.chat_bubble_rounded),
                  ),
                  label: 'Chats',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.person_rounded),
                  label: 'Profile',
                ),
              ],
      ),
    );
  }
}

/// Keeps each tab alive inside the PageView (same behaviour as the old
/// IndexedStack: scroll position, tabs and half-filled forms survive a swipe).
class _KeepAlivePage extends StatefulWidget {
  const _KeepAlivePage({required this.child});

  final Widget child;

  @override
  State<_KeepAlivePage> createState() => _KeepAlivePageState();
}

class _KeepAlivePageState extends State<_KeepAlivePage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

/// Shares this device's position every 15 seconds for each active ride.
/// Both the driver and the accepted companion run it, so each side can see
/// the other on the live map even before opening the map screen.
class _LiveLocationTracker {
  _LiveLocationTracker(this.ref);

  final WidgetRef ref;
  List<String> _ids = const [];
  Timer? _timer;
  bool _pushing = false;
  bool _blocked = false;
  bool _disposed = false;

  void sync(List<String> ids) {
    final same = ids.length == _ids.length && ids.every(_ids.contains);
    _ids = List<String>.of(ids);
    if (_disposed) return;
    if (_ids.isEmpty) {
      _stop();
      return;
    }
    if (!same) {
      // A new ride started: start (or keep) the timer and push immediately.
      _start();
    }
  }

  void pause() => _stop();

  void resume() {
    _blocked = false;
    if (_ids.isNotEmpty) _start();
  }

  void _start() {
    if (_disposed || _blocked || _ids.isEmpty) return;
    _timer ??= Timer.periodic(
      const Duration(seconds: 15),
      (_) => _push(),
    );
    _push();
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> _push() async {
    if (_disposed || _pushing || _blocked || _ids.isEmpty) return;
    _pushing = true;
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return;
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        _blocked = true;
        _stop();
        return;
      }
      final pos = await currentPosition();
      if (pos == null) return;
      for (final id in List<String>.of(_ids)) {
        if (_disposed) return;
        try {
          await ref.read(extrasRepoProvider).updateTracking(
                rideStatusId: id,
                lat: pos.latitude,
                lng: pos.longitude,
              );
        } catch (_) {
          // Best effort: the next tick retries.
        }
      }
    } catch (_) {
      // Location can fail transiently; the next tick retries.
    } finally {
      _pushing = false;
    }
  }

  void dispose() {
    _disposed = true;
    _stop();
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
                  // The feed is cached now (tabs never refetch on their own),
                  // so even the empty state must be pull-to-refreshable.
                  return RefreshIndicator(
                    onRefresh: () async => ref.refresh(feedProvider),
                    child: LayoutBuilder(
                      builder: (context, constraints) => ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: [
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              minHeight: constraints.maxHeight,
                            ),
                            child: _EmptyFeed(
                              onPost: () =>
                                  Navigator.pushNamed(context, '/post'),
                            ),
                          ),
                        ],
                      ),
                    ),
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
  late final TextEditingController _distance;
  late final TextEditingController _askedFare;
  DateTime _departure = DateTime.now().add(const Duration(days: 1, hours: 3));
  int _limit = 2;
  GenderPreference _gender = GenderPreference.any;
  bool _hasVehicle = false;
  bool _acceptsPackage = false;
  late final TextEditingController _pkgTerms;
  String? _error;
  bool _saving = false;

  /// Picked points for the map preview: current GPS spot for "From" and the
  /// searched destination for "To". They are posted with the status.
  GeoPlace? _fromPlace;
  GeoPlace? _toPlace;
  bool _locating = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _origin = TextEditingController(text: e?.originText ?? '');
    _destination = TextEditingController(text: e?.destinationText ?? '');
    _notes = TextEditingController(text: e?.notes ?? '');
    _vehicle = TextEditingController(text: e?.vehicleDetails ?? '');
    _distance = TextEditingController(
      text: e?.distanceKm == null ? '' : e!.distanceKm!.toStringAsFixed(0),
    );
    _askedFare = TextEditingController(
      text: e?.askedFare == null ? '' : e!.askedFare!.toStringAsFixed(0),
    );
    if (e != null) {
      _departure = e.departureTime;
      _limit = e.companionLimit;
      _gender = e.genderPreference;
      _hasVehicle = e.hasVehicle;
      _acceptsPackage = e.acceptsPackage;
      if (e.originLat != null && e.originLng != null) {
        _fromPlace = GeoPlace(
          name: e.originText,
          lat: e.originLat!,
          lon: e.originLng!,
        );
      }
      if (e.destinationLat != null && e.destinationLng != null) {
        _toPlace = GeoPlace(
          name: e.destinationText,
          lat: e.destinationLat!,
          lon: e.destinationLng!,
        );
      }
    }
    _pkgTerms = TextEditingController(text: e?.packageTerms ?? '');
    final me = ref.read(authProvider);
    final driverVerified = me?.isDriverVerified == true ||
        me?.driverStatus == DriverStatus.approved;
    if (driverVerified) {
      _hasVehicle = true;
      if (_vehicle.text.trim().isEmpty &&
          (me?.vehicleModel ?? '').trim().isNotEmpty) {
        _vehicle.text = me!.vehicleModel!.trim();
      }
    }
  }

  /// True when this account is an admin-approved driver: the vehicle is
  /// implied, so the "I have a vehicle" switch is hidden.
  bool get _driverVerified {
    final me = ref.read(authProvider);
    final profile = ref.read(driverProfileProvider).valueOrNull;
    return me?.isDriverVerified == true ||
        me?.driverStatus == DriverStatus.approved ||
        profile?.isDriverVerified == true ||
        profile?.driverStatus == DriverStatus.approved;
  }

  @override
  void dispose() {
    _origin.dispose();
    _destination.dispose();
    _notes.dispose();
    _vehicle.dispose();
    _distance.dispose();
    _askedFare.dispose();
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

  /// Capture the current GPS position for "From" and name it via OSM.
  Future<void> _useCurrentLocation() async {
    if (_locating) return;
    setState(() => _locating = true);
    try {
      final pos = await currentPosition();
      if (pos == null) {
        throw StateError(
          'Could not get your position. Turn on GPS, or pick the point on the map.',
        );
      }
      GeoPlace? named;
      try {
        named = await ref.read(extrasRepoProvider).reverseGeocode(
              lat: pos.latitude,
              lon: pos.longitude,
            );
      } catch (_) {
        // Naming is best effort; the coordinates still work.
      }
      final place = named ??
          GeoPlace(
            name: 'Current location',
            lat: pos.latitude,
            lon: pos.longitude,
          );
      if (!mounted) return;
      setState(() {
        _fromPlace = place;
        _origin.text = place.name;
      });
    } catch (e) {
      if (mounted) {
        HaiderToast.show(
          context,
          e.toString().replaceFirst('StateError: ', ''),
          kind: HaiderStatusKind.danger,
        );
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  /// Resolve typed text to a point (used when a field is submitted).
  Future<GeoPlace?> _firstPlace(String query) async {
    if (query.trim().length < 2) return null;
    try {
      final found =
          await ref.read(extrasRepoProvider).searchPlaces(query.trim());
      return found.isEmpty ? null : found.first;
    } catch (_) {
      return null;
    }
  }

  Future<void> _resolveOriginText() async {
    final place = await _firstPlace(_origin.text);
    if (place != null && mounted) setState(() => _fromPlace = place);
  }

  Future<void> _resolveDestinationText() async {
    final place = await _firstPlace(_destination.text);
    if (place != null && mounted) setState(() => _toPlace = place);
  }

  /// Open the full-screen OSM picker and return the chosen point.
  Future<GeoPlace?> _pickOnMap({
    required String title,
    GeoPlace? initial,
  }) {
    final from = _fromPlace;
    return Navigator.of(context).push<GeoPlace>(
      MaterialPageRoute(
        builder: (_) => PlacePickerScreen(
          title: title,
          initial: initial,
          fallbackCenter: from == null ? null : LatLng(from.lat, from.lon),
        ),
      ),
    );
  }

  Future<void> _pickDestination({LatLng? at}) async {
    final place = await _pickOnMap(
      title: 'Pick destination',
      initial: at != null
          ? GeoPlace(name: '', lat: at.latitude, lon: at.longitude)
          : _toPlace,
    );
    if (place == null || !mounted) return;
    setState(() {
      _toPlace = place;
      _destination.text = place.name;
    });
  }

  Future<void> _pickOrigin({LatLng? at}) async {
    final place = await _pickOnMap(
      title: 'Pick pickup point',
      initial: at != null
          ? GeoPlace(name: '', lat: at.latitude, lon: at.longitude)
          : _fromPlace,
    );
    if (place == null || !mounted) return;
    setState(() {
      _fromPlace = place;
      _origin.text = place.name;
    });
  }

  /// OpenStreetMap preview of the picked points, with a search button.
  Widget _mapPreview() {
    final from = _fromPlace;
    final to = _toPlace;
    final points = <LatLng>[
      if (from != null) LatLng(from.lat, from.lon),
      if (to != null) LatLng(to.lat, to.lon),
    ];
    return ClipRRect(
      borderRadius: BorderRadius.circular(HaiderRadius.r16),
      child: SizedBox(
        height: 220,
        child: Stack(
          children: [
            FlutterMap(
              key: ValueKey(
                points.map((p) => '${p.latitude},${p.longitude}').join('|'),
              ),
              options: MapOptions(
                initialCenter: points.isEmpty
                    ? const LatLng(30.3753, 69.3451)
                    : points.first,
                initialZoom: points.isEmpty ? 5 : 13,
                initialCameraFit: points.length > 1
                    ? CameraFit.coordinates(
                        coordinates: points,
                        padding: const EdgeInsets.all(48),
                      )
                    : null,
                interactionOptions: const InteractionOptions(
                  flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                ),
                onTap: (_, point) => _pickDestination(at: point),
              ),
              children: [
                TileLayer(
                  urlTemplate:
                      'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.haider.co_ride',
                ),
                MarkerLayer(
                  markers: [
                    if (from != null)
                      Marker(
                        point: LatLng(from.lat, from.lon),
                        width: 40,
                        height: 40,
                        child: const Icon(
                          Icons.trip_origin_rounded,
                          color: Colors.green,
                          size: 32,
                        ),
                      ),
                    if (to != null)
                      Marker(
                        point: LatLng(to.lat, to.lon),
                        width: 40,
                        height: 40,
                        child: const Icon(
                          Icons.location_on_rounded,
                          color: Colors.red,
                          size: 36,
                        ),
                      ),
                  ],
                ),
              ],
            ),
            Positioned(
              top: HaiderSpacing.s8,
              right: HaiderSpacing.s8,
              child: Material(
                color: Theme.of(context).colorScheme.surface,
                elevation: 3,
                shape: const CircleBorder(),
                child: IconButton(
                  icon: const Icon(Icons.search_rounded),
                  tooltip: 'Pick on map',
                  onPressed: _pickDestination,
                ),
              ),
            ),
          ],
        ),
      ),
    );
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
      final distance = double.tryParse(_distance.text.trim());
      final asked = double.tryParse(_askedFare.text.trim());
      final verifiedDriver = _driverVerified;
      final hasVehicle = _hasVehicle || verifiedDriver;
      final vehicleText = _vehicle.text.trim().isEmpty
          ? (me.vehicleModel ?? '').trim()
          : _vehicle.text.trim();
      if (widget.existing == null) {
        await repo.postStatus(
          RideStatus(
            id: '',
            userId: me.id,
            originText: _origin.text,
            originLat: _fromPlace?.lat,
            originLng: _fromPlace?.lon,
            destinationText: _destination.text,
            destinationLat: _toPlace?.lat,
            destinationLng: _toPlace?.lon,
            departureTime: _departure,
            notes: _notes.text,
            companionLimit: _limit,
            genderPreference: _gender,
            hasVehicle: hasVehicle,
            vehicleDetails: hasVehicle ? vehicleText : null,
            // Fare sharing is always on: cost is shared with companions.
            fareSplit: true,
            acceptsPackage: _acceptsPackage,
            packageTerms: _acceptsPackage ? _pkgTerms.text : '',
            distanceKm: distance,
            askedFare: asked,
            createdAt: DateTime.now(),
          ),
        );
      } else {
        await repo.updateStatus(
          widget.existing!.copyWith(
            originText: _origin.text,
            originLat: _fromPlace?.lat,
            originLng: _fromPlace?.lon,
            destinationText: _destination.text,
            destinationLat: _toPlace?.lat,
            destinationLng: _toPlace?.lon,
            departureTime: _departure,
            notes: _notes.text,
            companionLimit: _limit,
            genderPreference: _gender,
            hasVehicle: hasVehicle,
            vehicleDetails: hasVehicle ? vehicleText : null,
            fareSplit: true,
            acceptsPackage: _acceptsPackage,
            packageTerms: _acceptsPackage ? _pkgTerms.text : '',
            distanceKm: distance,
            askedFare: asked,
          ),
        );
      }
      ref.invalidate(feedProvider);
      bumpRefresh(ref);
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
    final me = ref.watch(authProvider);
    final driverProfile = ref.watch(driverProfileProvider).valueOrNull;
    final verifiedDriver = me?.isDriverVerified == true ||
        me?.driverStatus == DriverStatus.approved ||
        driverProfile?.isDriverVerified == true ||
        driverProfile?.driverStatus == DriverStatus.approved;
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
              onChanged: (value) {
                if (_fromPlace != null && value != _fromPlace!.name) {
                  setState(() => _fromPlace = null);
                }
              },
              onSubmitted: (_) => _resolveOriginText(),
            ),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: HaiderSpacing.s8,
              children: [
                TextButton.icon(
                  onPressed: _locating ? null : _useCurrentLocation,
                  icon: _locating
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.my_location_rounded),
                  label: Text(
                    _locating ? 'Locating…' : 'Use my current location',
                  ),
                ),
                TextButton.icon(
                  onPressed: () => _pickOrigin(),
                  icon: const Icon(Icons.map_rounded),
                  label: const Text('Pick on map'),
                ),
              ],
            ),
            const SizedBox(height: HaiderSpacing.s8),
            HaiderTextField(
              label: 'To (destination city)',
              hint: 'Search or type a destination',
              controller: _destination,
              onChanged: (value) {
                if (_toPlace != null && value != _toPlace!.name) {
                  setState(() => _toPlace = null);
                }
              },
              onSubmitted: (_) => _resolveDestinationText(),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => _pickDestination(),
                icon: const Icon(Icons.pin_drop_rounded),
                label: const Text('Pick destination on map'),
              ),
            ),
            const SizedBox(height: HaiderSpacing.s8),
            _mapPreview(),
            const SizedBox(height: HaiderSpacing.s4),
            Text(
              'Tap the map or the search button to pick the exact destination.',
              style: HaiderText.small.copyWith(color: p.inkMuted),
            ),
            const SizedBox(height: HaiderSpacing.s16),
            HaiderTextField(
              label: 'Distance (km, optional)',
              hint: '380',
              controller: _distance,
              keyboardType: TextInputType.number,
              helper: 'Used to estimate the fare from the live pricing rules.',
            ),
            const SizedBox(height: HaiderSpacing.s16),
            HaiderTextField(
              label: 'Your fare (Rs, optional)',
              hint: 'Leave empty to use the estimate',
              controller: _askedFare,
              keyboardType: TextInputType.number,
              helper: 'Set your own asking fare. Companions can offer a fare when they request.',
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
            if (verifiedDriver) ...[
              // Verified drivers already have a checked vehicle: only the
              // field is shown, so they can change it for today's trip.
              HaiderTextField(
                label: 'Vehicle',
                hint: 'Honda City',
                controller: _vehicle,
                helper: 'Change it only if you are using a different vehicle today.',
              ),
            ] else ...[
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
            ],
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
