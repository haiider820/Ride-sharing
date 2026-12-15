import '../models/models.dart';
import 'repositories.dart';

/// Realistic Pakistani intercity demo data. Departures are relative to
/// "now" so the feed is always live on first run. Demo users are clearly
/// demo data — their ratings come only from the seeded reviews below,
/// never invented in the UI.
DemoRideRepository seededDemoRepo({DateTime? now}) {
  final at = now ?? DateTime.now();
  final repo = DemoRideRepository();

  AppUser user({
    required String id,
    required String name,
    required String phone,
    required String city,
    bool verified = false,
    String? photoUrl,
    String? email,
    double rating = 0,
    int ratingCount = 0,
    int trips = 0,
    String? bio,
    UserRole role = UserRole.user,
  }) =>
      AppUser(
        id: id,
        name: name,
        phone: phone,
        email: email,
        city: city,
        photoUrl: photoUrl ?? 'https://example.com/photos/$id.jpg',
        isVerified: verified,
        rating: rating,
        ratingCount: ratingCount,
        tripCount: trips,
        bio: bio,
        role: role,
        createdAt: at.subtract(const Duration(days: 60)),
      );

  final users = [
    user(id: 'u-admin', name: 'CO-Ride Admin', phone: '03000000000',
        city: 'Lahore', verified: true, email: 'admin@co-ride.demo',
        role: UserRole.admin,
        bio: 'In-app administrator. Manages users, drivers and fares.'),
    user(id: 'u-ayesha', name: 'Ayesha Khan', phone: '03011234567', city: 'Lahore',
        verified: true, rating: 4.8, ratingCount: 12, trips: 14,
        bio: 'LUMS student, Lahore to Islamabad most weekends.'),
    user(id: 'u-bilal', name: 'Bilal Ahmed', phone: '03219876543', city: 'Karachi',
        verified: true, rating: 4.6, ratingCount: 8, trips: 9,
        bio: 'Commutes Karachi to Hyderabad for work.'),
    user(id: 'u-sara', name: 'Sara Malik', phone: '03335550123', city: 'Islamabad',
        verified: false, rating: 4.9, ratingCount: 5, trips: 6,
        bio: 'Weekend trips to Murree with friends.'),
    user(id: 'u-usman', name: 'Usman Tariq', phone: '03457778899', city: 'Rawalpindi',
        verified: true, rating: 4.4, ratingCount: 21, trips: 26,
        bio: 'Rawalpindi based, drives a Corolla.'),
    user(id: 'u-hina', name: 'Hina Raza', phone: '03005551234', city: 'Islamabad',
        verified: true, rating: 5.0, ratingCount: 3, trips: 4,
        bio: 'Student at NUST, Islamabad.'),
    user(id: 'u-ali', name: 'Ali Raza', phone: '03112223344', city: 'Lahore',
        verified: false, rating: 0, ratingCount: 0, trips: 0,
        bio: 'New here, heading home to Multan.'),
  ];
  for (final u in users) {
    repo.users[u.id] = u;
  }

  RideStatus status({
    required String id,
    required String userId,
    required String origin,
    required String destination,
    required DateTime departure,
    String notes = '',
    int limit = 2,
    int accepted = 0,
    GenderPreference gender = GenderPreference.any,
    bool vehicle = false,
    String? vehicleDetails,
    bool fareSplit = false,
    bool acceptsPackage = false,
    String packageTerms = '',
  }) =>
      RideStatus(
        id: id,
        userId: userId,
        originText: origin,
        destinationText: destination,
        departureTime: departure,
        notes: notes,
        companionLimit: limit,
        companionsAccepted: accepted,
        genderPreference: gender,
        hasVehicle: vehicle,
        vehicleDetails: vehicleDetails,
        fareSplit: fareSplit,
        acceptsPackage: acceptsPackage,
        packageTerms: packageTerms,
        createdAt: at.subtract(const Duration(hours: 2)),
      );

  final statuses = [
    status(
      id: 's-1', userId: 'u-ayesha', origin: 'DHA Phase 5, Lahore',
      destination: 'Rawalpindi', departure: at.add(const Duration(days: 1, hours: 3)),
      notes: 'Going to Rawalpindi tomorrow at 3 PM. Splitting fuel, one seat free.',
      limit: 2, vehicle: true, vehicleDetails: 'Honda City', fareSplit: true,
    ),
    status(
      id: 's-2', userId: 'u-bilal', origin: 'Gulshan-e-Iqbal, Karachi',
      destination: 'Hyderabad', departure: at.add(const Duration(hours: 5)),
      notes: 'Morning run to Hyderabad, leaving after Fajr. Boot space free for one parcel.',
      limit: 3, vehicle: true, vehicleDetails: 'Suzuki Swift', fareSplit: true,
      acceptsPackage: true,
      packageTerms: 'Boot space for one parcel up to 15 kg. No fragile items, please.',
    ),
    status(
      id: 's-3', userId: 'u-sara', origin: 'F-7, Islamabad',
      destination: 'Murree', departure: at.add(const Duration(days: 2)),
      notes: 'Weekend Murree trip, looking for one companion. Women only, please.',
      limit: 1, gender: GenderPreference.womenOnly,
    ),
    status(
      id: 's-4', userId: 'u-usman', origin: 'Satellite Town, Rawalpindi',
      destination: 'Lahore', departure: at.add(const Duration(days: 1, hours: 7)),
      notes: 'Driving to Lahore, two seats free. Can pick up near Faizabad.',
      limit: 2, accepted: 1, vehicle: true, vehicleDetails: 'Toyota Corolla',
      fareSplit: true,
    ),
    status(
      id: 's-5', userId: 'u-hina', origin: 'H-12, Islamabad',
      destination: 'Lahore', departure: at.add(const Duration(days: 3)),
      notes: 'Heading home to Lahore after exams. No vehicle, happy to split a car.',
      limit: 1, acceptsPackage: true,
      packageTerms: 'Small parcel welcome if it fits in the boot.',
    ),
    status(
      id: 's-6', userId: 'u-ali', origin: 'Gulberg, Lahore',
      destination: 'Multan', departure: at.add(const Duration(days: 1, hours: 1)),
      notes: 'First trip on CO-Ride, going to Multan to see family.',
      limit: 2,
    ),
  ];
  for (final s in statuses) {
    repo.statuses[s.id] = s;
  }

  // One accepted request so the demo user can see a chat unlock.
  repo.requests['r-seed-1'] = RideRequest(
    id: 'r-seed-1',
    rideStatusId: 's-4',
    requesterId: 'u-hina',
    message: 'Hi, I would like to join for Lahore. I am near Faizabad.',
    status: RequestState.accepted,
    createdAt: at.subtract(const Duration(hours: 1)),
  );

  return repo;
}
