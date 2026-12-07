import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:haider_ui/haider_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../models/models.dart';
import '../providers.dart';
import '../widgets/common.dart';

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
  RequestType _requestType = RequestType.companion;
  PackageSize _pkgSize = PackageSize.m;
  bool _contentsDeclared = false;
  String? _error;
  bool _sending = false;
  bool _sent = false;

  @override
  void dispose() {
    _message.dispose();
    _pkgDesc.dispose();
    _pkgWeight.dispose();
    _dropOffContact.dispose();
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
      // valuables, no illegal/prohibited items (SECURITY.md).
      if (_requestType == RequestType.package && !_contentsDeclared) {
        throw StateError(
            'Confirm the package declaration before requesting.');
      }
      await ref.read(rideRepoProvider).requestToJoin(
            rideStatusId: status.id,
            requesterId: me.id,
            message: _message.text,
            requestType: _requestType,
            packageDescription:
                _requestType == RequestType.package ? _pkgDesc.text : null,
            packageSize:
                _requestType == RequestType.package ? _pkgSize : null,
            packageWeightKg: _requestType == RequestType.package
                ? double.tryParse(_pkgWeight.text.trim())
                : null,
            dropOffContact: _requestType == RequestType.package &&
                    _dropOffContact.text.trim().isNotEmpty
                ? _dropOffContact.text
                : null,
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

  void _shareTrip(RideStatus status, AppUser poster) {
    // Share trip details with a trusted contact: destination + time +
    // poster name only. No live location, no tracking, no phone.
    Share.share(
      'I am travelling with ${poster.name} from ${status.originText} '
      'to ${status.destinationText} on ${formatDeparture(status.departureTime)}. '
      'Shared from CO-Ride.',
      subject: 'My CO-Ride trip',
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = ref.watch(rideRepoProvider);
    final me = ref.watch(authProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Trip status')),
      body: FutureBuilder<RideStatus?>(
        future: repo.getStatus(widget.statusId),
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Padding(
              padding: EdgeInsets.all(HaiderSpacing.s16),
              child: HaiderSkeleton.card(),
            );
          }
          final status = snap.data;
          if (status == null) {
            return HaiderErrorState(
              message: 'This status no longer exists.',
              onRetry: () => Navigator.pop(context),
            );
          }
          final effective = status.effectiveStateAt(DateTime.now());
          final isMine = me?.id == status.userId;
          return FutureBuilder<AppUser?>(
            future: repo.getUser(status.userId),
            builder: (context, userSnap) {
              final poster = userSnap.data;
              if (poster == null) {
                return const Padding(
                  padding: EdgeInsets.all(HaiderSpacing.s16),
                  child: HaiderSkeleton.card(),
                );
              }
              return _DetailBody(
                status: status,
                effective: effective,
                poster: poster,
                isMine: isMine,
                profileComplete: me?.isProfileComplete ?? false,
                sent: _sent,
                sending: _sending,
                error: _error,
                messageController: _message,
                pkgDescController: _pkgDesc,
                pkgWeightController: _pkgWeight,
                dropOffContactController: _dropOffContact,
                requestType: _requestType,
                pkgSize: _pkgSize,
                contentsDeclared: _contentsDeclared,
                onRequestTypeChanged: (t) =>
                    setState(() => _requestType = t),
                onPkgSizeChanged: (s) => setState(() => _pkgSize = s),
                onContentsDeclaredChanged: (v) =>
                    setState(() => _contentsDeclared = v),
                onRequest: () => _request(status),
                onShare: () => _shareTrip(status, poster),
                onEdit: () => Navigator.pushNamed(
                  context,
                  '/post',
                  arguments: status,
                ),
                onCancel: () async {
                  await repo.cancelStatus(status.id, status.userId);
                  ref.invalidate(feedProvider);
                  if (context.mounted) Navigator.pop(context);
                },
              );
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
    required this.sending,
    required this.error,
    required this.messageController,
    required this.pkgDescController,
    required this.pkgWeightController,
    required this.dropOffContactController,
    required this.requestType,
    required this.pkgSize,
    required this.contentsDeclared,
    required this.onRequestTypeChanged,
    required this.onPkgSizeChanged,
    required this.onContentsDeclaredChanged,
    required this.onRequest,
    required this.onShare,
    required this.onEdit,
    required this.onCancel,
  });

  final RideStatus status;
  final RideStatusState effective;
  final AppUser poster;
  final bool isMine;
  final bool profileComplete;
  final bool sent;
  final bool sending;
  final String? error;
  final TextEditingController messageController;
  final TextEditingController pkgDescController;
  final TextEditingController pkgWeightController;
  final TextEditingController dropOffContactController;
  final RequestType requestType;
  final PackageSize pkgSize;
  final bool contentsDeclared;
  final ValueChanged<RequestType> onRequestTypeChanged;
  final ValueChanged<PackageSize> onPkgSizeChanged;
  final ValueChanged<bool> onContentsDeclaredChanged;
  final VoidCallback onRequest;
  final VoidCallback onShare;
  final VoidCallback onEdit;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    final open = effective == RideStatusState.active && !status.isFull;
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(HaiderSpacing.s16),
        children: [
          StatusCard(status: status, poster: poster, onTap: () {}),
          const SizedBox(height: HaiderSpacing.s16),
          HaiderBadge(
            label: 'Status: ${effective.label}',
            kind: open
                ? HaiderStatusKind.success
                : HaiderStatusKind.neutral,
            icon: open
                ? Icons.check_circle_rounded
                : Icons.info_rounded,
          ),
          const SizedBox(height: HaiderSpacing.s16),
          _PosterRow(poster: poster, onShare: onShare),
          if (!isMine && open && !sent) ...[
            const SizedBox(height: HaiderSpacing.s24),
            // PROFILE GATING (UI level): locked until the profile is
            // complete; the repository enforces the same rule.
            if (!profileComplete) ...[
              HaiderButton(
                label: 'Request to join (locked)',
                icon: Icons.lock_rounded,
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
                Text('Request as',
                    style: HaiderText.label.copyWith(color: p.ink)),
                const SizedBox(height: HaiderSpacing.s8),
                Wrap(
                  spacing: HaiderSpacing.s8,
                  children: RequestType.values.map((t) {
                    return HaiderChoiceChip(
                      label: t.label,
                      selected: requestType == t,
                      onSelected: (_) => onRequestTypeChanged(t),
                    );
                  }).toList(),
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
                Wrap(
                  spacing: HaiderSpacing.s8,
                  children: PackageSize.values.map((s) {
                    return HaiderChoiceChip(
                      label: s.label,
                      selected: pkgSize == s,
                      onSelected: (_) => onPkgSizeChanged(s),
                    );
                  }).toList(),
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
                  helper: 'Only shown to the poster, and in chat after acceptance.',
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
              HaiderTextField(
                label: 'Message to the poster (optional)',
                hint: 'Hi, I would like to join.',
                controller: messageController,
                maxLines: 2,
              ),
              if (error != null) ...[
                const SizedBox(height: HaiderSpacing.s8),
                Text(error!,
                    style: HaiderText.small.copyWith(
                      color: HaiderStatus.of(HaiderStatusKind.danger, p),
                    )),
              ],
              const SizedBox(height: HaiderSpacing.s16),
              HaiderButton(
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
              icon: Icons.hourglass_top_rounded,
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
          if (isMine) ...[
            const SizedBox(height: HaiderSpacing.s24),
            HaiderButton.secondary(
              label: 'Edit status',
              onPressed: onEdit,
            ),
            const SizedBox(height: HaiderSpacing.s8),
            HaiderButton.danger(
              label: 'Cancel status',
              onPressed: () async {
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
            ),
          ],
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
                      if (poster.isVerified) ...[
                        const SizedBox(width: HaiderSpacing.s4),
                        Icon(Icons.verified_rounded,
                            size: 16, color: p.primary),
                      ],
                    ],
                  ),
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
              icon: const Icon(Icons.share_rounded),
              tooltip: 'Share trip with a trusted contact',
              onPressed: onShare,
            ),
          ],
        ),
      ),
    );
  }
}

/// My Rides: statuses I posted, with edit/cancel and spots state.
class MyRidesScreen extends ConsumerWidget {
  const MyRidesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(authProvider);
    final repo = ref.watch(rideRepoProvider);
    ref.watch(refreshTickProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('My Rides')),
      body: me == null
          ? const Center(child: Text('Log in to see your rides.'))
          : FutureBuilder<List<RideStatus>>(
              future: repo.feed(viewerId: me.id).then(
                    (all) =>
                        all.where((s) => s.userId == me.id).toList(),
                  ),
              builder: (context, snap) {
                if (snap.connectionState == ConnectionState.waiting) {
                  return const Padding(
                    padding: EdgeInsets.all(HaiderSpacing.s16),
                    child: HaiderSkeleton.card(),
                  );
                }
                final mine = snap.data ?? [];
                if (mine.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(HaiderSpacing.s24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('No rides yet',
                              style: HaiderText.title),
                          const SizedBox(height: HaiderSpacing.s8),
                          Text(
                            'Post your first trip status from the home tab.',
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
                return ListView.separated(
                  padding: const EdgeInsets.all(HaiderSpacing.s16),
                  itemCount: mine.length,
                  separatorBuilder: (_, __) =>
                      const SizedBox(height: HaiderSpacing.s12),
                  itemBuilder: (context, i) {
                    final s = mine[i];
                    return StatusCard(
                      status: s,
                      poster: me,
                      onTap: () => Navigator.pushNamed(
                        context,
                        '/status',
                        arguments: s.id,
                      ),
                    );
                  },
                );
              },
            ),
    );
  }
}

/// Requests tab: incoming (to accept/decline) above, sent below.
class RequestsScreen extends ConsumerWidget {
  const RequestsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final incoming = ref.watch(incomingRequestsProvider);
    final sent = ref.watch(sentRequestsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Requests')),
      body: ListView(
        padding: const EdgeInsets.all(HaiderSpacing.s16),
        children: [
          const Text('Incoming', style: HaiderText.section),
          const SizedBox(height: HaiderSpacing.s8),
          incoming.when(
            loading: () => const HaiderSkeleton.card(),
            error: (_, __) => const Text('Could not load requests.'),
            data: (list) {
              final pending =
                  list.where((r) => r.status == RequestState.pending).toList();
              if (pending.isEmpty) {
                return Text(
                  'No incoming requests.',
                  style: HaiderText.small
                      .copyWith(color: context.haider.inkMuted),
                );
              }
              return Column(
                children: pending
                    .map((r) => _IncomingRow(request: r))
                    .toList(),
              );
            },
          ),
          const SizedBox(height: HaiderSpacing.s24),
          const Text('Sent', style: HaiderText.section),
          const SizedBox(height: HaiderSpacing.s8),
          sent.when(
            loading: () => const HaiderSkeleton.card(),
            error: (_, __) => const Text('Could not load requests.'),
            data: (list) {
              if (list.isEmpty) {
                return Text(
                  'No sent requests yet.',
                  style: HaiderText.small
                      .copyWith(color: context.haider.inkMuted),
                );
              }
              return Column(
                children: list.map((r) => _SentRow(request: r)).toList(),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _IncomingRow extends ConsumerWidget {
  const _IncomingRow({required this.request});

  final RideRequest request;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(rideRepoProvider);
    final me = ref.watch(authProvider)!;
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
                          Text(requester.name,
                              style: HaiderText.body.copyWith(
                                fontWeight: FontWeight.w600,
                              )),
                          Text(
                            '${status.originText} → ${status.destinationText} · ${formatDeparture(status.departureTime)}',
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
                        ],
                      ),
                    ),
                    if (requester.isVerified)
                      Icon(Icons.verified_rounded,
                          size: 20, color: context.haider.primary),
                  ],
                ),
                if (request.message.isNotEmpty) ...[
                  const SizedBox(height: HaiderSpacing.s8),
                  Text('"${request.message}"', style: HaiderText.small),
                ],
                const SizedBox(height: HaiderSpacing.s8),
                HaiderBadge(
                  label: request.requestType == RequestType.package
                      ? 'Package request'
                      : 'Companion request',
                  kind: request.requestType == RequestType.package
                      ? HaiderStatusKind.warning
                      : HaiderStatusKind.info,
                  icon: request.requestType == RequestType.package
                      ? Icons.inventory_2_rounded
                      : Icons.person_rounded,
                ),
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
                const SizedBox(height: HaiderSpacing.s12),
                Row(
                  children: [
                    Expanded(
                      child: HaiderButton(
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
                      child: HaiderButton.secondary(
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

class _SentRow extends ConsumerWidget {
  const _SentRow({required this.request});

  final RideRequest request;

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
          RequestState.pending => HaiderStatusKind.info,
        };
        return HaiderListRow(
          title: '${status.originText} → ${status.destinationText}',
          subtitle: formatDeparture(status.departureTime),
          icon: Icons.directions_car_rounded,
          trailing: HaiderBadge(
            label: request.status.name,
            kind: kind,
          ),
          onTap: request.status == RequestState.accepted
              ? () => Navigator.pushNamed(
                    context,
                    '/chat',
                    arguments: status.id,
                  )
              : null,
        );
      },
    );
  }
}
