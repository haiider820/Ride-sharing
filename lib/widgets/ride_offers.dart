import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:haider_ui/haider_ui.dart';

import '../models/models.dart';
import '../providers.dart';
import '../widgets/common.dart';
import 'pill.dart';

/// One incoming offer on a ride, sorted by the caller. This lives on its
/// own so the offers/bid list can grow (ranking, counter-offers) without
/// adding more weight to the already-large ride screen.
class OfferCard extends ConsumerWidget {
  const OfferCard({super.key, required this.request, this.topOffer = false});

  final RideRequest request;
  final bool topOffer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(rideRepoProvider);
    final me = ref.watch(authProvider)!;
    final isFavorite =
        ref.watch(favoritesProvider).valueOrNull?.any(
              (u) => u.id == request.requesterId,
            ) ??
            false;
    return FutureBuilder<List<dynamic>>(
      future: Future.wait([
        repo.getUser(request.requesterId),
        repo.getStatus(request.rideStatusId),
      ]),
      builder: (context, snap) {
        final requester = snap.data?[0] as AppUser?;
        final status = snap.data?[1] as RideStatus?;
        if (requester == null || status == null) {
          return const SizedBox.shrink();
        }
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(HaiderSpacing.s16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    UserAvatar(user: requester),
                    const SizedBox(width: HaiderSpacing.s12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            requester.name,
                            style: HaiderText.body.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            '${status.originText} to ${status.destinationText} · ${formatDeparture(status.departureTime)}',
                            style: HaiderText.small.copyWith(
                              color: context.haider.inkMuted,
                            ),
                          ),
                          if (requester.ratingCount > 0)
                            Text(
                              '${requester.rating.toStringAsFixed(1)} · ${requester.tripCount} trips',
                              style: HaiderText.small.copyWith(
                                color: context.haider.inkMuted,
                              ),
                            ),
                          if (requester.lateCancels > 0)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: HaiderBadge(
                                label:
                                    'Left last-minute ×${requester.lateCancels}',
                                kind: HaiderStatusKind.warning,
                                icon: CupertinoIcons.clock,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (requester.isVerified)
                      Icon(
                        CupertinoIcons.checkmark_seal_fill,
                        size: 20,
                        color: context.haider.primary,
                      ),
                  ],
                ),
                if (request.message.isNotEmpty) ...[
                  const SizedBox(height: HaiderSpacing.s8),
                  Text('"${request.message}"', style: HaiderText.small),
                ],
                const SizedBox(height: HaiderSpacing.s8),
                Wrap(
                  spacing: HaiderSpacing.s8,
                  runSpacing: HaiderSpacing.s4,
                  children: [
                    if (topOffer)
                      const HaiderBadge(
                        label: 'Top offer',
                        kind: HaiderStatusKind.success,
                        icon: CupertinoIcons.rosette,
                      ),
                    HaiderBadge(
                      label: request.requestType == RequestType.package
                          ? 'Package request'
                          : 'Companion request',
                      kind: request.requestType == RequestType.package
                          ? HaiderStatusKind.warning
                          : HaiderStatusKind.info,
                      icon: request.requestType == RequestType.package
                          ? CupertinoIcons.cube_box
                          : CupertinoIcons.person_fill,
                    ),
                    if (request.seats > 1)
                      HaiderBadge(
                        label: '${request.seats} seats',
                        kind: HaiderStatusKind.info,
                        icon: CupertinoIcons.person_fill,
                      ),
                    if (isFavorite)
                      const HaiderBadge(
                        label: 'Favourite',
                        kind: HaiderStatusKind.warning,
                        icon: CupertinoIcons.star_fill,
                      ),
                  ],
                ),
                if (request.expiresAt != null) ...[
                  const SizedBox(height: HaiderSpacing.s4),
                  RequestCountdown(expiresAt: request.expiresAt!),
                ],
                if (request.requestType == RequestType.package) ...[
                  const SizedBox(height: HaiderSpacing.s8),
                  Text(
                    '${request.packageDescription ?? ''} · '
                    '${request.packageSize?.label ?? ''} · '
                    '${request.packageWeightKg?.toStringAsFixed(0) ?? ''} kg',
                    style: HaiderText.small.copyWith(
                      color: context.haider.inkMuted,
                    ),
                  ),
                  if (request.dropOffContact != null &&
                      request.dropOffContact!.isNotEmpty)
                    Text(
                      'Drop-off contact: ${request.dropOffContact}',
                      style: HaiderText.small.copyWith(
                        color: context.haider.inkMuted,
                      ),
                    ),
                ],
                if (status.askedFare != null ||
                    status.estimatedFare != null ||
                    request.offerFare != null) ...[
                  const SizedBox(height: HaiderSpacing.s8),
                  Wrap(
                    spacing: HaiderSpacing.s8,
                    runSpacing: HaiderSpacing.s4,
                    children: [
                      if (status.askedFare != null)
                        HaiderBadge(
                          label:
                              'Fare Rs ${status.askedFare!.toStringAsFixed(0)}',
                          kind: HaiderStatusKind.neutral,
                          icon: CupertinoIcons.creditcard,
                        )
                      else if (status.estimatedFare != null)
                        HaiderBadge(
                          label:
                              'Est. Rs ${status.estimatedFare!.toStringAsFixed(0)}',
                          kind: HaiderStatusKind.neutral,
                          icon: CupertinoIcons.creditcard,
                        ),
                      if (request.offerFare != null)
                        HaiderBadge(
                          label:
                              'Offer Rs ${request.offerFare!.toStringAsFixed(0)}',
                          kind: HaiderStatusKind.info,
                          icon: CupertinoIcons.tag_fill,
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: HaiderSpacing.s12),
                Row(
                  children: [
                    Expanded(
                      child: Pill(
                        label: 'Accept',
                        onPressed: () async {
                          await repo.respondToRequest(
                            requestId: request.id,
                            posterId: me.id,
                            accept: true,
                          );
                          bumpRefresh(ref);
                          ref.invalidate(feedProvider);
                        },
                      ),
                    ),
                    const SizedBox(width: HaiderSpacing.s8),
                    Expanded(
                      child: Pill.secondary(
                        label: 'Decline',
                        onPressed: () async {
                          await repo.respondToRequest(
                            requestId: request.id,
                            posterId: me.id,
                            accept: false,
                          );
                          bumpRefresh(ref);
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// What the driver picked in [showOfferPrompt].
enum OfferPromptAction { accept, decline, viewOffers, dismissed }

/// Pre-send review of a booking: what is being booked, for how many seats,
/// and what it costs. Returns true when the companion confirms.
Future<bool?> showBookingSummary(
  BuildContext context, {
  required RideStatus status,
  required int seats,
  required double? totalOffer,
  required RequestType requestType,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (context) {
      final p = context.haider;
      final muted = HaiderText.small.copyWith(color: p.inkMuted);
      final isPackage = requestType == RequestType.package;
      final total = totalOffer;
      final perSeat = total != null && seats > 0 ? total / seats : null;
      return Padding(
        padding: EdgeInsets.fromLTRB(
          HaiderSpacing.s16,
          0,
          HaiderSpacing.s16,
          HaiderSpacing.s16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Review your booking', style: HaiderText.title),
            const SizedBox(height: HaiderSpacing.s4),
            Text('Nothing is sent until you confirm.', style: muted),
            const SizedBox(height: HaiderSpacing.s16),
            _SummaryRow(
              icon: CupertinoIcons.arrow_branch,
              title: '${status.originText} → ${status.destinationText}',
              subtitle: status.isRoundTrip
                  ? 'Round trip · ${formatDeparture(status.departureTime)}'
                      '${status.returnTime == null ? '' : ' · returns ${formatDeparture(status.returnTime!)}'}'
                  : formatDeparture(status.departureTime),
            ),
            _SummaryRow(
              icon: isPackage ? CupertinoIcons.cube_box : CupertinoIcons.person_fill,
              title: isPackage ? 'Package' : '$seats seat${seats == 1 ? '' : 's'}',
              subtitle: isPackage
                  ? 'One package, carried in the boot'
                  : 'Driver has ${status.spotsLeft} seat${status.spotsLeft == 1 ? '' : 's'} left',
            ),
            _SummaryRow(
              icon: CupertinoIcons.creditcard,
              title: total == null
                  ? 'No offer - the poster\'s fare applies'
                  : 'Rs ${total.toStringAsFixed(0)} total',
              subtitle: perSeat == null
                  ? 'The agreed fare is settled after the trip'
                  : 'Rs ${perSeat.toStringAsFixed(0)} per seat'
                      '${seats > 1 ? ' · $seats seats' : ''}',
            ),
            const SizedBox(height: HaiderSpacing.s16),
            Pill(
              label: isPackage ? 'Confirm package request' : 'Confirm booking',
              icon: CupertinoIcons.checkmark_circle_fill,
              onPressed: () => Navigator.pop(context, true),
            ),
            const SizedBox(height: HaiderSpacing.s8),
            Pill.secondary(
              label: 'Back',
              onPressed: () => Navigator.pop(context, false),
            ),
          ],
        ),
      );
    },
  );
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: HaiderSpacing.s8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: p.primarySoft,
              borderRadius: BorderRadius.circular(HaiderRadius.r12),
            ),
            child: Icon(icon, size: 18, color: p.primary),
          ),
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
        ],
      ),
    );
  }
}

/// The inDrive-style offer popup: a companion just bid on one of my rides.
/// Returns the driver's choice, or null when the dialog is dismissed.
Future<OfferPromptAction?> showOfferPrompt(
  BuildContext context, {
  required RideRequest request,
  required RideStatus? status,
  required AppUser requester,
}) {
  final p = context.haider;
  final muted = HaiderText.small.copyWith(color: p.inkMuted);
  return showDialog<OfferPromptAction>(
    context: context,
    builder: (context) => Dialog(
      insetPadding: const EdgeInsets.all(HaiderSpacing.s16),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(HaiderSpacing.s16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(CupertinoIcons.tag_fill, color: p.primary),
                const SizedBox(width: HaiderSpacing.s8),
                Expanded(
                  child: Text('New ride offer', style: HaiderText.section),
                ),
                TextButton(
                  onPressed: () =>
                      Navigator.pop(context, OfferPromptAction.dismissed),
                  child: const Text('Later'),
                ),
              ],
            ),
            Row(
              children: [
                UserAvatar(user: requester),
                const SizedBox(width: HaiderSpacing.s12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              requester.name,
                              style: HaiderText.body.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (requester.isVerified) ...[
                            const SizedBox(width: HaiderSpacing.s4),
                            Icon(
                              CupertinoIcons.checkmark_seal_fill,
                              size: 18,
                              color: p.primary,
                            ),
                          ],
                        ],
                      ),
                      if (requester.ratingCount > 0)
                        Text(
                          '${requester.rating.toStringAsFixed(1)} · ${requester.tripCount} trips',
                          style: muted,
                        ),
                    ],
                  ),
                ),
              ],
            ),
            if (status != null) ...[
              const SizedBox(height: HaiderSpacing.s8),
              Text(
                '${status.originText} → ${status.destinationText}',
                style: HaiderText.small,
              ),
              Text(formatDeparture(status.departureTime), style: muted),
            ],
            const SizedBox(height: HaiderSpacing.s12),
            Wrap(
              spacing: HaiderSpacing.s8,
              runSpacing: HaiderSpacing.s4,
              children: [
                HaiderBadge(
                  label: request.offerFare != null
                      ? 'Offer Rs ${request.offerFare!.toStringAsFixed(0)}'
                      : 'No fare offered',
                  kind: HaiderStatusKind.info,
                  icon: CupertinoIcons.tag_fill,
                ),
                if (status?.askedFare != null)
                  HaiderBadge(
                    label: 'Asking Rs ${status!.askedFare!.toStringAsFixed(0)}',
                    kind: HaiderStatusKind.neutral,
                    icon: CupertinoIcons.creditcard,
                  )
                else if (status?.estimatedFare != null)
                  HaiderBadge(
                    label:
                        'Est. Rs ${status!.estimatedFare!.toStringAsFixed(0)}',
                    kind: HaiderStatusKind.neutral,
                    icon: CupertinoIcons.creditcard,
                  ),
                HaiderBadge(
                  label: request.requestType == RequestType.package
                      ? 'Package'
                      : 'Companion',
                  kind: request.requestType == RequestType.package
                      ? HaiderStatusKind.warning
                      : HaiderStatusKind.info,
                  icon: request.requestType == RequestType.package
                      ? CupertinoIcons.cube_box
                      : CupertinoIcons.person_fill,
                ),
                if (request.seats > 1)
                  HaiderBadge(
                    label: '${request.seats} seats',
                    kind: HaiderStatusKind.info,
                    icon: CupertinoIcons.person_fill,
                  ),
                if (requester.lateCancels > 0)
                  HaiderBadge(
                    label: 'Left last-minute ×${requester.lateCancels}',
                    kind: HaiderStatusKind.warning,
                    icon: CupertinoIcons.clock,
                  ),
              ],
            ),
            if (request.message.isNotEmpty) ...[
              const SizedBox(height: HaiderSpacing.s8),
              Text('"${request.message}"', style: HaiderText.small),
            ],
            if (request.requestType == RequestType.package) ...[
              const SizedBox(height: HaiderSpacing.s8),
              Text(
                '${request.packageDescription ?? ''} · '
                '${request.packageSize?.label ?? ''} · '
                '${request.packageWeightKg?.toStringAsFixed(0) ?? ''} kg',
                style: muted,
              ),
            ],
            if (request.expiresAt != null) ...[
              const SizedBox(height: HaiderSpacing.s8),
              RequestCountdown(expiresAt: request.expiresAt!),
            ],
            const SizedBox(height: HaiderSpacing.s16),
            Row(
              children: [
                Expanded(
                  child: Pill.secondary(
                    label: 'Decline',
                    onPressed: () =>
                        Navigator.pop(context, OfferPromptAction.decline),
                  ),
                ),
                const SizedBox(width: HaiderSpacing.s8),
                Expanded(
                  child: Pill(
                    label: 'Accept',
                    onPressed: () =>
                        Navigator.pop(context, OfferPromptAction.accept),
                  ),
                ),
              ],
            ),
            Center(
              child: TextButton(
                onPressed: () =>
                    Navigator.pop(context, OfferPromptAction.viewOffers),
                child: const Text('View all offers'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// The companion's choice after a decline: resend with this fare (null = no
/// fare), or nothing when the prompt was dismissed.
class OfferResend {
  const OfferResend(this.fare);

  final double? fare;
}

/// Shown to the companion when the poster declines (or their offer expires):
/// the driver's fare, their last offer, and an editable fare to send again.
Future<OfferResend?> showDeclinedOfferPrompt(
  BuildContext context, {
  required RideRequest request,
  required RideStatus? status,
}) {
  return showDialog<OfferResend>(
    context: context,
    builder: (context) =>
        _DeclineResendDialog(request: request, status: status),
  );
}

class _DeclineResendDialog extends StatefulWidget {
  const _DeclineResendDialog({required this.request, required this.status});

  final RideRequest request;
  final RideStatus? status;

  @override
  State<_DeclineResendDialog> createState() => _DeclineResendDialogState();
}

class _DeclineResendDialogState extends State<_DeclineResendDialog> {
  late final TextEditingController _fare;

  @override
  void initState() {
    super.initState();
    final initial = widget.request.offerFare ??
        widget.status?.askedFare ??
        widget.status?.estimatedFare;
    _fare = TextEditingController(
      text: initial == null ? '' : initial.toStringAsFixed(0),
    );
  }

  @override
  void dispose() {
    _fare.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    final muted = HaiderText.small.copyWith(color: p.inkMuted);
    final request = widget.request;
    final status = widget.status;
    final driverFare = status?.askedFare ?? status?.estimatedFare;
    // Full, departed or cancelled: there is nothing to send again.
    final open = status != null &&
        !status.isFull &&
        (status.state == RideStatusState.active ||
            status.state == RideStatusState.matched);

    return Dialog(
      insetPadding: const EdgeInsets.all(HaiderSpacing.s16),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(HaiderSpacing.s16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(CupertinoIcons.info_circle, color: p.accent),
                const SizedBox(width: HaiderSpacing.s8),
                Expanded(
                  child: Text('Offer declined', style: HaiderText.section),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Not now'),
                ),
              ],
            ),
            Text(
              request.cancelReason != null &&
                      request.cancelReason!.isNotEmpty
                  ? request.cancelReason!
                  : 'The poster declined your request.',
              style: muted,
            ),
            if (status != null) ...[
              const SizedBox(height: HaiderSpacing.s8),
              Text(
                '${status.originText} → ${status.destinationText}',
                style: HaiderText.small,
              ),
              Text(formatDeparture(status.departureTime), style: muted),
            ],
            const SizedBox(height: HaiderSpacing.s12),
            Wrap(
              spacing: HaiderSpacing.s8,
              runSpacing: HaiderSpacing.s4,
              children: [
                if (driverFare != null)
                  HaiderBadge(
                    label: 'Driver fare Rs ${driverFare.toStringAsFixed(0)}',
                    kind: HaiderStatusKind.neutral,
                    icon: CupertinoIcons.creditcard,
                  ),
                if (request.offerFare != null)
                  HaiderBadge(
                    label:
                        'Your offer Rs ${request.offerFare!.toStringAsFixed(0)}',
                    kind: HaiderStatusKind.info,
                    icon: CupertinoIcons.tag_fill,
                  ),
              ],
            ),
            if (open) ...[
              const SizedBox(height: HaiderSpacing.s16),
              HaiderTextField(
                label: 'Your new offer (Rs)',
                hint: driverFare != null
                    ? 'Driver asked Rs ${driverFare.toStringAsFixed(0)}'
                    : 'e.g. 1200',
                controller: _fare,
                keyboardType: TextInputType.number,
                helper: 'Adjust the fare, then send the request again.',
              ),
              const SizedBox(height: HaiderSpacing.s16),
              Pill(
                label: 'Send request again',
                icon: CupertinoIcons.paperplane_fill,
                onPressed: () => Navigator.pop(
                  context,
                  OfferResend(double.tryParse(_fare.text.trim())),
                ),
              ),
            ] else ...[
              const SizedBox(height: HaiderSpacing.s12),
              Text('This ride is no longer open.', style: muted),
              const SizedBox(height: HaiderSpacing.s8),
              Pill.secondary(
                label: 'OK',
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Live countdown for a smart request. Pending requests auto-expire on the
/// server, so this reads the server-provided deadline instead of counting
/// from when the screen opened.
class RequestCountdown extends StatefulWidget {
  const RequestCountdown({super.key, required this.expiresAt});

  final DateTime expiresAt;

  @override
  State<RequestCountdown> createState() => _RequestCountdownState();
}

class _RequestCountdownState extends State<RequestCountdown> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.expiresAt.difference(DateTime.now());
    final expired = left.isNegative;
    final text = expired
        ? 'Expired'
        : 'Expires in ${left.inHours.toString().padLeft(2, '0')}:'
              '${(left.inMinutes % 60).toString().padLeft(2, '0')}:'
              '${(left.inSeconds % 60).toString().padLeft(2, '0')}';
    return Text(
      text,
      style: HaiderText.small.copyWith(
        color: expired
            ? HaiderStatus.of(HaiderStatusKind.danger, context.haider)
            : context.haider.inkMuted,
      ),
    );
  }
}
