import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:haider_ui/haider_ui.dart';

import 'data/session_store.dart';
import 'models/models.dart';
import 'providers.dart';
import 'screens/admin.dart';
import 'screens/auth.dart';
import 'screens/chat.dart';
import 'screens/driver.dart';
import 'screens/extras.dart';
import 'screens/home.dart';
import 'screens/map.dart';
import 'screens/profile.dart';
import 'screens/ride_now.dart';
import 'screens/status.dart';
import 'theme/co_ride_theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Make the backend mode impossible to miss in logcat: a build without
  // --dart-define=API_BASE_URL runs on per-device demo data and can never
  // sync with another phone. The home screen also shows a "Demo mode" chip.
  debugPrint(
    apiBaseUrl.isEmpty
        ? 'CO-Ride starting in DEMO mode (no API_BASE_URL): data is local '
              'to this device only.'
        : 'CO-Ride starting in API mode: $apiBaseUrl',
  );
  // Restore the saved theme before the first frame, so the app never
  // flashes dark before switching to light.
  final light = await SessionStore().readLightTheme();
  runApp(
    ProviderScope(
      overrides: [lightThemeProvider.overrideWith((ref) => light)],
      child: const CoRideApp(),
    ),
  );
}

class CoRideApp extends ConsumerWidget {
  const CoRideApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final light = ref.watch(lightThemeProvider);
    final palette = light ? CoRidePalette.lightPalette : CoRidePalette.palette;
    return HaiderScope.palette(
      palette: palette,
      child: MaterialApp(
        title: 'Safar',
        debugShowCheckedModeBanner: false,
        theme: HaiderTheme.fromPalette(palette),
        initialRoute: '/',
        onGenerateRoute: (settings) {
          final args = settings.arguments;
          switch (settings.name) {
            case '/':
              return MaterialPageRoute(builder: (_) => const SplashScreen());
            case '/onboarding':
              return MaterialPageRoute(
                builder: (_) => const OnboardingScreen(),
              );
            case '/login':
              return MaterialPageRoute(builder: (_) => const LoginScreen());
            case '/signup':
              return MaterialPageRoute(builder: (_) => const SignupScreen());
            case '/profile-setup':
              return MaterialPageRoute(
                builder: (_) => const EditProfileScreen(isSetup: true),
              );
            case '/home':
              return MaterialPageRoute(builder: (_) => const HomeShell());
            case '/ride-now':
              return MaterialPageRoute(builder: (_) => const RideNowScreen());
            case '/post':
              return MaterialPageRoute(
                builder: (_) => PostStatusScreen(existing: args as RideStatus?),
              );
            case '/status':
              return MaterialPageRoute(
                builder: (_) => StatusDetailScreen(statusId: args as String),
              );
            case '/chat':
              return MaterialPageRoute(
                builder: (_) => ChatScreen(rideStatusId: args as String),
              );
            case '/edit-profile':
              return MaterialPageRoute(
                builder: (_) => const EditProfileScreen(),
              );
            case '/reviews':
            return MaterialPageRoute(
              builder: (_) => ReviewsScreen(userId: args as String),
            );
          case '/settings':
              return MaterialPageRoute(builder: (_) => const SettingsScreen());
            case '/report':
              return MaterialPageRoute(
                builder: (_) => ReportScreen(reportedUserId: args as String),
              );
            case '/rate':
              final pair = args as (String, String);
              return MaterialPageRoute(
                builder: (_) =>
                    RateReviewScreen(rideStatusId: pair.$1, toUserId: pair.$2),
              );
            case '/fare':
              return MaterialPageRoute(
                builder: (_) => FareEstimateScreen(
                  suggestedDistanceKm: args is double ? args : null,
                ),
              );
            case '/pay':
              final pay = args as (String?, String?, double?)?;
              return MaterialPageRoute(
                builder: (_) => PaymentScreen(
                  rideStatusId: pay?.$1,
                  payeeId: pay?.$2,
                  suggestedAmount: pay?.$3,
                ),
              );
            case '/wallet':
              return MaterialPageRoute(builder: (_) => const WalletScreen());
            case '/safety':
              return MaterialPageRoute(builder: (_) => const SafetyScreen());
            case '/driver':
              return MaterialPageRoute(builder: (_) => const DriverScreen());
            case '/earnings':
              return MaterialPageRoute(builder: (_) => const EarningsScreen());
            case '/admin':
              return MaterialPageRoute(builder: (_) => const AdminScreen());
            case '/map':
              final trip =
                  args
                      as (
                        String,
                        String,
                        String,
                        double?,
                        double?,
                        double?,
                        double?,
                      );
              return MaterialPageRoute(
                builder: (_) => MapScreen(
                  rideStatusId: trip.$1,
                  originText: trip.$2,
                  destinationText: trip.$3,
                  originLat: trip.$4,
                  originLng: trip.$5,
                  destinationLat: trip.$6,
                  destinationLng: trip.$7,
                ),
              );
            default:
              return MaterialPageRoute(builder: (_) => const SplashScreen());
          }
        },
      ),
    );
  }
}
