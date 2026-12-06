import 'package:flutter/material.dart';
import '../../main_screen.dart';
import '../../services/session_prefs.dart';
import '../../services/supabase_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/medway_ui.dart';
import 'forgot_password_screen.dart';
import 'supabase_signup_screen.dart';

class SupabaseSignInScreen extends StatefulWidget {
  const SupabaseSignInScreen({super.key});

  @override
  State<SupabaseSignInScreen> createState() => _SupabaseSignInScreenState();
}

class _SupabaseSignInScreenState extends State<SupabaseSignInScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _obscurePassword = true;
  bool _isLoading = false;
  String? _errorMessage;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _handleSignIn() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final res = await supabaseService.signInWithEmail(
        email: _emailController.text.trim(),
        password: _passwordController.text,
      );

      if (mounted && res?.user != null) {
        await SessionPrefs.setDemoMode(false);
        final profile = await supabaseService.getUserProfile(res!.user!.id);
        final name = profile?['full_name'] ??
            profile?['username'] ??
            _emailController.text.split('@')[0];

        if (!mounted) return;
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => MainScreen(userName: name),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString().replaceAll('Exception:', '').trim();
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthSplitShell(
      form: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: 28,
              height: 1.5,
              alignment: Alignment.centerLeft,
              color: AppColors.accent,
            ),
            const SizedBox(height: 6),
            Text(
              'PATIENT PORTAL',
              style: AppTypography.heading(
                size: 11,
                weight: FontWeight.w600,
                color: AppColors.accent,
                letterSpacing: 2.2,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Welcome to MedWay',
              style: AppTypography.heading(
                size: 30,
                weight: FontWeight.w600,
                letterSpacing: -0.7,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Continuous heart monitoring & clinical AI guidance',
              style: AppTypography.body(size: 14, color: AppColors.muted),
            ),
            const SizedBox(height: 28),
            if (_errorMessage != null)
              Container(
                padding: const EdgeInsets.all(12),
                margin: const EdgeInsets.only(bottom: 18),
                decoration: BoxDecoration(
                  color: AppColors.destructiveSoft,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.destructiveBorder),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      color: AppColors.destructive,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _errorMessage!,
                        style: AppTypography.body(
                          size: 13,
                          color: AppColors.destructive,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            TextFormField(
              controller: _emailController,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: 'Username or Email',
                hintText: 'e.g. mihir or mihir@medway.ai',
                prefixIcon: Icon(Icons.person_outline_rounded),
              ),
              validator: (v) {
                if (v == null || v.trim().isEmpty) {
                  return 'Please enter your username or email';
                }
                final val = v.trim();
                if (val.contains('@')) {
                  if (!val.contains('.')) return 'Please enter a valid email';
                } else if (val.length < 3 || val.contains(' ')) {
                  return 'Username must be at least 3 characters without spaces';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _passwordController,
              obscureText: _obscurePassword,
              decoration: InputDecoration(
                labelText: 'Password',
                prefixIcon: const Icon(Icons.lock_outline_rounded),
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                  ),
                  onPressed: () =>
                      setState(() => _obscurePassword = !_obscurePassword),
                ),
              ),
              validator: (v) {
                if (v == null || v.isEmpty) return 'Please enter your password';
                if (v.length < 6) return 'Password must be at least 6 characters';
                return null;
              },
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const ForgotPasswordScreen(),
                    ),
                  );
                },
                child: Text(
                  'Forgot Password?',
                  style: AppTypography.body(
                    size: 13,
                    weight: FontWeight.w600,
                    color: AppColors.muted,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            PillButton(
              label: 'Sign In',
              variant: PillButtonVariant.ink,
              fullWidth: true,
              loading: _isLoading,
              onPressed: _isLoading ? null : _handleSignIn,
            ),
            const SizedBox(height: 12),
            PillButton(
              label: 'Explore in Demo / Preview Mode',
              icon: Icons.play_arrow_rounded,
              variant: PillButtonVariant.outline,
              fullWidth: true,
              onPressed: () async {
                await SessionPrefs.setDemoMode(true, userName: 'Demo Patient');
                if (!context.mounted) return;
                Navigator.of(context).pushReplacement(
                  MaterialPageRoute(
                    builder: (_) => const MainScreen(userName: 'Demo Patient'),
                  ),
                );
              },
            ),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  "Don't have an account? ",
                  style: AppTypography.body(size: 13.5, color: AppColors.muted),
                ),
                GestureDetector(
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const SupabaseSignUpScreen(),
                      ),
                    );
                  },
                  child: Text(
                    'Register',
                    style: AppTypography.body(
                      size: 13.5,
                      weight: FontWeight.w700,
                      color: AppColors.accentStrong,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
