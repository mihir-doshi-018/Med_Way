import 'package:flutter/material.dart';
import '../../services/supabase_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/medway_ui.dart';

class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();

  bool _isLoading = false;
  bool _emailSent = false;
  String? _errorMessage;

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _handleReset() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      await supabaseService.resetPasswordForEmail(_emailController.text.trim());
      if (mounted) {
        setState(() => _emailSent = true);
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
      onBack: () => Navigator.of(context).pop(),
      form: _emailSent
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  width: 52,
                  height: 52,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.positiveSoft,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.positiveBorder),
                  ),
                  child: const Icon(
                    Icons.mark_email_read_outlined,
                    size: 26,
                    color: AppColors.positive,
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  'Password Reset Email Sent',
                  style: AppTypography.heading(size: 24, weight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Text(
                  'We have sent a password reset link to ${_emailController.text.trim()}. Please check your inbox.',
                  style: AppTypography.body(size: 14, color: AppColors.muted),
                ),
                const SizedBox(height: 24),
                PillButton(
                  label: 'Return to Sign In',
                  variant: PillButtonVariant.ink,
                  fullWidth: true,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            )
          : Form(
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
                    'ACCOUNT RECOVERY',
                    style: AppTypography.heading(
                      size: 11,
                      weight: FontWeight.w600,
                      color: AppColors.accent,
                      letterSpacing: 2.2,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Reset Your Password',
                    style: AppTypography.heading(size: 28, weight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Enter your registered email address and we will send reset instructions.',
                    style: AppTypography.body(size: 14, color: AppColors.muted),
                  ),
                  const SizedBox(height: 24),
                  if (_errorMessage != null)
                    Container(
                      padding: const EdgeInsets.all(12),
                      margin: const EdgeInsets.only(bottom: 18),
                      decoration: BoxDecoration(
                        color: AppColors.destructiveSoft,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.destructiveBorder),
                      ),
                      child: Text(
                        _errorMessage!,
                        style: AppTypography.body(
                          size: 13,
                          color: AppColors.destructive,
                        ),
                      ),
                    ),
                  TextFormField(
                    controller: _emailController,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'Email Address',
                      prefixIcon: Icon(Icons.email_outlined),
                    ),
                    validator: (v) => (v == null || !v.contains('@'))
                        ? 'Please enter a valid email'
                        : null,
                  ),
                  const SizedBox(height: 22),
                  PillButton(
                    label: 'Send Reset Instructions',
                    variant: PillButtonVariant.ink,
                    fullWidth: true,
                    loading: _isLoading,
                    onPressed: _isLoading ? null : _handleReset,
                  ),
                ],
              ),
            ),
    );
  }
}
