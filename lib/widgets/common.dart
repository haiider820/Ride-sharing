import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:haider_ui/haider_ui.dart';

import '../core/security.dart';
import '../models/models.dart';
import '../providers.dart';
import 'user_photo.dart';

String formatDeparture(DateTime dt) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(dt.year, dt.month, dt.day);
  final diff = day.difference(today).inDays;
  final dayLabel = switch (diff) {
    0 => 'Today',
    1 => 'Tomorrow',
    _ => '${dt.day}/${dt.month}/${dt.year}',
  };
  final hour = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
  final ampm = dt.hour < 12 ? 'AM' : 'PM';
  final minute = dt.minute.toString().padLeft(2, '0');
  return '$dayLabel, $hour:$minute $ampm';
}

String timeAgo(DateTime dt) {
  final diff = DateTime.now().difference(dt);
  if (diff.inMinutes < 1) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
  if (diff.inHours < 24) return '${diff.inHours} h ago';
  return '${diff.inDays} d ago';
}

/// Avatar for a user: their uploaded photo when available, initials
/// otherwise. Photos are fetched only for paths uploaded to our own API.
class UserAvatar extends StatelessWidget {
  const UserAvatar({super.key, required this.user, this.size = 40});

  final AppUser user;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    final initials = user.name
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .take(2)
        .map((w) => w[0].toUpperCase())
        .join();
    final initialsFace = Text(
      initials.isEmpty ? '?' : initials,
      style: HaiderText.section.copyWith(color: p.primary),
    );

    Widget face = initialsFace;
    final photo = user.photoUrl ?? '';
    if (photo.startsWith('/photos/') && apiBaseUrl.isNotEmpty) {
      face = FutureBuilder<Uint8List?>(
        future: loadUserPhoto(photo),
        builder: (context, snap) {
          final bytes = snap.data;
          if (bytes == null) return initialsFace;
          return ClipOval(
            child: Image.memory(
              bytes,
              width: size,
              height: size,
              fit: BoxFit.cover,
              gaplessPlayback: true,
            ),
          );
        },
      );
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: p.primarySoft,
        borderRadius: BorderRadius.circular(size / 2),
        border: Border.all(color: p.border),
      ),
      alignment: Alignment.center,
      child: face,
    );
  }
}

/// One live status in the feed. Shows the general area only, the poster's
/// masked identity, spots left and fare-split — never an exact address or
/// a phone number. Row tap is the only action (Rule 12: no buttons in rows).
class StatusCard extends StatelessWidget {
  const StatusCard({
    super.key,
    required this.status,
    required this.poster,
    required this.onTap,
  });

  final RideStatus status;
  final AppUser poster;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    final spots = status.spotsLeft;
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(HaiderRadius.r16),
        child: Padding(
          padding: const EdgeInsets.all(HaiderSpacing.s16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Ride Share badge: every status card carries it at the top,
              // icon + word, never emoji — instantly recognisable as this
              // post type (postType leaves room for later post types).
              Row(
                children: [
                  HaiderBadge(
                    label: status.postType.label,
                    kind: HaiderStatusKind.info,
                    icon: CupertinoIcons.car_fill,
                  ),
                  if (status.isRoundTrip) ...[
                    const SizedBox(width: HaiderSpacing.s4),
                    const HaiderBadge(
                      label: 'Round trip',
                      kind: HaiderStatusKind.info,
                      icon: CupertinoIcons.arrow_uturn_left,
                    ),
                  ],
                  const Spacer(),
                  HaiderBadge(
                    label: spots > 0 ? '$spots spot${spots == 1 ? '' : 's'} left' : 'Full',
                    kind: spots > 0
                        ? HaiderStatusKind.success
                        : HaiderStatusKind.neutral,
                    icon: CupertinoIcons.person_fill,
                  ),
                ],
              ),
              const SizedBox(height: HaiderSpacing.s12),
              Row(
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
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (poster.isVerified) ...[
                              const SizedBox(width: HaiderSpacing.s4),
                              Icon(
                                CupertinoIcons.checkmark_seal_fill,
                                size: 16,
                                color: p.primary,
                                semanticLabel: 'Verified user',
                              ),
                            ],
                          ],
                        ),
                        Text(
                          poster.ratingCount > 0
                              ? '${poster.rating.toStringAsFixed(1)} · ${poster.tripCount} trips'
                              : 'New traveller',
                          style: HaiderText.muted.copyWith(
                            color: p.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: HaiderSpacing.s16),
              // iOS route timeline: pickup dot, connector, drop-off dot.
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Column(
                      children: [
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: p.primary,
                          ),
                        ),
                        Container(width: 2, height: 40, color: p.border),
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: p.accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: HaiderSpacing.s12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Pickup',
                          style: HaiderText.label.copyWith(color: p.inkMuted),
                        ),
                        Text(
                          status.originText,
                          style: HaiderText.body.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: HaiderSpacing.s12),
                        Text(
                          'Drop-off',
                          style: HaiderText.label.copyWith(color: p.inkMuted),
                        ),
                        Text(
                          status.destinationText,
                          style: HaiderText.body,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: HaiderSpacing.s8),
              Row(
                children: [
                  Icon(CupertinoIcons.clock,
                      size: 20, color: p.inkMuted),
                  const SizedBox(width: HaiderSpacing.s8),
                  Text(
                    formatDeparture(status.departureTime),
                    style: HaiderText.body,
                  ),
                  const Spacer(),
                  // The price is part of the decision: always on the card.
                  if (status.askedFare != null ||
                      status.estimatedFare != null)
                    Text(
                      'Rs ${(status.askedFare ?? status.estimatedFare)!.toStringAsFixed(0)}',
                      style: HaiderText.section.copyWith(
                        color: p.ink,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                      ),
                    ),
                ],
              ),
              if (status.notes.isNotEmpty) ...[
                const SizedBox(height: HaiderSpacing.s8),
                Text(
                  status.notes,
                  style: HaiderText.small.copyWith(color: p.inkMuted),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
              const SizedBox(height: HaiderSpacing.s12),
              Wrap(
                spacing: HaiderSpacing.s8,
                runSpacing: HaiderSpacing.s8,
                children: [
                  // Package OK indicator (icon + text, no emoji): this
                  // poster is also willing to carry a package.
                  if (status.acceptsPackage)
                    HaiderBadge(
                      label: 'Package OK',
                      kind: HaiderStatusKind.info,
                      icon: CupertinoIcons.cube_box,
                    ),
                  if (status.hasVehicle)
                    HaiderBadge(
                      label: status.vehicleDetails ?? 'Has vehicle',
                      kind: HaiderStatusKind.info,
                      icon: CupertinoIcons.car_fill,
                    ),
                  if (status.fareSplit)
                    HaiderBadge(
                      label: 'Fare split',
                      kind: HaiderStatusKind.info,
                      icon: CupertinoIcons.creditcard,
                    ),
                  if (status.genderPreference != GenderPreference.any)
                    HaiderBadge(
                      label: status.genderPreference.label,
                      kind: HaiderStatusKind.neutral,
                      icon: CupertinoIcons.person_2_fill,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Phone shown masked everywhere except an accepted chat.
class MaskedPhone extends StatelessWidget {
  const MaskedPhone({super.key, required this.phone});

  final String phone;

  @override
  Widget build(BuildContext context) {
    return Text(
      maskPhone(phone),
      style: HaiderText.small.copyWith(color: context.haider.inkMuted),
    );
  }
}
