import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart'
    show CupertinoIcons, CupertinoSlidingSegmentedControl;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:haider_ui/haider_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../models/models.dart';
import '../providers.dart';
import '../widgets/common.dart';
import '../widgets/driver_gate.dart';
import '../widgets/ride_offers.dart';
import '../widgets/ride_sos.dart';
import 'profile.dart';
import '../widgets/pill.dart';

/// Status detail (work screen). Poster info, rating, verification badge,
/// spots left, Request to Join. Phone stays masked; the exact pickup
/// point is never shown here — it is agreed in chat after acceptance.
class StatusDetailScreen extends ConsumerStatefulWidget {
  const StatusDetailScreen({super.key, required this.statusId});

  final String statusId;

  @override
  ConsumerState<StatusDetailScreen> createState() => _StatusDetailScreenState();
}

class _StatusDetailScreenState extends ConsumerState<StatusDetailScreen> {
  final _message = TextEditingController();
  final _pkgDesc = TextEditingController();
  final _pkgWeight = TextEditingController();
  final _dropOffContact = TextEditingController();
  final _offerFare = TextEditingController();
  RequestType _requestType = RequestType.companion;
  PackageSize _pkgSize = PackageSize.m;
  bool _contentsDeclared = false;
  String? _error;
  bool _sending = false;
  bool _sent = false;
  bool _overduePrompted = false;

  /// Seats this companion wants to book (clamped to the ride's free seats).
  int _seats = 1;

  /// The offer field mirrors ride price × seats until the companion types
  /// their own number; after that it stays theirs.
  bool _fareAuto = true;
  bool _farePrefilled = false;
  bool _settingFare = false;

  void _setFare(double value) {
    _settingFare = true;
    _offerFare.text = value.toStringAsFixed(0);
    _settingFare = false;
  }

  void _onFareTyped() {
    if (!_settingFare) _fareAuto = false;
  }

  @override
  void initState() {
    super.initState();
    _offerFare.addListener(_onFareTyped);
  }

  /// The declined request whose fare was already copied into the offer field
  /// (so a rebuild never overwrites what the companion typed).
  String? _prefilledFrom;

  void _prefillDeclinedOffer(RideRequest request) {
    if (_prefilledFrom == request.id) return;
    _prefilledFrom = request.id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_offerFare.text.trim().isEmpty && request.offerFare != null) {
        _offerFare.text = request.offerFare!.toStringAsFixed(0);
      }
    });
  }

  /// A posted ride whose departure has passed but that is still open is a
  /// limbo entry: the driver must be asked to complete, cancel or expire it
  /// instead of silently waking up to "Expired" in history.
  void _maybePromptOverdue(RideStatus status, WidgetRef ref) {
    if (_overduePrompted) return;
    if (status.userId != ref.read(authProvider)?.id) return;
    if (!status.departureTime.isBefore(DateTime.now())) return;
    if (![RideStatusState.active, RideStatusState.matched, RideStatusState.full]
        .contains(status.effectiveStateAt(DateTime.now()))) {
      return;
    }
    _overduePrompted = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final canComplete = status.companionsAccepted > 0;
      final action = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          title: const Text('Your ride time has passed'),
          content: Text(
            canComplete
                ? 'Complete it if the trip is done, cancel it if it did not '
                    'happen, or leave it and it will expire.'
                : 'Nobody joined. Cancel it, or leave it and it will expire.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, 'expire'),
              child: const Text('Let it expire'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, 'cancel'),
              child: const Text('Cancel ride'),
            ),
            if (canComplete)
              TextButton(
                onPressed: () => Navigator.pop(context, 'complete'),
                child: const Text('Complete ride'),
              ),
          ],
        ),
      );
      if (!mounted || action == null || action == 'expire') return;
      final repo = ref.read(rideRepoProvider);
      try {
        if (action == 'complete') {
          await repo.completeStatus(status.id, status.userId);
        } else {
          await repo.cancelStatus(status.id, status.userId);
        }
        ref.invalidate(feedProvider);
        bumpRefresh(ref);
        if (!mounted) return;
        if (action == 'complete') {
          await offerGoOnlineAfterRide(context, ref);
          if (!mounted) return;
        }
        HaiderToast.show(
          context,
          action == 'complete' ? 'Ride completed' : 'Ride cancelled',
          kind: HaiderStatusKind.success,
        );
        if (action == 'cancel') Navigator.pop(context);
      } catch (e) {
        if (mounted) {
          HaiderToast.show(context, e.toString(),
              kind: HaiderStatusKind.danger);
        }
      }
    });
  }

  /// Completes a ride. The server refuses while an accepted companion has
  /// no payment, and the amount is always declared by the companion - the
  /// driver never types what was paid.
  Future<void> _completeRide(RideStatus status) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Complete this ride?'),
        content: const Text(
          'Mark it completed once the trip is over. Every companion must have '
          'paid from their own app first. Live positions are cleared.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Not yet'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Complete ride'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await ref.read(rideRepoProvider).completeStatus(status.id, status.userId);
      ref.invalidate(feedProvider);
      bumpRefresh(ref);
      if (!mounted) return;
      await offerGoOnlineAfterRide(context, ref);
      if (mounted) {
        HaiderToast.show(context, 'Ride completed',
            kind: HaiderStatusKind.success);
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        HaiderToast.show(
          context,
          e.toString().replaceFirst('ApiException: ', ''),
          kind: HaiderStatusKind.danger,
        );
      }
    }
  }

  @override
  void dispose() {
    _offerFare.removeListener(_onFareTyped);
    _message.dispose();
    _pkgDesc.dispose();
    _pkgWeight.dispose();
    _dropOffContact.dispose();
    _offerFare.dispose();
    super.dispose();
  }

  Future<void> _request(RideStatus status) async {
    final me = ref.read(authProvider);
    if (me == null) return;
    setState(() {
      _error = null;
      _sending = true;
    });
    try {
      // Package requests need the contents declaration: no cash, no
      // valuables, no illegal/prohibited items.
      if (_requestType == RequestType.package && !_contentsDeclared) {
        throw StateError('Confirm the package declaration before requesting.');
      }
      // Seats are a companion concept only; a package is one item. The offer
      // field is the total for the booking (prefilled as ride price × seats
      // and kept in sync by the seat stepper).
      final int seats = _requestType == RequestType.package
          ? 1
          : _seats.clamp(1, status.spotsLeft < 1 ? 1 : status.spotsLeft);
      final double? offer = double.tryParse(_offerFare.text.trim());
      await ref
          .read(rideRepoProvider)
          .requestToJoin(
            rideStatusId: status.id,
            requesterId: me.id,
            message: _message.text,
            requestType: _requestType,
            seats: seats,
            packageDescription: _requestType == RequestType.package
                ? _pkgDesc.text
                : null,
            packageSize: _requestType == RequestType.package ? _pkgSize : null,
            packageWeightKg: _requestType == RequestType.package
                ? double.tryParse(_pkgWeight.text.trim())
                : null,
            dropOffContact:
                _requestType == RequestType.package &&
                    _dropOffContact.text.trim().isNotEmpty
                ? _dropOffContact.text
                : null,
            offerFare: offer,
          );
      bumpRefresh(ref);
      setState(() => _sent = true);
      if (mounted) {
        HaiderToast.show(
          context,
          'Request sent',
          kind: HaiderStatusKind.success,
        );
      }
    } catch (e) {
      setState(() => _error = e.toString().replaceFirst('StateError: ', ''));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  /// Review the booking (seats, fare, route) before anything is sent.
  Future<void> _confirmAndRequest(RideStatus status) async {
    final int seats = _requestType == RequestType.package
        ? 1
        : (_seats < 1
            ? 1
            : (_seats > status.spotsLeft
                ? (status.spotsLeft < 1 ? 1 : status.spotsLeft)
                : _seats));
    final ok = await showBookingSummary(
      context,
      status: status,
      seats: seats,
      totalOffer: double.tryParse(_offerFare.text.trim()),
      requestType: _requestType,
    );
    if (ok == true && mounted) await _request(status);
  }

  void _shareTrip(RideStatus status, AppUser poster) {
    // Share trip details with a trusted contact: destination + time +
    // poster name only. No live location, no tracking, no phone.
    Share.share(
      'I am travelling with ${poster.name} from ${status.originText} '
      'to ${status.destinationText} on ${formatDeparture(status.departureTime)}. '
      'Shared from Safar.',
      subject: 'My Safar trip',
    );
  }

  Future<void> _raiseSos(RideStatus status) async {
    final me = ref.read(authProvider);
    if (me == null) return;
    try {
      final event = await ref
          .read(extrasRepoProvider)
          .raiseSos(
            rideStatusId: status.id,
            message:
                'SOS during ${status.originText} to ${status.destinationText}',
            userId: me.id,
          );
      bumpRefresh(ref);
      if (!mounted) return;
      final link = apiBaseUrl.isEmpty
          ? event.shareToken
          : '$apiBaseUrl/sos/share.php?token=${event.shareToken}';
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('SOS raised'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'The safety team has been alerted. Share this live trip '
                'link with someone you trust:',
              ),
              const SizedBox(height: HaiderSpacing.s12),
              SelectableText(link, style: HaiderText.small),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: link));
                if (context.mounted) Navigator.pop(context);
              },
              child: const Text('Copy link'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) {
        HaiderToast.show(
          context,
          e.toString().replaceFirst('ApiException: ', ''),
          kind: HaiderStatusKind.danger,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = ref.watch(rideRepoProvider);
    final me = ref.watch(authProvider);
    final statusId = widget.statusId;
    final statusAsync = ref.watch(rideStatusProvider(statusId));
    final posterId = statusAsync.valueOrNull?.userId;
    // The poll asks the detail provider to re-read quietly: new data lands
    // without replacing the screen with a skeleton.
    ref.listen(badgeTickProvider, (_, __) {
      ref.read(rideStatusProvider(statusId).notifier).refreshQuietly();
      if (posterId != null) {
        ref.read(userProfileProvider(posterId).notifier).refreshQuietly();
      }
    });
    return Scaffold(
      appBar: AppBar(title: const Text('Trip status')),
      body: statusAsync.when(
        skipLoadingOnReload: true,
        skipLoadingOnRefresh: true,
        loading: () => const Padding(
          padding: EdgeInsets.all(HaiderSpacing.s16),
          child: HaiderSkeleton.card(),
        ),
        error: (_, __) => HaiderErrorState(
          message: 'This status no longer exists.',
          onRetry: () => ref.invalidate(rideStatusProvider(statusId)),
        ),
        data: (status) {
          if (status == null) {
            return HaiderErrorState(
              message: 'This status no longer exists.',
              onRetry: () => Navigator.pop(context),
            );
          }
          final effective = status.effectiveStateAt(DateTime.now());
          final isMine = me?.id == status.userId;
          if (isMine) _maybePromptOverdue(status, ref);
          final poster = ref.watch(userProfileProvider(status.userId)).valueOrNull;
          if (poster == null) {
            return const Padding(
              padding: EdgeInsets.all(HaiderSpacing.s16),
              child: HaiderSkeleton.card(),
            );
          }
              // The agreed fare: what the companion offered, else the
              // poster's asking fare, else the server estimate.
              final myRequests =
                  ref.watch(sentRequestsProvider).valueOrNull ??
                      const <RideRequest>[];
              RideRequest? acceptedRequest;
              RideRequest? latestMine;
              for (final request in myRequests) {
                if (request.rideStatusId != status.id) continue;
                if (latestMine == null ||
                    request.createdAt.isAfter(latestMine.createdAt)) {
                  latestMine = request;
                }
                if (request.status == RequestState.accepted) {
                  acceptedRequest = request;
                }
              }
              // The badge follows the real request, not the local "sent"
              // flag: it turns into Accepted (or back into the form after a
              // decline) as soon as the poster answers.
              final waiting = latestMine != null
                  ? latestMine.status == RequestState.pending
                  : _sent;
              final joined = latestMine?.status == RequestState.accepted;
              final declined = latestMine != null &&
                  (latestMine.status == RequestState.declined ||
                      latestMine.status == RequestState.expired ||
                      latestMine.status == RequestState.cancelled);
              if (declined) _prefillDeclinedOffer(latestMine);
              final maxSeats = status.spotsLeft < 1 ? 1 : status.spotsLeft;
              final seats = _seats < 1
                  ? 1
                  : (_seats > maxSeats ? maxSeats : _seats);
              // The ride's own price is the starting bid: fill the offer
              // with price × seats once, unless the companion already typed.
              final rideSeatPrice = status.askedFare ?? status.estimatedFare;
              if (!isMine &&
                  rideSeatPrice != null &&
                  !_farePrefilled &&
                  _offerFare.text.trim().isEmpty) {
                _farePrefilled = true;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _setFare(rideSeatPrice * seats);
                });
              }
              final agreedFare =
                  acceptedRequest?.offerFare ??
                  status.askedFare ??
                  status.estimatedFare;
              final myPayments =
                  ref.watch(myPaymentsProvider).valueOrNull ??
                  const <Payment>[];
              final alreadyPaid =
                  me != null &&
                  myPayments.any(
                    (p) =>
                        p.rideStatusId == status.id &&
                        p.payerId == me.id &&
                        (p.status == 'paid' || p.status == 'pending'),
                  );
              return _DetailBody(
                status: status,
                effective: effective,
                poster: poster,
                isMine: isMine,
                profileComplete: me?.isProfileComplete ?? false,
                sent: waiting,
                joined: joined,
                declined: declined,
                seats: seats,
                onSeatsChanged: (n) {
                  setState(() => _seats = n);
                  if (_fareAuto && rideSeatPrice != null) {
                    _setFare(rideSeatPrice * n);
                  }
                },
                bookedSeats: latestMine?.seats ?? 1,
                sending: _sending,
                error: _error,
                messageController: _message,
                pkgDescController: _pkgDesc,
                pkgWeightController: _pkgWeight,
                dropOffContactController: _dropOffContact,
                offerFareController: _offerFare,
                requestType: _requestType,
                pkgSize: _pkgSize,
                contentsDeclared: _contentsDeclared,
                canPay: !isMine && acceptedRequest != null && !alreadyPaid,
                paid: alreadyPaid,
                onRequestTypeChanged: (t) => setState(() => _requestType = t),
                onPkgSizeChanged: (s) => setState(() => _pkgSize = s),
                onContentsDeclaredChanged: (v) =>
                    setState(() => _contentsDeclared = v),
                onRequest: () => _confirmAndRequest(status),
                onShare: () => _shareTrip(status, poster),
                onMap: () => Navigator.pushNamed(
                  context,
                  '/map',
                  arguments: (
                    status.id,
                    status.originText,
                    status.destinationText,
                    status.originLat,
                    status.originLng,
                    status.destinationLat,
                    status.destinationLng,
                  ),
                ),
                onFare: () => Navigator.pushNamed(
                  context,
                  '/fare',
                  arguments: status.distanceKm,
                ),
                onPay: () => Navigator.pushNamed(
                  context,
                  '/pay',
                  arguments: (
                    status.id,
                    poster.id,
                    // What the companion offered (else the asking fare or
                    // estimate) - the exact amount, never a split share.
                    agreedFare,
                  ),
                ),
                onSos: () => _raiseSos(status),
                onComplete: () => _completeRide(status),
                onEdit: () =>
                    Navigator.pushNamed(context, '/post', arguments: status),
                onCancel: () async {
                  await repo.cancelStatus(status.id, status.userId);
                  bumpRefresh(ref);
                  if (context.mounted) Navigator.pop(context);
                },
              );
        },
      ),
    );
  }
}

class _DetailBody extends StatelessWidget {
  const _DetailBody({
    required this.status,
    required this.effective,
    required this.poster,
    required this.isMine,
    required this.profileComplete,
    required this.sent,
    required this.joined,
    required this.declined,
    required this.seats,
    required this.onSeatsChanged,
    this.bookedSeats = 1,
    required this.sending,
    required this.error,
    required this.messageController,
    required this.pkgDescController,
    required this.pkgWeightController,
    required this.dropOffContactController,
    required this.offerFareController,
    required this.requestType,
    required this.pkgSize,
    required this.contentsDeclared,
    required this.canPay,
    required this.paid,
    required this.onRequestTypeChanged,
    required this.onPkgSizeChanged,
    required this.onContentsDeclaredChanged,
    required this.onRequest,
    required this.onShare,
    required this.onMap,
    required this.onFare,
    required this.onPay,
    required this.onSos,
    required this.onComplete,
    required this.onEdit,
    required this.onCancel,
  });

  final RideStatus status;
  final RideStatusState effective;
  final AppUser poster;
  final bool isMine;
  final bool profileComplete;

  /// A request of mine is still pending on this ride.
  final bool sent;

  /// A request of mine was accepted: I am on the ride.
  final bool joined;

  /// My last request here was declined / expired: it can be sent again.
  final bool declined;

  /// Seats this booking wants, and how the stepper changes it.
  final int seats;
  final ValueChanged<int> onSeatsChanged;

  /// Seats in my accepted booking (shown in the accepted badge).
  final int bookedSeats;
  final bool sending;
  final String? error;
  final TextEditingController messageController;
  final TextEditingController pkgDescController;
  final TextEditingController pkgWeightController;
  final TextEditingController dropOffContactController;
  final TextEditingController offerFareController;
  final RequestType requestType;
  final PackageSize pkgSize;
  final bool contentsDeclared;
  final bool canPay;
  final bool paid;
  final ValueChanged<RequestType> onRequestTypeChanged;
  final ValueChanged<PackageSize> onPkgSizeChanged;
  final ValueChanged<bool> onContentsDeclaredChanged;
  final VoidCallback onRequest;
  final VoidCallback onShare;
  final VoidCallback onMap;
  final VoidCallback onFare;
  final VoidCallback onPay;
  final VoidCallback onSos;
  final VoidCallback onComplete;
  final VoidCallback onEdit;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    // A matched ride with free seats still takes requests - only a full or
    // ended ride is closed (the server allows requests on matched rides).
    final open = (effective == RideStatusState.active ||
            effective == RideStatusState.matched) &&
        !status.isFull;
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(HaiderSpacing.s16),
        children: [
          StatusCard(status: status, poster: poster, onTap: () {}),
          const SizedBox(height: HaiderSpacing.s16),
          HaiderBadge(
            label: 'Status: ${effective.label}',
            kind: open ? HaiderStatusKind.success : HaiderStatusKind.neutral,
            icon: open ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.info_circle,
          ),
          const SizedBox(height: HaiderSpacing.s12),
          // The facts a companion needs before joining, always visible:
          // distance, departure, free seats and how the fare works.
          Wrap(
            spacing: HaiderSpacing.s8,
            runSpacing: HaiderSpacing.s8,
            children: [
              if (status.distanceKm != null && status.distanceKm! > 0)
                HaiderBadge(
                  label: '${status.distanceKm!.toStringAsFixed(1)} km',
                  kind: HaiderStatusKind.neutral,
                  icon: CupertinoIcons.resize_h,
                ),
              HaiderBadge(
                label: formatDeparture(status.departureTime),
                kind: HaiderStatusKind.neutral,
                icon: CupertinoIcons.clock,
              ),
              if (status.isRoundTrip)
                HaiderBadge(
                  label: status.returnTime == null
                      ? 'Round trip'
                      : 'Returns ${formatDeparture(status.returnTime!)}',
                  kind: HaiderStatusKind.info,
                  icon: CupertinoIcons.arrow_uturn_left,
                ),
              HaiderBadge(
                label: status.spotsLeft > 0
                    ? '${status.spotsLeft} seat${status.spotsLeft == 1 ? '' : 's'} left'
                    : 'Full',
                kind: status.spotsLeft > 0
                    ? HaiderStatusKind.success
                    : HaiderStatusKind.neutral,
                icon: CupertinoIcons.person_fill,
              ),
              if (status.fareSplit)
                HaiderBadge(
                  label: 'Fare split',
                  kind: HaiderStatusKind.info,
                  icon: CupertinoIcons.arrow_branch,
                ),
            ],
          ),
          const SizedBox(height: HaiderSpacing.s16),
          // The price is the anchor of the deal: show it before the
          // poster card and the safety banner, not buried below them.
          if (status.askedFare != null || status.estimatedFare != null) ...[
            _RideFareCard(status: status, onFare: onFare),
            const SizedBox(height: HaiderSpacing.s16),
          ],
          _PosterRow(poster: poster, onShare: onShare),
          const SizedBox(height: HaiderSpacing.s16),
          RideSosBanner(rideStatusId: status.id),
          const SizedBox(height: HaiderSpacing.s16),
          Row(
            children: [
              Expanded(
                child: Pill.secondary(
                  label: 'Live map',
                  icon: CupertinoIcons.map,
                  onPressed: onMap,
                ),
              ),
              if (canPay) ...[
                const SizedBox(width: HaiderSpacing.s8),
                Expanded(
                  child: Pill(
                    label: 'Pay fare',
                    icon: CupertinoIcons.creditcard,
                    onPressed: onPay,
                  ),
                ),
              ],
            ],
          ),
          if (paid) ...[
            const SizedBox(height: HaiderSpacing.s8),
            const Align(
              alignment: Alignment.centerLeft,
              child: HaiderBadge(
                label: 'Paid — payment is final',
                kind: HaiderStatusKind.success,
                icon: CupertinoIcons.checkmark_circle_fill,
              ),
            ),
          ],
          const SizedBox(height: HaiderSpacing.s8),
          // SOS is only for people actually on the ride: until a companion
          // is accepted there is nobody to alert, so the button stays hidden
          // (it appears the moment a request is accepted).
          if (effective == RideStatusState.active ||
              (status.companionsAccepted > 0 && !effective.isHistory))
            Row(
              children: [
                // Once a companion is matched the fare is settled between the
                // two of them; the estimate is only useful before that.
                if (effective == RideStatusState.active) ...[
                  Expanded(
                    child: Pill.secondary(
                      label: 'Fare estimate',
                      icon: CupertinoIcons.plus_slash_minus,
                      onPressed: onFare,
                    ),
                  ),
                  const SizedBox(width: HaiderSpacing.s8),
                ],
                if (status.companionsAccepted > 0 && !effective.isHistory)
                  Expanded(
                    child: Pill.danger(
                      label: 'Emergency SOS',
                      icon: CupertinoIcons.exclamationmark_triangle_fill,
                      onPressed: onSos,
                    ),
                  ),
              ],
            ),
          if (!isMine && effective.isHistory) ...[
            const SizedBox(height: HaiderSpacing.s16),
            _ReviewAction(rideId: status.id, toUserId: poster.id),
          ],
          if (!isMine && open && !sent && !joined) ...[
            const SizedBox(height: HaiderSpacing.s24),
            // PROFILE GATING (UI level): locked until the profile is
            // complete; the repository enforces the same rule.
            if (!profileComplete) ...[
              Pill(
                label: 'Request to join (locked)',
                icon: CupertinoIcons.lock_fill,
                onPressed: () {
                  HaiderToast.show(
                    context,
                    'Complete your profile first to request a ride.',
                    kind: HaiderStatusKind.warning,
                  );
                  Navigator.pushNamed(context, '/edit-profile');
                },
              ),
            ] else ...[
              if (status.acceptsPackage) ...[
                Text(
                  'Request as',
                  style: HaiderText.label.copyWith(color: p.ink),
                ),
                const SizedBox(height: HaiderSpacing.s8),
                CupertinoSlidingSegmentedControl<RequestType>(
                  groupValue: requestType,
                  backgroundColor: p.surfaceHigh,
                  thumbColor: p.surface,
                  children: {
                    for (final t in RequestType.values)
                      t: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          t.label,
                          style: HaiderText.small.copyWith(
                            color: p.ink,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  },
                  onValueChanged: (t) {
                    if (t != null) onRequestTypeChanged(t);
                  },
                ),
                const SizedBox(height: HaiderSpacing.s16),
              ],
              if (requestType == RequestType.companion) ...[
                _SeatStepper(
                  seats: seats,
                  max: status.spotsLeft < 1 ? 1 : status.spotsLeft,
                  onChanged: onSeatsChanged,
                ),
                const SizedBox(height: HaiderSpacing.s16),
              ],
              if (requestType == RequestType.package) ...[
                if (status.packageTerms.isNotEmpty) ...[
                  Text(
                    'Poster\'s package terms: ${status.packageTerms}',
                    style: HaiderText.small.copyWith(color: p.inkMuted),
                  ),
                  const SizedBox(height: HaiderSpacing.s16),
                ],
                HaiderTextField(
                  label: 'What is the package?',
                  hint: 'Books and clothes',
                  controller: pkgDescController,
                ),
                const SizedBox(height: HaiderSpacing.s16),
                CupertinoSlidingSegmentedControl<PackageSize>(
                  groupValue: pkgSize,
                  backgroundColor: p.surfaceHigh,
                  thumbColor: p.surface,
                  children: {
                    for (final s in PackageSize.values)
                      s: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          s.label,
                          style: HaiderText.small.copyWith(
                            color: p.ink,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  },
                  onValueChanged: (s) {
                    if (s != null) onPkgSizeChanged(s);
                  },
                ),
                const SizedBox(height: HaiderSpacing.s16),
                HaiderTextField(
                  label: 'Approximate weight (kg)',
                  hint: '8',
                  controller: pkgWeightController,
                  keyboardType: TextInputType.number,
                  helper: 'Max 30 kg — it has to fit in a car boot.',
                ),
                const SizedBox(height: HaiderSpacing.s16),
                HaiderTextField(
                  label: 'Drop-off contact (if not you)',
                  hint: 'Name + phone of the person receiving it',
                  controller: dropOffContactController,
                  helper:
                      'Only shown to the poster, and in chat after acceptance.',
                ),
                CheckboxListTile(
                  title: Text(
                    'I declare this package has no cash, valuables or illegal / prohibited items.',
                    style: HaiderText.small,
                  ),
                  value: contentsDeclared,
                  onChanged: (v) => onContentsDeclaredChanged(v ?? false),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                ),
              ],
              _FareCompare(
                askedFare: status.askedFare,
                estimatedFare: status.estimatedFare,
                offerController: offerFareController,
              ),
              const SizedBox(height: HaiderSpacing.s12),
              HaiderTextField(
                label: 'Your offer (Rs total, optional)',
                hint: 'e.g. 1200',
                controller: offerFareController,
                keyboardType: TextInputType.number,
                helper:
                    'Starts at the ride price × seats; changing seats updates it. Edit it to bid your own.',
              ),
              _OfferTotal(controller: offerFareController, seats: seats),
              const SizedBox(height: HaiderSpacing.s16),
              HaiderTextField(
                label: 'Message to the poster (optional)',
                hint: 'Hi, I would like to join.',
                controller: messageController,
                maxLines: 2,
              ),
              if (error != null) ...[
                const SizedBox(height: HaiderSpacing.s8),
                Text(
                  error!,
                  style: HaiderText.small.copyWith(
                    color: HaiderStatus.of(HaiderStatusKind.danger, p),
                  ),
                ),
              ],
              const SizedBox(height: HaiderSpacing.s16),
              Pill(
                label: requestType == RequestType.package
                    ? 'Request to send package'
                    : 'Request to join',
                loading: sending,
                onPressed: sending ? null : onRequest,
              ),
            ],
          ],
          if (sent) ...[
            const SizedBox(height: HaiderSpacing.s24),
            HaiderBadge(
              label: 'Request sent — waiting for the poster',
              kind: HaiderStatusKind.info,
              icon: CupertinoIcons.clock,
            ),
          ],
          if (joined) ...[
            const SizedBox(height: HaiderSpacing.s24),
            HaiderBadge(
              label:
                  'Accepted${bookedSeats > 1 ? ' · $bookedSeats seats' : ''} — you are on this ride. Chat with the driver is open.',
              kind: HaiderStatusKind.success,
              icon: CupertinoIcons.checkmark_circle_fill,
            ),
          ],
          if (declined) ...[
            const SizedBox(height: HaiderSpacing.s24),
            HaiderBadge(
              label: 'Your last request was declined. Adjust your fare and send again.',
              kind: HaiderStatusKind.warning,
              icon: CupertinoIcons.info_circle,
            ),
          ],
          if (!open && !isMine) ...[
            const SizedBox(height: HaiderSpacing.s24),
            Text(
              effective == RideStatusState.expired
                  ? 'This trip has already departed.'
                  : 'This status is no longer open.',
              style: HaiderText.small.copyWith(color: p.inkMuted),
              textAlign: TextAlign.center,
            ),
          ],
          if (isMine) _PendingRequests(statusId: status.id),
          if (isMine) _AcceptedCompanions(statusId: status.id),
          if (isMine && !effective.isHistory) ...[
            const SizedBox(height: HaiderSpacing.s24),
            // One primary action for this state; editing and cancelling a
            // status live in a menu so they never compete with Complete.
            if (effective == RideStatusState.matched ||
                effective == RideStatusState.full) ...[
              Pill(
                label: 'Complete ride',
                icon: CupertinoIcons.checkmark_circle_fill,
                onPressed: onComplete,
              ),
              const SizedBox(height: HaiderSpacing.s8),
            ],
            Align(
              alignment: Alignment.centerRight,
              child: PopupMenuButton<String>(
                tooltip: 'Manage status',
                onSelected: (value) async {
                  if (value == 'edit') {
                    onEdit();
                    return;
                  }
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: const Text('Cancel this status?'),
                      content: const Text(
                        'Companions with accepted requests will no longer see it as live.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text('Keep it'),
                        ),
                        TextButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: const Text('Cancel status'),
                        ),
                      ],
                    ),
                  );
                  if (ok == true) onCancel();
                },
                itemBuilder: (context) => [
                  const PopupMenuItem(
                    value: 'edit',
                    child: ListTile(
                      leading: Icon(CupertinoIcons.pencil),
                      title: Text('Edit status'),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'cancel',
                    child: ListTile(
                      leading: Icon(
                        CupertinoIcons.xmark_circle_fill,
                        color: HaiderStatus.of(
                          HaiderStatusKind.danger,
                          context.haider,
                        ),
                      ),
                      title: const Text('Cancel status'),
                    ),
                  ),
                ],
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: HaiderSpacing.s8,
                    vertical: HaiderSpacing.s4,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(CupertinoIcons.slider_horizontal_3, color: p.inkMuted),
                      const SizedBox(width: HaiderSpacing.s4),
                      Text(
                        'Manage status',
                        style: HaiderText.small.copyWith(color: p.inkMuted),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _RideFareCard extends StatelessWidget {
  const _RideFareCard({required this.status, required this.onFare});

  final RideStatus status;
  final VoidCallback onFare;

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    final surge = status.surgeMultiplier;
    final asked = status.askedFare;
    final amount = asked ?? status.estimatedFare;
    return Container(
      padding: const EdgeInsets.all(HaiderSpacing.s16),
      decoration: BoxDecoration(
        color: p.primarySoft,
        borderRadius: BorderRadius.circular(HaiderRadius.r16),
        border: Border.all(color: p.border),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: p.primary,
              shape: BoxShape.circle,
            ),
            child: Icon(
              CupertinoIcons.creditcard,
              color: Theme.of(context).colorScheme.onPrimary,
            ),
          ),
          const SizedBox(width: HaiderSpacing.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  asked != null
                      ? 'Asking fare'
                      : status.estimatedFare != null
                      ? 'Estimated fare'
                      : 'Agree the fare',
                  style: HaiderText.small.copyWith(color: p.inkMuted),
                ),
                Text(
                  amount != null ? 'Rs ${amount.toStringAsFixed(0)}' : '—',
                  style: HaiderText.title.copyWith(
                    color: p.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  [
                    if (status.distanceKm != null && status.distanceKm! > 0)
                      '${status.distanceKm!.toStringAsFixed(1)} km',
                    status.vehicleType,
                    if (surge > 1) '${surge.toStringAsFixed(2)}x surge',
                    if (asked != null && status.estimatedFare != null)
                      'estimate Rs ${status.estimatedFare!.toStringAsFixed(0)}',
                  ].join(' · '),
                  style: HaiderText.small.copyWith(color: p.inkMuted),
                ),
              ],
            ),
          ),
          TextButton(onPressed: onFare, child: const Text('Details')),
        ],
      ),
    );
  }
}

/// Both numbers side by side: what the poster asks and what you offer.
class _FareCompare extends StatelessWidget {
  const _FareCompare({
    required this.askedFare,
    required this.estimatedFare,
    required this.offerController,
  });

  final double? askedFare;
  final double? estimatedFare;
  final TextEditingController offerController;

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    final posterFare = askedFare ?? estimatedFare;
    final label = askedFare != null ? 'Poster fare' : 'Estimated fare';
    return Container(
      padding: const EdgeInsets.all(HaiderSpacing.s12),
      decoration: BoxDecoration(
        color: p.primarySoft,
        borderRadius: BorderRadius.circular(HaiderRadius.r12),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(CupertinoIcons.creditcard, size: 18, color: p.primary),
              const SizedBox(width: HaiderSpacing.s4),
              Expanded(
                child: Text(
                  posterFare == null
                      ? 'Poster has not set a fare yet'
                      : '$label: Rs ${posterFare.toStringAsFixed(0)}',
                  style: HaiderText.small.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: HaiderSpacing.s4),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: offerController,
            builder: (context, value, _) {
              final offer = double.tryParse(value.text.trim());
              return Row(
                children: [
                  Icon(CupertinoIcons.tag_fill, size: 18, color: p.primary),
                  const SizedBox(width: HaiderSpacing.s4),
                  Text(
                    offer == null
                        ? 'Your offer: not set'
                        : 'Your offer: Rs ${offer.toStringAsFixed(0)}',
                    style: HaiderText.small,
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _PosterRow extends StatelessWidget {
  const _PosterRow({required this.poster, required this.onShare});

  final AppUser poster;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => ProfileScreen(userId: poster.id)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(HaiderSpacing.s16),
          child: Row(
            children: [
              UserAvatar(user: poster),
              const SizedBox(width: HaiderSpacing.s12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            poster.name,
                            style: HaiderText.body.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (poster.isVerified || poster.isDriverVerified) ...[
                          const SizedBox(width: HaiderSpacing.s4),
                          Icon(
                            CupertinoIcons.checkmark_seal_fill,
                            size: 16,
                            color: p.primary,
                            semanticLabel: poster.isDriverVerified
                                ? 'Verified driver'
                                : 'Verified',
                          ),
                        ],
                      ],
                    ),
                    if (poster.phone.trim().isNotEmpty)
                      MaskedPhone(phone: poster.phone),
                    if (poster.bio != null && poster.bio!.isNotEmpty)
                      Text(
                        poster.bio!,
                        style: HaiderText.small.copyWith(color: p.inkMuted),
                      ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(CupertinoIcons.share),
                tooltip: 'Share trip with a trusted contact',
                onPressed: onShare,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// My Rides: active rides first, completed/cancelled/expired rides in
/// history (compact tiles, no spots or departure time).
class MyRidesScreen extends ConsumerWidget {
  const MyRidesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(authProvider);
    final mine = ref.watch(myStatusesProvider);
    // Rides joined as a companion live here too, not only in Requests.
    final joined = (ref.watch(sentRequestsProvider).valueOrNull ??
            const <RideRequest>[])
        .where((r) => r.status == RequestState.accepted)
        .toList();
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('My Rides'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Active'),
              Tab(text: 'History'),
            ],
          ),
        ),
        body: me == null
            ? const Center(child: Text('Log in to see your rides.'))
            : mine.when(
                skipLoadingOnReload: true,
                skipLoadingOnRefresh: true,
                loading: () => const Padding(
                  padding: EdgeInsets.all(HaiderSpacing.s16),
                  child: HaiderSkeleton.card(),
                ),
                error: (_, __) => HaiderErrorState(
                  message: 'Could not load your rides.',
                  onRetry: () => ref.invalidate(myStatusesProvider),
                ),
                data: (list) {
                  final now = DateTime.now();
                  final active = <RideStatus>[];
                  final history = <RideStatus>[];
                  for (final s in list) {
                    if (s.effectiveStateAt(now).isHistory) {
                      history.add(s);
                    } else {
                      active.add(s);
                    }
                  }
                  return TabBarView(
                    children: [
                      _MyRidesList(
                        items: active,
                        me: me,
                        history: false,
                        joined: joined.where((r) => !r.isHistory).toList(),
                      ),
                      _MyRidesList(
                        items: history,
                        me: me,
                        history: true,
                        joined: joined.where((r) => r.isHistory).toList(),
                      ),
                    ],
                  );
                },
              ),
      ),
    );
  }
}

class _MyRidesList extends StatelessWidget {
  const _MyRidesList({
    required this.items,
    required this.me,
    required this.history,
    this.joined = const [],
  });

  final List<RideStatus> items;
  final AppUser me;
  final bool history;
  final List<RideRequest> joined;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty && joined.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(HaiderSpacing.s24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                history ? 'No past rides' : 'No active rides',
                style: HaiderText.title,
              ),
              const SizedBox(height: HaiderSpacing.s8),
              Text(
                history
                    ? 'Completed, cancelled and expired rides move here.'
                    : 'Post your first trip status from the home tab.',
                style: HaiderText.small.copyWith(
                  color: context.haider.inkMuted,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.all(HaiderSpacing.s16),
      children: [
        for (final s in items)
          Padding(
            padding: const EdgeInsets.only(bottom: HaiderSpacing.s12),
            child: history
                ? _HistoryRideTile(status: s)
                : StatusCard(
                    status: s,
                    poster: me,
                    onTap: () => Navigator.pushNamed(
                      context,
                      '/status',
                      arguments: s.id,
                    ),
                  ),
          ),
        if (joined.isNotEmpty) ...[
          const SizedBox(height: HaiderSpacing.s8),
          Text('Rides you joined', style: HaiderText.section),
          const SizedBox(height: HaiderSpacing.s8),
          for (final r in joined) _JoinedRideTile(request: r),
        ],
      ],
    );
  }
}

/// A ride the user joined as a companion. It must appear in My Rides (and
/// open the trip, where the review action lives), not only in Requests.
class _JoinedRideTile extends ConsumerWidget {
  const _JoinedRideTile({required this.request});

  final RideRequest request;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FutureBuilder<RideStatus?>(
      future: ref.watch(rideRepoProvider).getStatus(request.rideStatusId),
      builder: (context, snap) {
        final status = snap.data;
        if (status == null) return const SizedBox.shrink();
        final state = status.effectiveStateAt(DateTime.now());
        final kind = state.isHistory
            ? HaiderStatusKind.neutral
            : HaiderStatusKind.success;
        return Card(
          child: ListTile(
            leading: Icon(
              CupertinoIcons.car_fill,
              color: context.haider.primary,
            ),
            title: Text(
              '${status.originText} to ${status.destinationText}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              'Companion · ${formatDeparture(status.departureTime)}',
            ),
            trailing: HaiderBadge(label: state.label, kind: kind),
            onTap: () => Navigator.pushNamed(
              context,
              '/status',
              arguments: status.id,
            ),
          ),
        );
      },
    );
  }
}

class _HistoryRideTile extends StatelessWidget {
  const _HistoryRideTile({required this.status});

  final RideStatus status;

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    final state = status.effectiveStateAt(DateTime.now());
    final kind = switch (state) {
      RideStatusState.completed => HaiderStatusKind.success,
      RideStatusState.cancelled => HaiderStatusKind.danger,
      RideStatusState.expired => HaiderStatusKind.warning,
      _ => HaiderStatusKind.neutral,
    };
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(HaiderRadius.r16),
        onTap: () =>
            Navigator.pushNamed(context, '/status', arguments: status.id),
        child: Padding(
          padding: const EdgeInsets.all(HaiderSpacing.s16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${status.originText} to ${status.destinationText}',
                      style: HaiderText.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: HaiderSpacing.s8),
                  HaiderBadge(label: state.label, kind: kind),
                ],
              ),
              const SizedBox(height: HaiderSpacing.s8),
              Text(
                'Trip date: ${status.departureTime.day}/${status.departureTime.month}/${status.departureTime.year}',
                style: HaiderText.small.copyWith(color: p.inkMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Requests tab: incoming and sent, split into active and history.
/// Declined/cancelled/expired requests and requests whose ride ended
/// belong to history.
class RequestsScreen extends ConsumerWidget {
  const RequestsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final incoming = ref.watch(incomingRequestsProvider);
    final sent = ref.watch(sentRequestsProvider);
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Requests'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Active'),
              Tab(text: 'History'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _RequestsTab(incoming: incoming, sent: sent, history: false),
            _RequestsTab(incoming: incoming, sent: sent, history: true),
          ],
        ),
      ),
    );
  }
}

class _RequestsTab extends StatelessWidget {
  const _RequestsTab({
    required this.incoming,
    required this.sent,
    required this.history,
  });

  final AsyncValue<List<RideRequest>> incoming;
  final AsyncValue<List<RideRequest>> sent;
  final bool history;

  List<RideRequest> _items(List<RideRequest> list) =>
      list.where((r) => r.isHistory == history).toList();

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    final muted = HaiderText.small.copyWith(color: p.inkMuted);
    return ListView(
      padding: const EdgeInsets.all(HaiderSpacing.s16),
      children: [
        const Text('Incoming', style: HaiderText.section),
        const SizedBox(height: HaiderSpacing.s8),
        incoming.when(
          skipLoadingOnReload: true,
          skipLoadingOnRefresh: true,
          loading: () => const HaiderSkeleton.card(),
          error: (_, __) => const Text('Could not load requests.'),
          data: (list) {
            final items = _items(list);
            if (items.isEmpty) {
              return Text(
                history
                    ? 'No past incoming requests.'
                    : 'No incoming requests.',
                style: muted,
              );
            }
            if (history) {
              return Column(
                children: items
                    .map((r) => _HistoryRequestTile(request: r, incoming: true))
                    .toList(),
              );
            }
            final pending = items
                .where((r) => r.status == RequestState.pending)
                .toList()
              ..sort((a, b) {
                final af = a.offerFare ?? -1;
                final bf = b.offerFare ?? -1;
                if (af != bf) return bf.compareTo(af);
                return a.createdAt.compareTo(b.createdAt);
              });
            final accepted = items
                .where((r) => r.status == RequestState.accepted)
                .toList();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ...pending.map((r) => OfferCard(request: r)),
                if (accepted.isNotEmpty) ...[
                  if (pending.isNotEmpty)
                    const SizedBox(height: HaiderSpacing.s12),
                  Text(
                    'Accepted — chat is open',
                    style: HaiderText.label.copyWith(color: p.inkMuted),
                  ),
                  const SizedBox(height: HaiderSpacing.s8),
                  ...accepted.map((r) => _AcceptedRow(request: r)),
                ],
              ],
            );
          },
        ),
        const SizedBox(height: HaiderSpacing.s24),
        const Text('Sent', style: HaiderText.section),
        const SizedBox(height: HaiderSpacing.s8),
        sent.when(
          skipLoadingOnReload: true,
          skipLoadingOnRefresh: true,
          loading: () => const HaiderSkeleton.card(),
          error: (_, __) => const Text('Could not load requests.'),
          data: (list) {
            final items = _items(list);
            if (items.isEmpty) {
              return Text(
                history ? 'No past sent requests.' : 'No sent requests yet.',
                style: muted,
              );
            }
            if (history) {
              return Column(
                children: items
                    .map(
                      (r) => _HistoryRequestTile(request: r, incoming: false),
                    )
                    .toList(),
              );
            }
            return Column(
              children: items.map((r) => _SentRow(request: r)).toList(),
            );
          },
        ),
      ],
    );
  }
}

/// One old request in history: what happened to it, the ride, and the
/// fare/offer that were on the table.
class _HistoryRequestTile extends ConsumerWidget {
  const _HistoryRequestTile({required this.request, required this.incoming});

  final RideRequest request;
  final bool incoming;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(rideRepoProvider);
    return FutureBuilder<List<dynamic>>(
      future: Future.wait([
        repo.getStatus(request.rideStatusId),
        if (incoming) repo.getUser(request.requesterId),
      ]),
      builder: (context, snap) {
        final status = snap.data?[0] as RideStatus?;
        final other = incoming ? (snap.data?[1] as AppUser?) : null;
        if (status == null || (incoming && other == null)) {
          return const SizedBox.shrink();
        }
        final kind = switch (request.status) {
          RequestState.accepted => HaiderStatusKind.success,
          RequestState.declined => HaiderStatusKind.danger,
          RequestState.cancelled => HaiderStatusKind.neutral,
          RequestState.expired => HaiderStatusKind.warning,
          RequestState.pending => HaiderStatusKind.info,
        };
        final posterFare = status.askedFare ?? status.estimatedFare;
        return Card(
          child: ListTile(
            leading: Icon(
              incoming ? CupertinoIcons.person_fill : CupertinoIcons.car_fill,
              color: context.haider.primary,
            ),
            title: Text(
              incoming
                  ? other!.name
                  : '${status.originText} to ${status.destinationText}',
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (incoming)
                  Text('${status.originText} to ${status.destinationText}'),
                Text(formatDeparture(status.departureTime)),
                if (posterFare != null)
                  Text('Fare: Rs ${posterFare.toStringAsFixed(0)}'),
                if (request.offerFare != null)
                  Text('Offer: Rs ${request.offerFare!.toStringAsFixed(0)}'),
                if (request.cancelReason != null &&
                    request.cancelReason!.isNotEmpty)
                  Text('Reason: ${request.cancelReason}'),
                if (status.effectiveStateAt(DateTime.now()).isHistory)
                  _ReviewAction(
                    rideId: status.id,
                    toUserId: incoming ? request.requesterId : status.userId,
                  ),
              ],
            ),
            trailing: HaiderBadge(label: request.status.label, kind: kind),
            onTap: request.status == RequestState.accepted
                ? () => Navigator.pushNamed(
                    context,
                    '/chat',
                    arguments: status.id,
                  )
                : null,
          ),
        );
      },
    );
  }
}


class _SentRow extends ConsumerWidget {
  const _SentRow({required this.request});

  final RideRequest request;

  Future<void> _cancel(
    BuildContext context,
    WidgetRef ref,
    RideStatus status,
  ) async {
    final leaving = request.status == RequestState.accepted;
    final late = leaving &&
        status.departureTime.difference(DateTime.now()) <
            const Duration(hours: 3);
    final fare = request.offerFare ?? status.askedFare ?? status.estimatedFare;
    final penalty = late && fare != null ? fare * 0.2 : null;

    String? reason;
    var payPenalty = false;

    if (late) {
      // Inside 3 hours: pay the fee, or leave with a visible mark.
      final choice = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Departure is close'),
          content: Text(
            'This ride leaves in less than 3 hours. If you leave now, your '
            'profile is marked as a last-minute opt-out and drivers can see it.'
            '${penalty == null ? '' : '\n\nOr pay Rs ${penalty.toStringAsFixed(0)} (20%) to leave cleanly.'}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, 'stay'),
              child: const Text('Stay on the ride'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, 'leave'),
              child: const Text('Leave anyway'),
            ),
            if (penalty != null)
              TextButton(
                onPressed: () => Navigator.pop(context, 'pay'),
                child: Text('Pay Rs ${penalty.toStringAsFixed(0)} & leave'),
              ),
          ],
        ),
      );
      if (choice == null || choice == 'stay') return;
      payPenalty = choice == 'pay';
      reason =
          payPenalty ? 'Left late - fee paid' : 'Left the ride at the last moment';
    } else {
      reason = await showDialog<String>(
        context: context,
        builder: (context) => SimpleDialog(
          title: Text(leaving ? 'Leave this ride?' : 'Cancel this request?'),
          children: [
            for (final reason in const [
              'Plans changed',
              'Found another ride',
              'Departure time no longer works',
              'Other',
            ])
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, reason),
                child: Text(reason),
              ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context),
              child: Text(leaving ? 'Stay on the ride' : 'Keep request'),
            ),
          ],
        ),
      );
      if (reason == null || reason == 'Keep request' || reason == 'Stay on the ride') {
        return;
      }
    }
    try {
      await ref.read(rideRepoProvider).cancelRequest(
            requestId: request.id,
            reason: reason,
            payPenalty: payPenalty,
          );
      bumpRefresh(ref);
      if (context.mounted) {
        HaiderToast.show(
          context,
          leaving
              ? payPenalty
                  ? 'Left the ride - the fee was paid to the driver'
                  : late
                      ? 'Left the ride - marked as a last-minute opt-out'
                      : 'You left the ride - the seat is free again'
              : 'Request cancelled',
          kind: HaiderStatusKind.info,
        );
      }
    } catch (e) {
      if (context.mounted) {
        HaiderToast.show(
          context,
          e.toString().replaceFirst('StateError: ', '').replaceFirst('ApiException: ', ''),
          kind: HaiderStatusKind.danger,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(rideRepoProvider);
    return FutureBuilder<RideStatus?>(
      future: repo.getStatus(request.rideStatusId),
      builder: (context, snap) {
        final status = snap.data;
        if (status == null) return const SizedBox.shrink();
        final kind = switch (request.status) {
          RequestState.accepted => HaiderStatusKind.success,
          RequestState.declined => HaiderStatusKind.danger,
          RequestState.cancelled => HaiderStatusKind.neutral,
          RequestState.expired => HaiderStatusKind.warning,
          RequestState.pending => HaiderStatusKind.info,
        };
        return Card(
          child: ListTile(
            leading: Icon(
              CupertinoIcons.car_fill,
              color: context.haider.primary,
            ),
            title: Text('${status.originText} to ${status.destinationText}'),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(formatDeparture(status.departureTime)),
                if (status.askedFare != null || status.estimatedFare != null)
                  Text(
                    'Fare: Rs ${(status.askedFare ?? status.estimatedFare)!.toStringAsFixed(0)}',
                  ),
                if (request.offerFare != null)
                  Text(
                    'Your offer: Rs ${request.offerFare!.toStringAsFixed(0)}',
                  ),
                if (request.status == RequestState.pending &&
                    request.expiresAt != null)
                  RequestCountdown(expiresAt: request.expiresAt!),
                if (request.status == RequestState.cancelled &&
                    request.cancelReason != null)
                  Text(
                    'Reason: ${request.cancelReason}',
                    style: HaiderText.small.copyWith(
                      color: context.haider.inkMuted,
                    ),
                  ),
                if (request.status == RequestState.declined &&
                    request.cancelReason != null)
                  Text(
                    request.cancelReason == 'Ride already filled'
                        ? 'The ride was filled before your offer was accepted.'
                        : request.cancelReason!,
                    style: HaiderText.small.copyWith(
                      color: context.haider.inkMuted,
                    ),
                  ),
              ],
            ),
            trailing: request.status == RequestState.pending
                ? TextButton(
                    onPressed: () => _cancel(context, ref, status),
                    child: const Text('Cancel'),
                  )
                : request.status == RequestState.accepted
                    ? TextButton(
                        onPressed: () => _cancel(context, ref, status),
                        child: const Text('Leave'),
                      )
                    : HaiderBadge(label: request.status.label, kind: kind),
            onTap: request.status == RequestState.accepted
                ? () => Navigator.pushNamed(
                    context,
                    '/chat',
                    arguments: status.id,
                  )
                : null,
          ),
        );
      },
    );
  }
}


/// Poster-side shortcut into the chat for accepted companions. Without
/// this the poster has no way to open the conversation after accepting.
/// Rate & review for one ride, hidden once this account has reviewed it -
/// the server refuses a second review of the same ride anyway.
class _ReviewAction extends ConsumerStatefulWidget {
  const _ReviewAction({required this.rideId, required this.toUserId});

  final String rideId;
  final String toUserId;

  @override
  ConsumerState<_ReviewAction> createState() => _ReviewActionState();
}

class _ReviewActionState extends ConsumerState<_ReviewAction> {
  bool _done = false;

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(authProvider);
    if (me == null || _done) return const SizedBox.shrink();
    return FutureBuilder<List<Review>>(
      future: ref.watch(rideRepoProvider).reviewsForUser(widget.toUserId),
      builder: (context, snap) {
        final reviews = snap.data;
        if (reviews == null) return const SizedBox.shrink();
        final already = reviews.any(
          (r) =>
              r.rideStatusId == widget.rideId && r.fromUserId == me.id,
        );
        if (already) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(left: HaiderSpacing.s16),
          child: TextButton(
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              alignment: Alignment.centerLeft,
            ),
            onPressed: () async {
              final result = await Navigator.pushNamed(
                context,
                '/rate',
                arguments: (widget.rideId, widget.toUserId),
              );
              if (result == true && mounted) setState(() => _done = true);
            },
            child: const Text('Rate & review'),
          ),
        );
      },
    );
  }
}

/// Pending requests for one ride, right on the trip screen: a driver can
/// see several people asking and accept only who they want.
class _PendingRequests extends ConsumerWidget {
  const _PendingRequests({required this.statusId});

  final String statusId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final incoming = ref.watch(incomingRequestsProvider);
    return incoming.when(
      skipLoadingOnReload: true,
      skipLoadingOnRefresh: true,
      loading: () => const SizedBox.shrink(),
      error: (_, __) => const SizedBox.shrink(),
      data: (list) {
        final pending = list
            .where(
              (r) =>
                  r.rideStatusId == statusId &&
                  r.status == RequestState.pending,
            )
            .toList();
        if (pending.isEmpty) return const SizedBox.shrink();
        // Highest offer first: the driver's decision is one glance, like
        // an inDrive bid list, instead of scrolling in arrival order.
        pending.sort((a, b) {
          final af = a.offerFare ?? -1;
          final bf = b.offerFare ?? -1;
          if (af != bf) return bf.compareTo(af);
          return a.createdAt.compareTo(b.createdAt);
        });
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: HaiderSpacing.s24),
            Text(
              'Offers (${pending.length})',
              style: HaiderText.section,
            ),
            const SizedBox(height: HaiderSpacing.s4),
            Text(
              'Highest offer first. Accept the one you want - the seat is '
              'held for them and a chat opens.',
              style: HaiderText.small.copyWith(color: context.haider.inkMuted),
            ),
            const SizedBox(height: HaiderSpacing.s8),
            ...pending.asMap().entries.map(
                  (entry) => OfferCard(
                    request: entry.value,
                    topOffer: entry.key == 0 && pending.length > 1,
                  ),
                ),
          ],
        );
      },
    );
  }
}

class _AcceptedCompanions extends ConsumerWidget {
  const _AcceptedCompanions({required this.statusId});

  final String statusId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final incoming = ref.watch(incomingRequestsProvider);
    return incoming.when(
      skipLoadingOnReload: true,
      skipLoadingOnRefresh: true,
      loading: () => const SizedBox.shrink(),
      error: (_, __) => const SizedBox.shrink(),
      data: (list) {
        final accepted = list
            .where(
              (r) =>
                  r.rideStatusId == statusId &&
                  r.status == RequestState.accepted,
            )
            .toList();
        if (accepted.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: HaiderSpacing.s24),
            const Text('Accepted companions', style: HaiderText.section),
            const SizedBox(height: HaiderSpacing.s8),
            ...accepted.map((r) => _AcceptedRow(request: r)),
          ],
        );
      },
    );
  }
}

/// One accepted request: opens the 1:1 chat for that trip.
class _AcceptedRow extends ConsumerWidget {
  const _AcceptedRow({required this.request});

  final RideRequest request;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(rideRepoProvider);
    return FutureBuilder<List<dynamic>>(
      future: Future.wait([
        repo.getUser(request.requesterId),
        repo.getStatus(request.rideStatusId),
      ]),
      builder: (context, snap) {
        final user = snap.data?[0] as AppUser?;
        final status = snap.data?[1] as RideStatus?;
        if (user == null || status == null) return const SizedBox.shrink();
        final fare = status.askedFare ?? status.estimatedFare;
        final subtitle = [
          request.requestType == RequestType.package
              ? 'Package accepted'
              : 'Companion accepted',
          if (request.seats > 1) '${request.seats} seats',
          if (fare != null) 'Fare Rs ${fare.toStringAsFixed(0)}',
          if (request.offerFare != null)
            'Offer Rs ${request.offerFare!.toStringAsFixed(0)}',
          'open chat',
        ].join(' · ');
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            HaiderListRow(
              title: user.name,
              subtitle: subtitle,
              icon: CupertinoIcons.bubble_left_fill,
              trailing: const Icon(CupertinoIcons.chevron_right),
              onTap: () => Navigator.pushNamed(
                context,
                '/chat',
                arguments: request.rideStatusId,
              ),
            ),
            if (status.effectiveStateAt(DateTime.now()).isHistory)
              _ReviewAction(
                rideId: status.id,
                toUserId: request.requesterId,
              )
            else
              Padding(
                padding: const EdgeInsets.only(left: HaiderSpacing.s16),
                child: TextButton(
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    alignment: Alignment.centerLeft,
                  ),
                  onPressed: () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: Text('Remove ${user.name}?'),
                        content: const Text(
                          'The seat is freed and the ride reopens for other '
                          'requests.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(context, false),
                            child: const Text('Keep'),
                          ),
                          TextButton(
                            onPressed: () => Navigator.pop(context, true),
                            child: const Text('Remove'),
                          ),
                        ],
                      ),
                    );
                    if (ok != true || !context.mounted) return;
                    try {
                      await ref
                          .read(rideRepoProvider)
                          .removeCompanion(request.id);
                      bumpRefresh(ref);
                      if (context.mounted) {
                        HaiderToast.show(
                          context,
                          'Companion removed - the seat is free again.',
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
                  child: const Text('Remove from ride'),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// iOS-style seat stepper: a grouped row with round − / + controls, bounded
/// by the seats actually left on the ride.
class _SeatStepper extends StatelessWidget {
  const _SeatStepper({
    required this.seats,
    required this.max,
    required this.onChanged,
  });

  final int seats;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: HaiderSpacing.s16,
        vertical: HaiderSpacing.s12,
      ),
      decoration: BoxDecoration(
        color: p.primarySoft,
        borderRadius: BorderRadius.circular(HaiderRadius.r12),
        border: Border.all(color: p.border),
      ),
      child: Row(
        children: [
          Icon(CupertinoIcons.person_fill, size: 20, color: p.primary),
          const SizedBox(width: HaiderSpacing.s8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Seats',
                  style: HaiderText.body.copyWith(fontWeight: FontWeight.w600),
                ),
                Text(
                  '$max seat${max == 1 ? '' : 's'} available',
                  style: HaiderText.small.copyWith(color: p.inkMuted),
                ),
              ],
            ),
          ),
          _StepperButton(
            icon: CupertinoIcons.minus,
            onTap: seats > 1 ? () => onChanged(seats - 1) : null,
          ),
          SizedBox(
            width: 34,
            child: Center(child: Text('$seats', style: HaiderText.title)),
          ),
          _StepperButton(
            icon: CupertinoIcons.plus,
            onTap: seats < max ? () => onChanged(seats + 1) : null,
          ),
        ],
      ),
    );
  }
}

class _StepperButton extends StatelessWidget {
  const _StepperButton({required this.icon, this.onTap});

  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    final enabled = onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: enabled ? p.primary : p.border,
          ),
          child: Icon(icon, size: 18, color: enabled ? Colors.white : p.inkMuted),
        ),
      ),
    );
  }
}

/// "2 seats × Rs 300 = Rs 600 total", live as the offer or seat count changes.
class _OfferTotal extends StatelessWidget {
  const _OfferTotal({required this.controller, required this.seats});

  final TextEditingController controller;
  final int seats;

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final total = double.tryParse(value.text.trim());
        if (total == null) return const SizedBox.shrink();
        final perSeat = seats > 0 ? total / seats : total;
        return Padding(
          padding: const EdgeInsets.only(top: HaiderSpacing.s8),
          child: Row(
            children: [
              Icon(CupertinoIcons.creditcard, size: 16, color: p.inkMuted),
              const SizedBox(width: HaiderSpacing.s4),
              Expanded(
                child: Text(
                  seats > 1
                      ? '$seats seats · Rs ${perSeat.toStringAsFixed(0)} each · '
                          'Rs ${total.toStringAsFixed(0)} total'
                      : 'Rs ${total.toStringAsFixed(0)} total',
                  style: HaiderText.small.copyWith(color: p.ink),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
