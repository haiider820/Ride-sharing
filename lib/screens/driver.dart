import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:haider_ui/haider_ui.dart';
import 'package:image_picker/image_picker.dart';

import '../models/models.dart';
import '../providers.dart';
import '../widgets/document_viewer.dart';
import '../widgets/upload_fill_button.dart';
import 'extras.dart' show friendly, money;
import '../widgets/pill.dart';

/// Driver onboarding and verification status.
class DriverScreen extends ConsumerWidget {
  const DriverScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.haider;
    final profile = ref.watch(driverProfileProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Driver centre')),
      body: profile.when(
        // Keep the application form alive while the profile reloads (for
        // example when the app resumes from the image picker).
        skipLoadingOnReload: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => HaiderErrorState(
          message: 'Could not load your driver profile.',
          onRetry: () => ref.invalidate(driverProfileProvider),
        ),
        data: (d) => ListView(
          padding: const EdgeInsets.all(HaiderSpacing.s16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(HaiderSpacing.s16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(CupertinoIcons.rosette, color: p.primary),
                        const SizedBox(width: HaiderSpacing.s8),
                        Expanded(
                          child: Text('Verification',
                              style: HaiderText.section),
                        ),
                        HaiderBadge(
                          label: d.driverStatus.label,
                          kind: switch (d.driverStatus) {
                            DriverStatus.approved => HaiderStatusKind.success,
                            DriverStatus.pending => HaiderStatusKind.warning,
                            DriverStatus.rejected => HaiderStatusKind.danger,
                            DriverStatus.none => HaiderStatusKind.neutral,
                          },
                          icon: CupertinoIcons.checkmark_shield_fill,
                        ),
                      ],
                    ),
                    const SizedBox(height: HaiderSpacing.s8),
                    Text(
                      switch (d.driverStatus) {
                        DriverStatus.approved =>
                          'You are verified. Accept requests and start earning.',
                        DriverStatus.pending =>
                          'Your documents are under review. You will be notified once approved.',
                        DriverStatus.rejected =>
                          'Your application was not approved. You can update your details and re-apply.',
                        DriverStatus.none =>
                          'Apply to drive, get verified, then start accepting ride requests.',
                      },
                      style: HaiderText.small.copyWith(color: p.inkMuted),
                    ),
                  ],
                ),
              ),
            ),
            if (d.driverStatus == DriverStatus.approved) ...[
              const SizedBox(height: HaiderSpacing.s16),
              _StatRow(
                children: [
                  _Stat(label: 'Today', value: money(d.earningsToday)),
                  _Stat(label: 'This week', value: money(d.earningsWeek)),
                  _Stat(label: 'Trips', value: '${d.tripsCompleted}'),
                ],
              ),
              const SizedBox(height: HaiderSpacing.s16),
              Pill(
                label: 'Open earnings dashboard',
                icon: CupertinoIcons.chart_bar,
                onPressed: () => Navigator.pushNamed(context, '/earnings'),
              ),
            ] else if (d.driverStatus == DriverStatus.pending) ...[
              const SizedBox(height: HaiderSpacing.s16),
              _PendingReviewCard(
                idDocumentUrl: d.idDocumentUrl,
                licenseDocumentUrl: d.licenseDocumentUrl,
                onRefresh: () {
                  ref.invalidate(driverProfileProvider);
                  ref.read(authProvider.notifier).refresh();
                },
              ),
            ] else ...[
              const SizedBox(height: HaiderSpacing.s24),
              _DriverApplyForm(existing: d),
            ],
          ],
        ),
      ),
    );
  }
}

class _DriverApplyForm extends ConsumerStatefulWidget {
  const _DriverApplyForm({required this.existing});

  final DriverProfile existing;

  @override
  ConsumerState<_DriverApplyForm> createState() => _DriverApplyFormState();
}

class _DriverApplyFormState extends ConsumerState<_DriverApplyForm> {
  String _vehicleType = 'car';
  late final TextEditingController _model;
  late final TextEditingController _license;
  String? _idDocUrl;
  String? _licenceDocUrl;
  double? _idProgress;
  double? _licenceProgress;
  String? _error;
  bool _busy = false;
  bool _submitted = false;

  @override
  void initState() {
    super.initState();
    _vehicleType = widget.existing.vehicleType;
    _model = TextEditingController(text: widget.existing.vehicleModel ?? '');
    _license = TextEditingController(text: widget.existing.licenseNumber ?? '');
    _idDocUrl = widget.existing.idDocumentUrl;
    _licenceDocUrl = widget.existing.licenseDocumentUrl;
  }

  @override
  void dispose() {
    _model.dispose();
    _license.dispose();
    super.dispose();
  }

  Future<void> _uploadDocument(String kind) async {
    final isId = kind == 'driver_id';
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        imageQuality: 85,
      );
      if (picked == null) return;
      setState(() {
        if (isId) {
          _idProgress = 0;
        } else {
          _licenceProgress = 0;
        }
        _error = null;
      });
      final url = await ref.read(extrasRepoProvider).uploadDriverDocument(
            picked.path,
            kind,
            onProgress: (progress) {
              if (!mounted) return;
              setState(() {
                if (isId) {
                  _idProgress = progress;
                } else {
                  _licenceProgress = progress;
                }
              });
            },
          );
      if (mounted) {
        setState(() {
          if (isId) {
            _idDocUrl = url;
          } else {
            _licenceDocUrl = url;
          }
        });
        HaiderToast.show(
          context,
          isId
              ? 'ID document uploaded'
              : 'Licence document uploaded',
          kind: HaiderStatusKind.success,
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = friendly(e));
    } finally {
      if (mounted) {
        setState(() {
          if (isId) {
            _idProgress = null;
          } else {
            _licenceProgress = null;
          }
        });
      }
    }
  }

  Future<void> _submit() async {
    final me = ref.read(authProvider);
    if (me == null) return;
    if (_model.text.trim().length < 2 || _license.text.trim().length < 2) {
      setState(() => _error = 'Enter your vehicle and licence details.');
      return;
    }
    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      await ref.read(extrasRepoProvider).applyDriver(
            vehicleType: _vehicleType,
            vehicleModel: _model.text.trim(),
            licenseNumber: _license.text.trim(),
            idDocumentUrl: _idDocUrl,
            licenseDocumentUrl: _licenceDocUrl,
            userId: me.id,
          );
      // The account now carries the vehicle + pending status, and the
      // driver page switches to the review card (never back to the form).
      await ref.read(authProvider.notifier).refresh();
      ref.invalidate(driverProfileProvider);
      bumpRefresh(ref);
      if (mounted) {
        setState(() => _submitted = true);
        HaiderToast.show(context, 'Application submitted for review',
            kind: HaiderStatusKind.success);
      }
    } catch (e) {
      if (mounted) setState(() => _error = friendly(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    if (_submitted) {
      return _PendingReviewCard(
        idDocumentUrl: _idDocUrl,
        licenseDocumentUrl: _licenceDocUrl,
        onRefresh: () => ref.invalidate(driverProfileProvider),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Application', style: HaiderText.section),
        const SizedBox(height: HaiderSpacing.s8),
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
              selected: _vehicleType == e.$1,
              onSelected: (_) => setState(() => _vehicleType = e.$1),
            );
          }).toList(),
        ),
        const SizedBox(height: HaiderSpacing.s16),
        HaiderTextField(
          label: 'Vehicle model',
          hint: 'Toyota Corolla',
          controller: _model,
        ),
        const SizedBox(height: HaiderSpacing.s16),
        HaiderTextField(
          label: 'Licence number',
          hint: 'LHR-12345',
          controller: _license,
        ),
        const SizedBox(height: HaiderSpacing.s16),
        UploadFillButton(
          label: _idDocUrl == null
              ? 'Upload ID document'
              : 'ID document uploaded â€” replace',
          icon: CupertinoIcons.rosette,
          progress: _idProgress,
          onPressed:
              _idProgress == null ? () => _uploadDocument('driver_id') : null,
        ),
        const SizedBox(height: HaiderSpacing.s8),
        UploadFillButton(
          label: _licenceDocUrl == null
              ? 'Upload licence document'
              : 'Licence document uploaded â€” replace',
          icon: CupertinoIcons.creditcard,
          progress: _licenceProgress,
          onPressed: _licenceProgress == null
              ? () => _uploadDocument('driver_licence')
              : null,
        ),
        const SizedBox(height: HaiderSpacing.s8),
        Text(
          'The safety team reviews documents before approval.',
          style: HaiderText.small.copyWith(color: p.inkMuted),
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
          label: widget.existing.driverStatus == DriverStatus.rejected
              ? 'Re-apply'
              : 'Submit application',
          loading: _busy,
          onPressed: _busy ? null : _submit,
        ),
      ],
    );
  }
}

/// Shown while an application is under review (and right after submit), so
/// the form can never look like the tap did nothing.
class _PendingReviewCard extends StatelessWidget {
  const _PendingReviewCard({
    required this.idDocumentUrl,
    required this.licenseDocumentUrl,
    required this.onRefresh,
  });

  final String? idDocumentUrl;
  final String? licenseDocumentUrl;
  final VoidCallback onRefresh;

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
                Icon(CupertinoIcons.clock, color: p.primary),
                const SizedBox(width: HaiderSpacing.s8),
                Expanded(
                  child: Text('Application submitted',
                      style: HaiderText.section),
                ),
              ],
            ),
            const SizedBox(height: HaiderSpacing.s8),
            Text(
              'Your documents are with the safety team. You can keep using '
              'Safar while the review is in progress.',
              style: HaiderText.small.copyWith(color: p.inkMuted),
            ),
            if (idDocumentUrl != null || licenseDocumentUrl != null) ...[
              const SizedBox(height: HaiderSpacing.s12),
              Text('Uploaded documents',
                  style: HaiderText.label.copyWith(color: p.ink)),
              const SizedBox(height: HaiderSpacing.s8),
              Wrap(
                spacing: HaiderSpacing.s8,
                runSpacing: HaiderSpacing.s8,
                children: [
                  if (idDocumentUrl != null)
                    Pill.secondary(
                      label: 'View ID document',
                      icon: CupertinoIcons.rosette,
                      expand: false,
                      onPressed: () => openDocument(
                        context,
                        path: idDocumentUrl!,
                        title: 'ID document',
                      ),
                    ),
                  if (licenseDocumentUrl != null)
                    Pill.secondary(
                      label: 'View licence',
                      icon: CupertinoIcons.creditcard,
                      expand: false,
                      onPressed: () => openDocument(
                        context,
                        path: licenseDocumentUrl!,
                        title: 'Licence document',
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: HaiderSpacing.s12),
            Pill.ghost(
              label: 'Refresh review status',
              icon: CupertinoIcons.arrow_clockwise,
              onPressed: onRefresh,
            ),
          ],
        ),
      ),
    );
  }
}

/// Earnings dashboard: daily/weekly payouts, commission and trip breakdown.
class EarningsScreen extends ConsumerWidget {
  const EarningsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.haider;
    final earnings = ref.watch(earningsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Earnings')),
      body: earnings.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => HaiderErrorState(
          message: 'Could not load earnings.',
          onRetry: () => ref.invalidate(earningsProvider),
        ),
        data: (e) => ListView(
          padding: const EdgeInsets.all(HaiderSpacing.s16),
          children: [
            _StatRow(
              children: [
                _Stat(label: 'Today', value: money(e.today)),
                _Stat(label: 'This week', value: money(e.week)),
                _Stat(label: 'All time', value: money(e.total)),
              ],
            ),
            const SizedBox(height: HaiderSpacing.s16),
            Card(
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(CupertinoIcons.arrow_branch, color: p.primary),
                    title: const Text('Trips completed'),
                    trailing: Text('${e.tripsCompleted}',
                        style: HaiderText.section),
                  ),
                  ListTile(
                    leading: Icon(CupertinoIcons.percent, color: p.primary),
                    title: const Text('Commission paid'),
                    trailing: Text(money(e.commissionPaid),
                        style: HaiderText.section),
                  ),
                ],
              ),
            ),
            const SizedBox(height: HaiderSpacing.s24),
            Text('Recent payouts', style: HaiderText.section),
            const SizedBox(height: HaiderSpacing.s8),
            if (e.recent.isEmpty)
              Text(
                'No payouts yet. Complete a trip to see it here.',
                style: HaiderText.small.copyWith(color: p.inkMuted),
              )
            else
              ...e.recent.map(
                (payment) => Card(
                  child: ListTile(
                    leading: Icon(CupertinoIcons.doc_text, color: p.primary),
                    title: Text(money(payment.total)),
                    subtitle: Text(
                      '${payment.method.label} Â· commission ${money(payment.commission)}',
                    ),
                    trailing: HaiderBadge(
                      label: payment.reference.isEmpty
                          ? payment.status
                          : payment.reference,
                      kind: HaiderStatusKind.success,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _StatRow extends StatelessWidget {
  const _StatRow({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < children.length; i++) ...[
          Expanded(child: children[i]),
          if (i != children.length - 1) const SizedBox(width: HaiderSpacing.s8),
        ],
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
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
          Text(label, style: HaiderText.small.copyWith(color: p.inkMuted)),
          const SizedBox(height: HaiderSpacing.s4),
          Text(value, style: HaiderText.section),
        ],
      ),
    );
  }
}
