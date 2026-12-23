import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:haider_ui/haider_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../models/models.dart';
import '../providers.dart';
import '../widgets/pill.dart';

String money(double value) => 'Rs ${value.toStringAsFixed(0)}';

String friendly(Object error) {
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

/// Upfront fare estimate: distance + vehicle type -> server-computed fare
/// with the surge and commission breakdown shown honestly.
class FareEstimateScreen extends ConsumerStatefulWidget {
  const FareEstimateScreen({super.key, this.suggestedDistanceKm});

  final double? suggestedDistanceKm;

  @override
  ConsumerState<FareEstimateScreen> createState() => _FareEstimateScreenState();
}

class _FareEstimateScreenState extends ConsumerState<FareEstimateScreen> {
  late final TextEditingController _distance;
  String _vehicle = 'car';
  FareEstimate? _result;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _distance = TextEditingController(
      text: widget.suggestedDistanceKm == null
          ? '50'
          : widget.suggestedDistanceKm!.toStringAsFixed(0),
    );
  }

  @override
  void dispose() {
    _distance.dispose();
    super.dispose();
  }

  Future<void> _estimate() async {
    final km = double.tryParse(_distance.text.trim());
    if (km == null || km <= 0) {
      setState(() => _error = 'Enter the trip distance in km.');
      return;
    }
    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      final result = await ref
          .read(extrasRepoProvider)
          .estimateFare(distanceKm: km, vehicleType: _vehicle);
      if (mounted) setState(() => _result = result);
    } catch (e) {
      if (mounted) setState(() => _error = friendly(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    return Scaffold(
      appBar: AppBar(title: const Text('Fare estimate')),
      body: ListView(
        padding: const EdgeInsets.all(HaiderSpacing.s16),
        children: [
          Text(
            'Know the cost before you book. Fares come from the live pricing '
            'rules and include any peak or night surge.',
            style: HaiderText.small.copyWith(color: p.inkMuted),
          ),
          const SizedBox(height: HaiderSpacing.s16),
          HaiderTextField(
            label: 'Trip distance (km)',
            hint: '50',
            controller: _distance,
            keyboardType: TextInputType.number,
          ),
          const SizedBox(height: HaiderSpacing.s16),
          Text('Vehicle type', style: HaiderText.label.copyWith(color: p.ink)),
          const SizedBox(height: HaiderSpacing.s8),
          Wrap(
            spacing: HaiderSpacing.s8,
            children: const [
              ('car', 'Car'),
              ('bike', 'Bike'),
              ('van', 'Van'),
            ].map((e) {
              return HaiderChoiceChip(
                label: e.$2,
                selected: _vehicle == e.$1,
                onSelected: (_) => setState(() => _vehicle = e.$1),
              );
            }).toList(),
          ),
          if (_error != null) ...[
            const SizedBox(height: HaiderSpacing.s12),
            Text(
              _error!,
              style: HaiderText.small.copyWith(
                color: HaiderStatus.of(HaiderStatusKind.danger, p),
              ),
            ),
          ],
          const SizedBox(height: HaiderSpacing.s16),
          Pill(
            label: 'Calculate fare',
            loading: _busy,
            onPressed: _busy ? null : _estimate,
          ),
          const SizedBox(height: HaiderSpacing.s24),
          if (_result != null) _FareResultCard(result: _result!),
        ],
      ),
    );
  }
}

class _FareResultCard extends StatelessWidget {
  const _FareResultCard({required this.result});

  final FareEstimate result;

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(HaiderSpacing.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(money(result.estimatedFare), style: HaiderText.display),
                const Spacer(),
                HaiderBadge(
                  label: result.hasSurge
                      ? '${result.surgeMultiplier.toStringAsFixed(2)}x surge'
                      : 'No surge',
                  kind: result.hasSurge
                      ? HaiderStatusKind.warning
                      : HaiderStatusKind.success,
                  icon: CupertinoIcons.bolt_fill,
                ),
              ],
            ),
            const SizedBox(height: HaiderSpacing.s8),
            Text(
              '${result.distanceKm.toStringAsFixed(1)} km · '
              '${result.vehicleType} · ${result.currency}',
              style: HaiderText.small.copyWith(color: p.inkMuted),
            ),
            const Divider(height: HaiderSpacing.s24),
            _row(context, 'Base fare', money(result.baseFare)),
            _row(context, 'Per km', money(result.perKm)),
            _row(context, 'Per minute', money(result.perMinute)),
            _row(context, 'Vehicle multiplier',
                '${result.vehicleMultiplier.toStringAsFixed(2)}x'),
            _row(context, 'Surge',
                '${result.surgeMultiplier.toStringAsFixed(2)}x'),
            _row(context, 'Minimum fare', money(result.minimumFare)),
            _row(context, 'Platform commission', money(result.commission)),
          ],
        ),
      ),
    );
  }

  Widget _row(BuildContext context, String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: HaiderSpacing.s4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: HaiderText.small
                    .copyWith(color: context.haider.inkMuted),
              ),
            ),
            Text(value, style: HaiderText.small),
          ],
        ),
      );
}

/// Cash, wallet or card payment, then a digital receipt.
class PaymentScreen extends ConsumerStatefulWidget {
  const PaymentScreen({
    super.key,
    this.rideStatusId,
    this.payeeId,
    this.suggestedAmount,
  });

  final String? rideStatusId;
  final String? payeeId;
  final double? suggestedAmount;

  @override
  ConsumerState<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends ConsumerState<PaymentScreen> {
  late final TextEditingController _amount;
  PaymentMethod _method = PaymentMethod.cash;
  String? _error;
  bool _busy = false;
  Payment? _receipt;

  @override
  void initState() {
    super.initState();
    _amount = TextEditingController(
      text: widget.suggestedAmount == null
          ? '500'
          : widget.suggestedAmount!.toStringAsFixed(0),
    );
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _pay() async {
    final me = ref.read(authProvider);
    if (me == null) return;
    final amount = double.tryParse(_amount.text.trim());
    if (amount == null || amount <= 0) {
      setState(() => _error = 'Enter a valid amount.');
      return;
    }
    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      final payment = await ref.read(extrasRepoProvider).pay(
            rideStatusId: widget.rideStatusId,
            payeeId: widget.payeeId,
            amount: amount,
            method: _method,
            userId: me.id,
          );
      bumpRefresh(ref);
      if (mounted) setState(() => _receipt = payment);
    } catch (e) {
      if (mounted) setState(() => _error = friendly(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    final wallet = ref.watch(walletProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Pay fare')),
      body: ListView(
        padding: const EdgeInsets.all(HaiderSpacing.s16),
        children: [
          if (_receipt != null) ...[
            _ReceiptCard(payment: _receipt!),
            const SizedBox(height: HaiderSpacing.s16),
            Pill(
              label: 'Done',
              onPressed: () => Navigator.pop(context),
            ),
          ] else ...[
            wallet.when(
              data: (w) => Text(
                'Wallet balance: ${money(w.balance)}',
                style: HaiderText.small.copyWith(color: p.inkMuted),
              ),
              loading: () => const SizedBox.shrink(),
              error: (_, __) => const SizedBox.shrink(),
            ),
            const SizedBox(height: HaiderSpacing.s16),
            HaiderTextField(
              label: 'Fare amount',
              hint: '500',
              controller: _amount,
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: HaiderSpacing.s16),
            Text('Payment method',
                style: HaiderText.label.copyWith(color: p.ink)),
            const SizedBox(height: HaiderSpacing.s8),
            Wrap(
              spacing: HaiderSpacing.s8,
              children: PaymentMethod.values.map((m) {
                return HaiderChoiceChip(
                  label: m == PaymentMethod.card
                      ? 'Card (coming soon)'
                      : m.label,
                  selected: _method == m,
                  onSelected: (_) => setState(() => _method = m),
                );
              }).toList(),
            ),
            if (_method == PaymentMethod.card) ...[
              const SizedBox(height: HaiderSpacing.s8),
              Text(
                'Card payments are recorded as a request; no card gateway is '
                'connected, so nothing is charged automatically.',
                style: HaiderText.small.copyWith(color: p.inkMuted),
              ),
            ],
            if (_method == PaymentMethod.wallet) ...[
              const SizedBox(height: HaiderSpacing.s8),
              Text(
                'The fare is deducted from your wallet instantly.',
                style: HaiderText.small.copyWith(color: p.inkMuted),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: HaiderSpacing.s12),
              Text(
                _error!,
                style: HaiderText.small.copyWith(
                  color: HaiderStatus.of(HaiderStatusKind.danger, p),
                ),
              ),
            ],
            const SizedBox(height: HaiderSpacing.s16),
            Pill(
              label: 'Confirm payment',
              loading: _busy,
              onPressed: _busy ? null : _pay,
            ),
          ],
        ],
      ),
    );
  }
}

class _ReceiptCard extends StatelessWidget {
  const _ReceiptCard({required this.payment});

  final Payment payment;

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    final lines = <(String, String)>[
      ('Receipt', payment.reference.isEmpty ? payment.id : payment.reference),
      ('Fare', money(payment.amount)),
      ('Method', payment.method.label),
      ('Status', payment.status),
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(HaiderSpacing.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(CupertinoIcons.checkmark_circle_fill,
                color: Colors.green, size: 48),
            const SizedBox(height: HaiderSpacing.s8),
            Text('Payment recorded', textAlign: TextAlign.center, style: HaiderText.title),
            const SizedBox(height: HaiderSpacing.s16),
            for (final line in lines)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: HaiderSpacing.s4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(line.$1,
                          style: HaiderText.small
                              .copyWith(color: p.inkMuted)),
                    ),
                    Text(line.$2, style: HaiderText.small),
                  ],
                ),
              ),
            const Divider(height: HaiderSpacing.s24),
            Row(
              children: [
                const Expanded(child: Text('Total', style: HaiderText.body)),
                Text(money(payment.total), style: HaiderText.section),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Wallet: balance (view only), withdraw and payment history. Money can
/// never be added from the app.
class WalletScreen extends ConsumerWidget {
  const WalletScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.haider;
    final wallet = ref.watch(walletProvider);
    // Same numbers as the Driver centre, so the wallet is not blind to them.
    final driver = ref.watch(driverProfileProvider).valueOrNull;
    return Scaffold(
      appBar: AppBar(title: const Text('Wallet')),
      body: wallet.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => HaiderErrorState(
          message: 'Could not load your wallet.',
          onRetry: () => ref.invalidate(walletProvider),
        ),
        data: (w) => ListView(
          padding: const EdgeInsets.all(HaiderSpacing.s16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(HaiderSpacing.s16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Balance',
                        style: HaiderText.small.copyWith(color: p.inkMuted)),
                    const SizedBox(height: HaiderSpacing.s4),
                    Text(money(w.balance), style: HaiderText.display),
                    if (w.commissionDue > 0) ...[
                      const SizedBox(height: HaiderSpacing.s4),
                      Text(
                        'Commission due to Safar: ${money(w.commissionDue)}',
                        style: HaiderText.small.copyWith(
                          color: HaiderStatus.of(
                            HaiderStatusKind.warning,
                            p,
                          ),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    if (driver != null && driver.tripsCompleted > 0) ...[
                      const SizedBox(height: HaiderSpacing.s12),
                      Wrap(
                        spacing: HaiderSpacing.s8,
                        runSpacing: HaiderSpacing.s8,
                        children: [
                          HaiderBadge(
                            label: 'Today ${money(driver.earningsToday)}',
                            kind: HaiderStatusKind.success,
                            icon: CupertinoIcons.calendar,
                          ),
                          HaiderBadge(
                            label: 'Week ${money(driver.earningsWeek)}',
                            kind: HaiderStatusKind.info,
                            icon: CupertinoIcons.calendar,
                          ),
                          HaiderBadge(
                            label: '${driver.tripsCompleted} trips',
                            kind: HaiderStatusKind.neutral,
                            icon: CupertinoIcons.arrow_branch,
                          ),
                          HaiderBadge(
                            label: 'Commission paid ${money(driver.commissionPaid)}',
                            kind: HaiderStatusKind.warning,
                            icon: CupertinoIcons.percent,
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: HaiderSpacing.s16),
                    Pill(
                      label: 'Request withdrawal',
                      icon: CupertinoIcons.arrow_up,
                      onPressed: () => _withdraw(context, ref, w.balance),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: HaiderSpacing.s24),
            Text('Withdrawal requests', style: HaiderText.section),
            const SizedBox(height: HaiderSpacing.s8),
            _WithdrawalList(),
            const SizedBox(height: HaiderSpacing.s24),
            Text('Recent activity', style: HaiderText.section),
            const SizedBox(height: HaiderSpacing.s8),
            if (w.payments.isEmpty)
              Text(
                'No payments yet. Your fares appear here.',
                style: HaiderText.small.copyWith(color: p.inkMuted),
              )
            else
              ...w.payments.map((payment) {
                final isWithdrawal = payment.amount < 0;
                return Card(
                  child: ListTile(
                    leading: Icon(
                      isWithdrawal
                          ? CupertinoIcons.arrow_up
                          : payment.method == PaymentMethod.wallet
                              ? CupertinoIcons.creditcard
                              : payment.method == PaymentMethod.card
                                  ? CupertinoIcons.creditcard
                                  : CupertinoIcons.creditcard,
                      color: p.primary,
                    ),
                    title: Text(isWithdrawal
                        ? 'Withdrawal · ${money(-payment.amount)}'
                        : '${payment.method.label} · ${money(payment.amount)}'),
                    subtitle: Text(
                      payment.reference.isEmpty
                          ? payment.createdAt.toString().split('.').first
                          : payment.reference,
                    ),
                    trailing: HaiderBadge(
                      label: payment.status,
                      kind: payment.status == 'paid'
                          ? HaiderStatusKind.success
                          : HaiderStatusKind.warning,
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }

  Future<void> _withdraw(
    BuildContext context,
    WidgetRef ref,
    double balance,
  ) async {
    final controller = TextEditingController(text: '1000');
    final amount = await showDialog<double>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Request a withdrawal'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Available: ${money(balance)}'),
            const SizedBox(height: 8),
            TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Amount (Rs)'),
            ),
            const SizedBox(height: 8),
            const Text(
              'An admin verifies the request before the money is sent.',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(
              context,
              double.tryParse(controller.text.trim()),
            ),
            child: const Text('Send request'),
          ),
        ],
      ),
    );
    if (amount == null || amount <= 0) return;
    if (amount > balance) {
      if (context.mounted) {
        HaiderToast.show(context, 'Not enough balance to withdraw that amount.',
            kind: HaiderStatusKind.danger);
      }
      return;
    }
    try {
      await ref.read(extrasRepoProvider).requestWithdrawal(amount);
      bumpRefresh(ref);
      if (context.mounted) {
        HaiderToast.show(
          context,
          'Request sent - an admin will approve it before the money is sent.',
          kind: HaiderStatusKind.success,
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

/// Pending / approved / rejected withdrawal requests, newest first.
class _WithdrawalList extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.haider;
    final requests = ref.watch(myWithdrawalsProvider);
    return requests.when(
      loading: () => const HaiderSkeletonList(count: 1),
      error: (_, __) => Text(
        'Could not load withdrawal requests.',
        style: HaiderText.small.copyWith(color: p.inkMuted),
      ),
      data: (list) {
        if (list.isEmpty) {
          return Text(
            'No withdrawal requests yet.',
            style: HaiderText.small.copyWith(color: p.inkMuted),
          );
        }
        return Column(
          children: list
              .map(
                (w) => Card(
                  child: ListTile(
                    leading: Icon(
                      w.isPending
                          ? CupertinoIcons.clock
                          : w.status == 'approved'
                              ? CupertinoIcons.checkmark_circle_fill
                              : CupertinoIcons.xmark_circle_fill,
                      color: w.isPending
                          ? p.primary
                          : w.status == 'approved'
                              ? HaiderStatus.of(HaiderStatusKind.success, p)
                              : HaiderStatus.of(HaiderStatusKind.danger, p),
                    ),
                    title: Text('Withdrawal · ${money(w.amount)}'),
                    subtitle: Text(
                      w.isPending
                          ? 'Waiting for admin approval'
                          : '${w.status[0].toUpperCase()}${w.status.substring(1)}${w.note == null ? '' : ' · ${w.note}'}',
                    ),
                    trailing: HaiderBadge(
                      label: w.status,
                      kind: w.isPending
                          ? HaiderStatusKind.warning
                          : w.status == 'approved'
                              ? HaiderStatusKind.success
                              : HaiderStatusKind.danger,
                    ),
                  ),
                ),
              )
              .toList(),
        );
      },
    );
  }
}

/// Safety: one SOS button, a live share token, and the history of alerts.
class SafetyScreen extends ConsumerWidget {
  const SafetyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.haider;
    final alerts = ref.watch(mySosProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Safety')),
      body: ListView(
        padding: const EdgeInsets.all(HaiderSpacing.s16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(HaiderSpacing.s16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Emergency SOS', style: HaiderText.title),
                  const SizedBox(height: HaiderSpacing.s8),
                  Text(
                    'Raise an alert and share a live trip link with a family '
                    'member or friend. The alert is visible to the safety team.',
                    style: HaiderText.small.copyWith(color: p.inkMuted),
                  ),
                  const SizedBox(height: HaiderSpacing.s16),
                  Pill(
                    label: 'Raise SOS',
                    icon: CupertinoIcons.exclamationmark_triangle_fill,
                    onPressed: () => _raise(context, ref),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: HaiderSpacing.s16),
          const _EmergencyContacts(),
          const SizedBox(height: HaiderSpacing.s24),
          Text('Your alerts', style: HaiderText.section),
          const SizedBox(height: HaiderSpacing.s8),
          alerts.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => HaiderErrorState(
              message: 'Could not load your alerts.',
              onRetry: () => ref.invalidate(mySosProvider),
            ),
            data: (items) {
              if (items.isEmpty) {
                return Text(
                  'No alerts raised. Stay safe out there.',
                  style: HaiderText.small.copyWith(color: p.inkMuted),
                );
              }
              return Column(
                children: items
                    .map((e) => _SosTile(
                          event: e,
                          onResolve: () async {
                            final me = ref.read(authProvider);
                            await ref
                                .read(extrasRepoProvider)
                                .resolveSos(e.id, userId: me?.id);
                            bumpRefresh(ref);
                          },
                        ))
                    .toList(),
              );
            },
          ),
        ],
      ),
    );
  }

  Future<void> _raise(BuildContext context, WidgetRef ref) async {
    final me = ref.read(authProvider);
    if (me == null) return;
    final message = await showDialog<String>(
      context: context,
      builder: (context) {
        final controller = TextEditingController();
        return AlertDialog(
          title: const Text('Raise SOS'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'This flags an emergency and creates a live share link.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                decoration: const InputDecoration(
                  labelText: 'What is happening? (optional)',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, controller.text.trim()),
              child: const Text('Raise SOS'),
            ),
          ],
        );
      },
    );
    if (message == null) return;
    try {
      final event = await ref
          .read(extrasRepoProvider)
          .raiseSos(message: message, userId: me.id);
      bumpRefresh(ref);
      if (context.mounted) {
        final contacts = ref.read(emergencyContactsProvider).valueOrNull ??
            const <EmergencyContact>[];
        _showShare(context, event, contacts);
      }
    } catch (e) {
      if (context.mounted) {
        HaiderToast.show(context, friendly(e),
            kind: HaiderStatusKind.danger);
      }
    }
  }

  void _showShare(
    BuildContext context,
    SosEvent event,
    List<EmergencyContact> contacts,
  ) {
    final link = apiBaseUrl.isEmpty
        ? event.shareToken
        : '$apiBaseUrl/sos/share.php?token=${event.shareToken}';
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Alert raised'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Share this live link with someone you trust:'),
            const SizedBox(height: 12),
            SelectableText(link, style: const TextStyle(fontSize: 13)),
            if (contacts.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text('Emergency contacts:'),
              const SizedBox(height: 4),
              ...contacts.map(
                (c) => Text(
                  '${c.name}${c.relation.isEmpty ? '' : ' (${c.relation})'} · ${c.phone}',
                  style: const TextStyle(fontSize: 13),
                ),
              ),
            ],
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
            onPressed: () async {
              await Share.share(
                'SOS - I need help. This is my live location: $link',
              );
              if (context.mounted) Navigator.pop(context);
            },
            child: const Text('Share'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}

class _SosTile extends StatelessWidget {
  const _SosTile({required this.event, required this.onResolve});

  final SosEvent event;
  final VoidCallback onResolve;

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    return Card(
      child: ListTile(
        leading: Icon(
          event.isResolved ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.exclamationmark_triangle_fill,
          color: event.isResolved
              ? HaiderStatus.of(HaiderStatusKind.success, p)
              : HaiderStatus.of(HaiderStatusKind.danger, p),
        ),
        title: Text(event.message.isEmpty ? 'SOS alert' : event.message),
        subtitle: Text(
          '${event.status} · ${event.createdAt.toString().split('.').first}',
        ),
        trailing: event.isResolved
            ? null
            : TextButton(onPressed: onResolve, child: const Text('Resolve')),
      ),
    );
  }
}

/// Trusted contacts saved for emergencies (max 5), shared with the SOS
/// share dialog so the live link reaches the right people.
class _EmergencyContacts extends ConsumerWidget {
  const _EmergencyContacts();

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final name = TextEditingController();
    final phone = TextEditingController();
    final relation = TextEditingController();
    final save = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add emergency contact'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Name'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Phone'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: relation,
              decoration: const InputDecoration(
                labelText: 'Relation (optional)',
                hintText: 'Mother, friend, brother',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (save != true) return;
    try {
      await ref.read(emergencyContactsProvider.notifier).add(
            name: name.text,
            phone: phone.text,
            relation: relation.text,
          );
      if (context.mounted) {
        HaiderToast.show(
          context,
          'Emergency contact saved.',
          kind: HaiderStatusKind.success,
        );
      }
    } catch (e) {
      if (context.mounted) {
        HaiderToast.show(context, friendly(e),
            kind: HaiderStatusKind.danger);
      }
    } finally {
      name.dispose();
      phone.dispose();
      relation.dispose();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.haider;
    final async = ref.watch(emergencyContactsProvider);
    final contacts = async.valueOrNull ?? const <EmergencyContact>[];
    final muted = HaiderText.small.copyWith(color: p.inkMuted);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(HaiderSpacing.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('Emergency contacts', style: HaiderText.title),
                ),
                TextButton(
                  onPressed:
                      contacts.length >= 5 ? null : () => _add(context, ref),
                  child: const Text('Add'),
                ),
              ],
            ),
            Text(
              'Trusted people you can send your live SOS link to.',
              style: muted,
            ),
            const SizedBox(height: HaiderSpacing.s8),
            if (async.isLoading && contacts.isEmpty)
              const Center(child: CircularProgressIndicator())
            else if (contacts.isEmpty)
              Text('No contacts saved yet.', style: muted)
            else
              ...contacts.map(
                (c) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    CupertinoIcons.person_crop_circle_fill,
                    color: p.primary,
                  ),
                  title: Text(c.name),
                  subtitle: Text(
                    [
                      if (c.relation.isNotEmpty) c.relation,
                      c.phone,
                    ].join(' · '),
                  ),
                  trailing: IconButton(
                    tooltip: 'Remove',
                    icon: const Icon(CupertinoIcons.delete),
                    onPressed: () => ref
                        .read(emergencyContactsProvider.notifier)
                        .remove(c.id),
                  ),
                ),
              ),
            if (contacts.length >= 5)
              Text('Maximum of 5 contacts.', style: muted),
          ],
        ),
      ),
    );
  }
}
