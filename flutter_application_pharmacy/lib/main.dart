import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'main_screen.dart';
import 'models/user_model.dart';
import 'screens/auth/supabase_signin_screen.dart';
import 'services/sensor/heart_rate_sensor_service.dart';
import 'services/session_prefs.dart';
import 'services/supabase_service.dart';
import 'theme/app_theme.dart';
import 'widgets/medway_ui.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize Supabase and restore persisted demo/tab preferences before first paint
  try {
    await Future.wait([
      SupabaseService.initialize(),
      SessionPrefs.load(),
    ]);
  } catch (e, stack) {
    debugPrint('[MedWay] Startup initialization error: $e\n$stack');
    await SessionPrefs.load();
  }

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => UserModel()),
        ChangeNotifierProvider.value(value: heartRateSensorService),
      ],
      child: MaterialApp(
        title: 'MedWay — Cardiac Monitoring & Clinical AI',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        home: const AuthGate(),
      ),
    );
  }
}

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    if (SupabaseService.initializationError != null) {
      final errorMsg = SupabaseService.initializationError.toString();
      return Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24.0),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: HoverCard(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const MedWayBrandMark(),
                      const SizedBox(height: 24),
                      Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: AppColors.destructiveSoft,
                          shape: BoxShape.circle,
                          border: Border.all(color: AppColors.destructiveBorder),
                        ),
                        child: const Icon(
                          Icons.cloud_off_rounded,
                          size: 26,
                          color: AppColors.destructive,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'Backend Initialization Failed',
                        textAlign: TextAlign.center,
                        style: AppTypography.heading(size: 22, weight: FontWeight.w600),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        errorMsg.replaceAll('Exception: ', ''),
                        textAlign: TextAlign.center,
                        style: AppTypography.body(size: 13.5, color: AppColors.muted),
                      ),
                      const SizedBox(height: 24),
                      PillButton(
                        label: 'Retry Connection',
                        icon: Icons.refresh_rounded,
                        variant: PillButtonVariant.ink,
                        onPressed: () {
                          SupabaseService.initialize().then((_) {
                            if (context.mounted) {
                              Navigator.of(context).pushReplacement(
                                MaterialPageRoute(builder: (_) => const AuthGate()),
                              );
                            }
                          }).catchError((e) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Retry failed: $e')),
                              );
                            }
                          });
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final supabaseUser = supabaseService.currentUser;
    if (supabaseUser != null) {
      final name = supabaseUser.userMetadata?['full_name'] ??
          supabaseUser.email?.split('@')[0] ??
          'Patient';
      return MainScreen(
        userName: name,
        initialIndex: SessionPrefs.lastTabIndex,
      );
    }

    if (SessionPrefs.isDemoMode) {
      return MainScreen(
        userName: SessionPrefs.demoUserName,
        initialIndex: SessionPrefs.lastTabIndex,
      );
    }

    return const SupabaseSignInScreen();
  }
}
