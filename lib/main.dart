import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:haider_ui/haider_ui.dart';

import 'models/models.dart';
import 'screens/auth.dart';
import 'screens/chat.dart';
import 'screens/home.dart';
import 'screens/profile.dart';
import 'screens/status.dart';
import 'theme/co_ride_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    ProviderScope(
      child: HaiderScope.palette(
        palette: CoRidePalette.palette,
        child: const CoRideApp(),
      ),
    ),
  );
}

class CoRideApp extends StatelessWidget {
  const CoRideApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CO-Ride',
      debugShowCheckedModeBanner: false,
      theme: CoRidePalette.theme,
      initialRoute: '/',
      onGenerateRoute: (settings) {
        final args = settings.arguments;
        switch (settings.name) {
          case '/':
            return MaterialPageRoute(builder: (_) => const SplashScreen());
          case '/onboarding':
            return MaterialPageRoute(builder: (_) => const OnboardingScreen());
          case '/login':
            return MaterialPageRoute(builder: (_) => const PhoneLoginScreen());
          case '/otp':
            return MaterialPageRoute(
              builder: (_) => OtpScreen(phone: args as String? ?? ''),
            );
          case '/profile-setup':
            return MaterialPageRoute(
              builder: (_) => const EditProfileScreen(isSetup: true),
            );
          case '/home':
            return MaterialPageRoute(builder: (_) => const HomeShell());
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
          case '/settings':
            return MaterialPageRoute(builder: (_) => const SettingsScreen());
          case '/report':
            return MaterialPageRoute(
              builder: (_) => ReportScreen(reportedUserId: args as String),
            );
          case '/rate':
            final pair = args as (String, String);
            return MaterialPageRoute(
              builder: (_) => RateReviewScreen(
                rideStatusId: pair.$1,
                toUserId: pair.$2,
              ),
            );
          default:
            return MaterialPageRoute(builder: (_) => const SplashScreen());
        }
      },
    );
  }
}
