import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'main_screen.dart';
import 'models/user_model.dart';
import 'screens/auth/supabase_signin_screen.dart';
import 'services/sensor/heart_rate_sensor_service.dart';
import 'services/supabase_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 1. Initialize Supabase exclusively
  try {
    await SupabaseService.initialize();
  } catch (e, stack) {
    debugPrint('[MedWay] Supabase initialization failed during startup: $e\n$stack');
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
        title: 'MedWay Healthcare Monitoring',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF2B6CB0),
            primary: const Color(0xFF2B6CB0),
            surface: Colors.white,
          ),
          appBarTheme: const AppBarTheme(
            backgroundColor: Colors.white,
            foregroundColor: Color(0xFF1A365D),
            elevation: 0.5,
          ),
        ),
        home: const AuthGate(),
      ),
    );
  }
}

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    // 1. Explicitly check if Supabase initialization encountered an error
    if (SupabaseService.initializationError != null) {
      final errorMsg = SupabaseService.initializationError.toString();
      return Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24.0),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.cloud_off_rounded, size: 64, color: Colors.redAccent),
                  const SizedBox(height: 16),
                  const Text(
                    'Backend Initialization Failed',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF1A365D),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    errorMsg.replaceAll('Exception: ', ''),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.black87, fontSize: 14),
                  ),
                  const SizedBox(height: 24),
                  ElevatedButton.icon(
                    onPressed: () {
                      SupabaseService.initialize().then((_) {
                        Navigator.of(context).pushReplacement(
                          MaterialPageRoute(builder: (_) => const AuthGate()),
                        );
                      }).catchError((e) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Retry failed: $e')),
                        );
                      });
                    },
                    icon: const Icon(Icons.refresh),
                    label: const Text('Retry Connection'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF2B6CB0),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    // 2. Check Supabase Auth session exclusively
    final supabaseUser = supabaseService.currentUser;
    if (supabaseUser != null) {
      final name = supabaseUser.userMetadata?['full_name'] ??
          supabaseUser.email?.split('@')[0] ??
          'Patient';
      return MainScreen(userName: name);
    }

    // 3. Unauthenticated: Route to modern Supabase Sign In screen
    return const SupabaseSignInScreen();
  }
}
