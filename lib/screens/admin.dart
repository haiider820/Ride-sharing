import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:haider_ui/haider_ui.dart';

import '../models/models.dart';
import '../providers.dart';
import '../widgets/document_viewer.dart';
import 'extras.dart' show friendly, money;
import '../widgets/pill.dart';

/// In-app admin dashboard. Only reachable by an account with the admin
/// role; every action is re-checked server-side.
class AdminScreen extends StatelessWidget {
  const AdminScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 8,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Admin'),
          bottom: const TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: 'Overview'),
              Tab(text: 'Users'),
              Tab(text: 'Drivers'),
              Tab(text: 'Rides'),
              Tab(text: 'Reports'),
              Tab(text: 'SOS'),
              Tab(text: 'Fares'),
              Tab(text: 'Payouts'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            _AdminOverview(),
            _AdminUsers(),
            _AdminDrivers(),
            _AdminRides(),
            _AdminReports(),
            _AdminSos(),
            _AdminFares(),
            _AdminWithdrawals(),
          ],
        ),
      ),
    );
  }
}

class _AdminOverview extends ConsumerWidget {
  const _AdminOverview();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = ref.watch(adminStatsProvider);
    return stats.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => HaiderErrorState(
        message: 'Could not load dashboard stats.',
        onRetry: () => ref.invalidate(adminStatsProvider),
      ),
      data: (s) => ListView(
        padding: const EdgeInsets.all(HaiderSpacing.s16),
        children: [
          Wrap(
            spacing: HaiderSpacing.s12,
            runSpacing: HaiderSpacing.s12,
            children: [
              _Metric(label: 'Users', value: '${s.users}'),
              _Metric(label: 'Drivers', value: '${s.drivers}'),
              _Metric(label: 'Pending drivers', value: '${s.pendingDrivers}'),
              _Metric(label: 'Suspended', value: '${s.suspended}'),
              _Metric(label: 'Active rides', value: '${s.activeRides}'),
              _Metric(label: 'Open reports', value: '${s.openReports}'),
              _Metric(label: 'Open SOS', value: '${s.openSos}'),
              _Metric(label: 'Payments today', value: money(s.paymentsToday)),
              _Metric(label: 'Commission total', value: money(s.revenueTotal)),
            ],
          ),
          const SizedBox(height: HaiderSpacing.s24),
          Text(
            'Approve drivers, cancel rides, resolve reports and SOS alerts, '
            'adjust wallets and edit fare rules from the tabs above.',
            style: HaiderText.small.copyWith(color: context.haider.inkMuted),
          ),
        ],
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    return Container(
      width: 150,
      padding: const EdgeInsets.all(HaiderSpacing.s12),
      decoration: BoxDecoration(
        color: p.primarySoft,
        borderRadius: BorderRadius.circular(HaiderRadius.r12),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: HaiderText.small.copyWith(color: p.inkMuted)),
          const SizedBox(height: HaiderSpacing.s4),
          Text(value, style: HaiderText.section),
        ],
      ),
    );
  }
}

class _AdminUsers extends ConsumerWidget {
  const _AdminUsers();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final users = ref.watch(adminUsersProvider);
    return users.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => HaiderErrorState(
        message: 'Could not load users.',
        onRetry: () => ref.invalidate(adminUsersProvider),
      ),
      data: (list) => RefreshIndicator(
        onRefresh: () async => bumpRefresh(ref),
        child: ListView.separated(
          padding: const EdgeInsets.all(HaiderSpacing.s16),
          itemCount: list.length,
          separatorBuilder: (_, __) => const SizedBox(height: HaiderSpacing.s8),
          itemBuilder: (context, i) => _UserTile(user: list[i]),
        ),
      ),
    );
  }
}

class _UserTile extends ConsumerWidget {
  const _UserTile({required this.user});

  final AppUser user;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Card(
      child: ListTile(
        title: Row(
          children: [
            Flexible(child: Text(user.name, overflow: TextOverflow.ellipsis)),
            if (user.isAdmin) ...[
              const SizedBox(width: HaiderSpacing.s4),
              const HaiderBadge(
                label: 'Admin',
                kind: HaiderStatusKind.info,
                icon: CupertinoIcons.shield_fill,
              ),
            ],
            if (user.isDriverVerified) ...[
              const SizedBox(width: HaiderSpacing.s4),
              const HaiderBadge(
                label: 'Driver',
                kind: HaiderStatusKind.success,
                icon: CupertinoIcons.checkmark_seal_fill,
              ),
            ],
            if (user.isSuspended) ...[
              const SizedBox(width: HaiderSpacing.s4),
              const HaiderBadge(
                label: 'Suspended',
                kind: HaiderStatusKind.danger,
                icon: CupertinoIcons.nosign,
              ),
            ],
          ],
        ),
        subtitle: Text('${user.email ?? 'no email'} · ${user.driverStatus.label}'),
        trailing: PopupMenuButton<String>(
          onSelected: (value) => _act(context, ref, value),
          itemBuilder: (context) => [
            PopupMenuItem(
              value: 'suspend',
              child: Text(user.isSuspended ? 'Unsuspend' : 'Suspend'),
            ),
            PopupMenuItem(
              value: 'role',
              child: Text(user.isAdmin ? 'Remove admin' : 'Make admin'),
            ),
            const PopupMenuItem(value: 'wallet', child: Text('Adjust wallet')),
          ],
        ),
      ),
    );
  }

  Future<void> _act(BuildContext context, WidgetRef ref, String value) async {
    final repo = ref.read(extrasRepoProvider);
    try {
      switch (value) {
        case 'suspend':
          await repo.adminUpdateUser(user.id, isSuspended: !user.isSuspended);
          break;
        case 'role':
          await repo.adminUpdateUser(
            user.id,
            role: user.isAdmin ? UserRole.user : UserRole.admin,
          );
          break;
        case 'wallet':
          final amount = await _askAmount(context);
          if (amount == null) return;
          await repo.adminUpdateUser(user.id, walletDelta: amount);
          break;
      }
      bumpRefresh(ref);
    } catch (e) {
      if (context.mounted) {
        HaiderToast.show(context, friendly(e),
            kind: HaiderStatusKind.danger);
      }
    }
  }
}

class _AdminDrivers extends ConsumerWidget {
  const _AdminDrivers();

  static const _filters = [
    ('pending', 'Pending'),
    ('approved', 'Verified'),
    ('rejected', 'Rejected'),
    ('all', 'All'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final drivers = ref.watch(adminDriversProvider);
    final filter = ref.watch(adminDriverFilterProvider);
    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(
            HaiderSpacing.s16,
            HaiderSpacing.s12,
            HaiderSpacing.s16,
            0,
          ),
          child: Row(
            children: [
              for (final option in _filters) ...[
                HaiderChoiceChip(
                  label: option.$2,
                  selected: filter == option.$1,
                  onSelected: (_) => ref
                      .read(adminDriverFilterProvider.notifier)
                      .state = option.$1,
                ),
                const SizedBox(width: HaiderSpacing.s8),
              ],
            ],
          ),
        ),
        Expanded(
          child: drivers.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => HaiderErrorState(
              message: 'Could not load driver applications.',
              onRetry: () => ref.invalidate(adminDriversProvider),
            ),
            data: (list) {
              if (list.isEmpty) {
                return Center(
                  child: Text(
                    filter == 'pending'
                        ? 'No pending driver applications.'
                        : 'No ${filter == 'all' ? '' : '$filter '}drivers.',
                  ),
                );
              }
              return RefreshIndicator(
                onRefresh: () async => bumpRefresh(ref),
                child: ListView.separated(
                  padding: const EdgeInsets.all(HaiderSpacing.s16),
                  itemCount: list.length,
                  separatorBuilder: (_, __) =>
                      const SizedBox(height: HaiderSpacing.s8),
                  itemBuilder: (context, i) =>
                      _DriverTile(driver: list[i]),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _DriverTile extends ConsumerWidget {
  const _DriverTile({required this.driver});

  final AppUser driver;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.haider;
    final verified = driver.isDriverVerified ||
        driver.driverStatus == DriverStatus.approved;
    final hasDocs =
        driver.idDocumentUrl != null || driver.licenseDocumentUrl != null;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(HaiderSpacing.s12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(driver.name, style: HaiderText.section),
                ),
                if (verified)
                  const HaiderBadge(
                    label: 'Verified',
                    kind: HaiderStatusKind.success,
                    icon: CupertinoIcons.checkmark_seal_fill,
                  )
                else
                  HaiderBadge(
                    label: driver.driverStatus.label,
                    kind: switch (driver.driverStatus) {
                      DriverStatus.pending => HaiderStatusKind.warning,
                      DriverStatus.rejected => HaiderStatusKind.danger,
                      _ => HaiderStatusKind.neutral,
                    },
                  ),
              ],
            ),
            const SizedBox(height: HaiderSpacing.s4),
            Text(
              '${driver.vehicleType} · ${driver.vehicleModel ?? 'no model'}'
              '${driver.licenseNumber == null ? '' : ' · ${driver.licenseNumber}'}',
              style: HaiderText.small.copyWith(color: p.inkMuted),
            ),
            const SizedBox(height: HaiderSpacing.s4),
            Text(
              driver.email ?? 'no email',
              style: HaiderText.small.copyWith(color: p.inkMuted),
            ),
            if (hasDocs) ...[
              const SizedBox(height: HaiderSpacing.s8),
              Wrap(
                spacing: HaiderSpacing.s8,
                runSpacing: HaiderSpacing.s8,
                children: [
                  if (driver.idDocumentUrl != null)
                    Pill.secondary(
                      label: 'View ID',
                      icon: CupertinoIcons.rosette,
                      expand: false,
                      onPressed: () => openDocument(
                        context,
                        path: driver.idDocumentUrl!,
                        title: '${driver.name} — ID document',
                      ),
                    ),
                  if (driver.licenseDocumentUrl != null)
                    Pill.secondary(
                      label: 'View licence',
                      icon: CupertinoIcons.creditcard,
                      expand: false,
                      onPressed: () => openDocument(
                        context,
                        path: driver.licenseDocumentUrl!,
                        title: '${driver.name} — licence',
                      ),
                    ),
                ],
              ),
            ] else ...[
              const SizedBox(height: HaiderSpacing.s4),
              Text(
                'No documents uploaded yet.',
                style: HaiderText.small.copyWith(color: p.inkMuted),
              ),
            ],
            const SizedBox(height: HaiderSpacing.s8),
            Row(
              children: [
                if (driver.driverStatus != DriverStatus.approved)
                  Expanded(
                    child: Pill(
                      label: 'Approve',
                      onPressed: () =>
                          _setDriver(context, ref, driver.id, 'approved'),
                    ),
                  ),
                if (driver.driverStatus != DriverStatus.approved &&
                    driver.driverStatus != DriverStatus.rejected)
                  const SizedBox(width: HaiderSpacing.s8),
                if (driver.driverStatus != DriverStatus.rejected)
                  Expanded(
                    child: Pill.ghost(
                      label: 'Reject',
                      onPressed: () =>
                          _setDriver(context, ref, driver.id, 'rejected'),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _setDriver(
    BuildContext context,
    WidgetRef ref,
    String id,
    String status,
  ) async {
    try {
      await ref.read(extrasRepoProvider).adminUpdateUser(
            id,
            driverStatus:
                DriverStatus.values.firstWhere((d) => d.name == status),
          );
      bumpRefresh(ref);
      if (context.mounted) {
        HaiderToast.show(
          context,
          status == 'approved'
              ? 'Driver verified — they can now accept rides.'
              : 'Application rejected.',
          kind: status == 'approved'
              ? HaiderStatusKind.success
              : HaiderStatusKind.info,
        );
      }
    } catch (e) {
      if (context.mounted) {
        HaiderToast.show(context, friendly(e),
            kind: HaiderStatusKind.danger);
      }
    }
  }
}

class _AdminRides extends ConsumerWidget {
  const _AdminRides();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rides = ref.watch(adminRidesProvider);
    final filter = ref.watch(adminRidesFilterProvider);
    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(
            HaiderSpacing.s16,
            HaiderSpacing.s12,
            HaiderSpacing.s16,
            0,
          ),
          child: Row(
            children: [
              for (final option in const [
                ('all', 'All'),
                ('active', 'Active'),
                ('completed', 'Completed'),
                ('cancelled', 'Cancelled'),
              ]) ...[
                HaiderChoiceChip(
                  label: option.$2,
                  selected: filter == option.$1,
                  onSelected: (_) => ref
                      .read(adminRidesFilterProvider.notifier)
                      .state = option.$1,
                ),
                const SizedBox(width: HaiderSpacing.s8),
              ],
            ],
          ),
        ),
        Expanded(
          child: rides.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => HaiderErrorState(
              message: 'Could not load rides.',
              onRetry: () => ref.invalidate(adminRidesProvider),
            ),
            data: (list) {
              if (list.isEmpty) {
                return const Center(child: Text('No rides with this status.'));
              }
              return ListView.separated(
                padding: const EdgeInsets.all(HaiderSpacing.s16),
                itemCount: list.length,
                separatorBuilder: (_, __) =>
                    const SizedBox(height: HaiderSpacing.s8),
                itemBuilder: (context, i) {
                  final ride = list[i];
                  return Card(
                    child: ListTile(
                      title: Text(
                        '${ride.originText} → ${ride.destinationText}',
                      ),
                      subtitle: Text(
                        '${ride.state.label} · ${ride.companionsAccepted}/'
                        '${ride.companionLimit} companion(s) · '
                        '${ride.estimatedFare == null ? 'no fare' : 'Rs ${ride.estimatedFare!.toStringAsFixed(0)}'}',
                      ),
                      trailing: ride.state == RideStatusState.cancelled ||
                              ride.state == RideStatusState.completed ||
                              ride.state == RideStatusState.expired
                          ? null
                          : TextButton(
                              onPressed: () async {
                                await ref
                                    .read(extrasRepoProvider)
                                    .adminCancelRide(ride.id);
                                bumpRefresh(ref);
                              },
                              child: const Text('Cancel'),
                            ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _AdminReports extends ConsumerWidget {
  const _AdminReports();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reports = ref.watch(adminReportsProvider);
    return reports.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => HaiderErrorState(
        message: 'Could not load reports.',
        onRetry: () => ref.invalidate(adminReportsProvider),
      ),
      data: (list) {
        if (list.isEmpty) {
          return const Center(child: Text('No open reports.'));
        }
        return ListView.separated(
          padding: const EdgeInsets.all(HaiderSpacing.s16),
          itemCount: list.length,
          separatorBuilder: (_, __) => const SizedBox(height: HaiderSpacing.s8),
          itemBuilder: (context, i) {
            final report = list[i];
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(HaiderSpacing.s12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(report.reason.label, style: HaiderText.section),
                    if (report.details.isNotEmpty) ...[
                      const SizedBox(height: HaiderSpacing.s4),
                      Text(
                        report.details,
                        style: HaiderText.small.copyWith(
                          color: context.haider.inkMuted,
                        ),
                      ),
                    ],
                    const SizedBox(height: HaiderSpacing.s8),
                    Row(
                      children: [
                        Expanded(
                          child: Pill(
                            label: 'Resolve',
                            onPressed: () => _resolve(
                                context, ref, report.id, 'resolved'),
                          ),
                        ),
                        const SizedBox(width: HaiderSpacing.s8),
                        Expanded(
                          child: Pill.ghost(
                            label: 'Dismiss',
                            onPressed: () => _resolve(
                                context, ref, report.id, 'dismissed'),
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
      },
    );
  }

  Future<void> _resolve(
    BuildContext context,
    WidgetRef ref,
    String id,
    String status,
  ) async {
    try {
      await ref
          .read(extrasRepoProvider)
          .adminResolveReport(id, status: status, note: 'Handled in-app');
      bumpRefresh(ref);
    } catch (e) {
      if (context.mounted) {
        HaiderToast.show(context, friendly(e),
            kind: HaiderStatusKind.danger);
      }
    }
  }
}

class _AdminSos extends ConsumerWidget {
  const _AdminSos();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sos = ref.watch(adminSosProvider);
    return sos.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => HaiderErrorState(
        message: 'Could not load SOS alerts.',
        onRetry: () => ref.invalidate(adminSosProvider),
      ),
      data: (list) {
        if (list.isEmpty) {
          return const Center(child: Text('No SOS alerts.'));
        }
        return ListView.separated(
          padding: const EdgeInsets.all(HaiderSpacing.s16),
          itemCount: list.length,
          separatorBuilder: (_, __) => const SizedBox(height: HaiderSpacing.s8),
          itemBuilder: (context, i) {
            final event = list[i];
            return Card(
              child: ListTile(
                leading: Icon(
                  event.isResolved ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.exclamationmark_triangle_fill,
                  color: event.isResolved
                      ? HaiderStatus.of(HaiderStatusKind.success, context.haider)
                      : HaiderStatus.of(HaiderStatusKind.danger, context.haider),
                ),
                title: Text(event.message.isEmpty ? 'SOS alert' : event.message),
                subtitle: Text('${event.status} · ${event.shareToken}'),
                trailing: event.isResolved
                    ? null
                    : TextButton(
                        onPressed: () async {
                          await ref
                              .read(extrasRepoProvider)
                              .adminResolveSos(event.id);
                          bumpRefresh(ref);
                        },
                        child: const Text('Resolve'),
                      ),
              ),
            );
          },
        );
      },
    );
  }
}

class _AdminFares extends ConsumerWidget {
  const _AdminFares();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rule = ref.watch(adminFareRuleProvider);
    return rule.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => HaiderErrorState(
        message: 'Could not load fare rules.',
        onRetry: () => ref.invalidate(adminFareRuleProvider),
      ),
      data: (r) => _FareForm(rule: r),
    );
  }
}

class _FareForm extends ConsumerStatefulWidget {
  const _FareForm({required this.rule});

  final FareRule rule;

  @override
  ConsumerState<_FareForm> createState() => _FareFormState();
}

class _FareFormState extends ConsumerState<_FareForm> {
  late final Map<String, TextEditingController> _c;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final r = widget.rule;
    _c = {
      'Base fare': TextEditingController(text: r.baseFare.toString()),
      'Per km': TextEditingController(text: r.perKm.toString()),
      'Per minute': TextEditingController(text: r.perMinute.toString()),
      'Minimum fare': TextEditingController(text: r.minimumFare.toString()),
      'Car multiplier': TextEditingController(text: r.carMultiplier.toString()),
      'Bike multiplier':
          TextEditingController(text: r.bikeMultiplier.toString()),
      'Van multiplier': TextEditingController(text: r.vanMultiplier.toString()),
      'Peak multiplier':
          TextEditingController(text: r.peakMultiplier.toString()),
      'Night multiplier':
          TextEditingController(text: r.nightMultiplier.toString()),
      'Night start hour':
          TextEditingController(text: r.nightStartHour.toString()),
      'Night end hour': TextEditingController(text: r.nightEndHour.toString()),
      'Commission %':
          TextEditingController(text: r.commissionPercent.toString()),
    };
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  double _v(String key) =>
      double.tryParse(_c[key]!.text.trim()) ?? 0;

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await ref.read(extrasRepoProvider).adminUpdateFares(
            FareRule(
              baseFare: _v('Base fare'),
              perKm: _v('Per km'),
              perMinute: _v('Per minute'),
              minimumFare: _v('Minimum fare'),
              carMultiplier: _v('Car multiplier'),
              bikeMultiplier: _v('Bike multiplier'),
              vanMultiplier: _v('Van multiplier'),
              peakMultiplier: _v('Peak multiplier'),
              nightMultiplier: _v('Night multiplier'),
              nightStartHour: _v('Night start hour').round(),
              nightEndHour: _v('Night end hour').round(),
              commissionPercent: _v('Commission %'),
            ),
          );
      ref.invalidate(adminFareRuleProvider);
      if (mounted) {
        HaiderToast.show(context, 'Fare rules updated',
            kind: HaiderStatusKind.success);
      }
    } catch (e) {
      if (mounted) {
        HaiderToast.show(context, friendly(e),
            kind: HaiderStatusKind.danger);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(HaiderSpacing.s16),
      children: [
        Text(
          'These rules drive every fare estimate. Changes apply immediately.',
          style: HaiderText.small.copyWith(color: context.haider.inkMuted),
        ),
        const SizedBox(height: HaiderSpacing.s16),
        for (final entry in _c.entries) ...[
          HaiderTextField(
            label: entry.key,
            controller: entry.value,
            keyboardType: TextInputType.number,
          ),
          const SizedBox(height: HaiderSpacing.s12),
        ],
        Pill(
          label: 'Save fare rules',
          loading: _busy,
          onPressed: _busy ? null : _save,
        ),
      ],
    );
  }
}

Future<double?> _askAmount(BuildContext context) async {
  final controller = TextEditingController();
  final value = await showDialog<double>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Adjust wallet'),
      content: TextField(
        controller: controller,
        keyboardType: TextInputType.number,
        decoration: const InputDecoration(
          labelText: 'Amount (use - to deduct)',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.pop(context, double.tryParse(controller.text.trim())),
          child: const Text('Apply'),
        ),
      ],
    ),
  );
  return value;
}

/// Payout queue: a withdrawal only leaves a wallet after an admin approves
/// it here (the same rule as the web console).
class _AdminWithdrawals extends ConsumerWidget {
  const _AdminWithdrawals();

  static const _filters = [
    ('pending', 'Pending'),
    ('approved', 'Approved'),
    ('rejected', 'Rejected'),
    ('all', 'All'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.haider;
    final requests = ref.watch(adminWithdrawalsProvider);
    final filter = ref.watch(adminWithdrawalFilterProvider);
    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(
            HaiderSpacing.s16,
            HaiderSpacing.s12,
            HaiderSpacing.s16,
            0,
          ),
          child: Row(
            children: [
              for (final option in _filters) ...[
                HaiderChoiceChip(
                  label: option.$2,
                  selected: filter == option.$1,
                  onSelected: (_) => ref
                      .read(adminWithdrawalFilterProvider.notifier)
                      .state = option.$1,
                ),
                const SizedBox(width: HaiderSpacing.s8),
              ],
            ],
          ),
        ),
        Expanded(
          child: requests.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => HaiderErrorState(
              message: 'Could not load withdrawal requests.',
              onRetry: () => ref.invalidate(adminWithdrawalsProvider),
            ),
            data: (list) {
              if (list.isEmpty) {
                return Center(
                  child: Text(
                    filter == 'pending'
                        ? 'No withdrawals waiting for approval.'
                        : 'No ${filter == 'all' ? '' : '$filter '}withdrawals.',
                  ),
                );
              }
              return RefreshIndicator(
                onRefresh: () async => bumpRefresh(ref),
                child: ListView.separated(
                  padding: const EdgeInsets.all(HaiderSpacing.s16),
                  itemCount: list.length,
                  separatorBuilder: (_, __) =>
                      const SizedBox(height: HaiderSpacing.s8),
                  itemBuilder: (context, i) {
                    final w = list[i];
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(HaiderSpacing.s12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    w.userName ?? w.userId,
                                    style: HaiderText.section,
                                  ),
                                ),
                                HaiderBadge(
                                  label: w.status,
                                  kind: w.isPending
                                      ? HaiderStatusKind.warning
                                      : w.status == 'approved'
                                          ? HaiderStatusKind.success
                                          : HaiderStatusKind.danger,
                                ),
                              ],
                            ),
                            const SizedBox(height: HaiderSpacing.s4),
                            Text(
                              '${money(w.amount)} · ${w.userEmail ?? ''}',
                              style: HaiderText.small.copyWith(
                                color: p.inkMuted,
                              ),
                            ),
                            if (w.note != null) ...[
                              const SizedBox(height: HaiderSpacing.s4),
                              Text(
                                w.note!,
                                style: HaiderText.small.copyWith(
                                  color: p.inkMuted,
                                ),
                              ),
                            ],
                            if (w.isPending) ...[
                              const SizedBox(height: HaiderSpacing.s8),
                              Row(
                                children: [
                                  Expanded(
                                    child: Pill(
                                      label: 'Approve',
                                      onPressed: () =>
                                          _decide(context, ref, w.id, true),
                                    ),
                                  ),
                                  const SizedBox(width: HaiderSpacing.s8),
                                  Expanded(
                                    child: Pill.ghost(
                                      label: 'Reject',
                                      onPressed: () =>
                                          _decide(context, ref, w.id, false),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Future<void> _decide(
    BuildContext context,
    WidgetRef ref,
    String id,
    bool approve,
  ) async {
    try {
      await ref
          .read(extrasRepoProvider)
          .decideWithdrawal(id, approve: approve);
      bumpRefresh(ref);
      if (context.mounted) {
        HaiderToast.show(
          context,
          approve
              ? 'Withdrawal approved - the wallet was debited.'
              : 'Withdrawal rejected.',
          kind: approve
              ? HaiderStatusKind.success
              : HaiderStatusKind.info,
        );
      }
    } catch (e) {
      if (context.mounted) {
        HaiderToast.show(context, friendly(e),
            kind: HaiderStatusKind.danger);
      }
    }
  }
}