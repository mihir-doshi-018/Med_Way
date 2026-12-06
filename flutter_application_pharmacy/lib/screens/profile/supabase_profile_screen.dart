import 'package:flutter/material.dart';
import '../../services/supabase_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/medway_ui.dart';
import '../documents/clinical_documents_screen.dart';

class SupabaseProfileScreen extends StatefulWidget {
  final String userName;
  const SupabaseProfileScreen({super.key, required this.userName});

  @override
  State<SupabaseProfileScreen> createState() => _SupabaseProfileScreenState();
}

class _SupabaseProfileScreenState extends State<SupabaseProfileScreen> {
  final _nameController = TextEditingController();
  final _dobController = TextEditingController();
  String _selectedSex = 'unspecified';

  bool _isLoading = false;
  bool _isSaving = false;
  String _email = '';

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _dobController.dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    setState(() => _isLoading = true);
    final user = supabaseService.currentUser;
    if (user != null) {
      _email = user.email ?? '';
      final profile = await supabaseService.getUserProfile(user.id);
      if (profile != null) {
        _nameController.text = profile['full_name'] ?? widget.userName;
        _dobController.text = profile['date_of_birth'] ?? '';
        _selectedSex = profile['sex'] ?? 'unspecified';
      } else {
        _nameController.text = widget.userName;
      }
    } else {
      _nameController.text = widget.userName;
    }
    if (mounted) setState(() => _isLoading = false);
  }

  Future<void> _saveProfile() async {
    final user = supabaseService.currentUser;
    if (user == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Sign in with a patient account to save profile changes.'),
        ),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      await supabaseService.updateUserProfile(
        userId: user.id,
        fullName: _nameController.text.trim(),
        dateOfBirth: _dobController.text.trim().isNotEmpty
            ? _dobController.text.trim()
            : null,
        sex: _selectedSex,
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Profile updated successfully')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error saving profile: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  String _initial() {
    final name = _nameController.text.trim().isNotEmpty
        ? _nameController.text.trim()
        : widget.userName.trim();
    if (name.isEmpty) return 'P';
    return name[0].toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final displayName = _nameController.text.isNotEmpty
        ? _nameController.text
        : widget.userName;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.accent),
            )
          : SingleChildScrollView(
              child: PageContainer(
                maxWidth: 1180,
                bottomPadding: 40,
                child: SmoothReveal(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const PageHeader(
                        overline: 'ACCOUNT & RECORDS',
                        titlePrefix: 'Patient ',
                        titleEmphasis: 'Profile',
                        subtitle:
                            'Manage your patient identity, demographic context for clinical RAG, and uploaded medical records.',
                      ),
                      const SizedBox(height: 28),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final isWide = constraints.maxWidth >= 900;
                          final leftCol = Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _buildIdentityCard(displayName),
                              const SizedBox(height: 18),
                              _buildDocumentsLinkCard(),
                            ],
                          );
                          final rightCol = _buildFormCard();

                          if (isWide) {
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(flex: 5, child: leftCol),
                                const SizedBox(width: 28),
                                Expanded(flex: 7, child: rightCol),
                              ],
                            );
                          }

                          return Column(
                            children: [
                              leftCol,
                              const SizedBox(height: 20),
                              rightCol,
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }

  Widget _buildIdentityCard(String displayName) {
    return Container(
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: AppColors.pureBlack,
        borderRadius: BorderRadius.circular(28),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                width: 56,
                height: 56,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.accent,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Text(
                  _initial(),
                  style: AppTypography.heading(
                    size: 24,
                    weight: FontWeight.w700,
                    color: AppColors.inkForeground,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFF1C1917),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: const Color(0xFF292524)),
                ),
                child: Text(
                  _email.isNotEmpty ? 'AUTHENTICATED' : 'DEMO SESSION',
                  style: AppTypography.mono(
                    size: 10.5,
                    weight: FontWeight.w600,
                    color: AppColors.accent,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          Text(
            displayName,
            style: AppTypography.heading(
              size: 24,
              weight: FontWeight.w600,
              color: AppColors.inkForeground,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _email.isNotEmpty ? _email : 'Preview / Local Session',
            style: AppTypography.mono(
              size: 13,
              color: const Color(0xFFA8A29E),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFormCard() {
    return HoverCard(
      borderRadius: 24,
      padding: const EdgeInsets.all(28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Personal Health Information',
            style: AppTypography.heading(size: 19, weight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            'Used to personalize clinical reference ranges and PDF report headers.',
            style: AppTypography.body(size: 13, color: AppColors.muted),
          ),
          const SizedBox(height: 22),
          TextFormField(
            controller: _nameController,
            decoration: const InputDecoration(
              labelText: 'Full Name',
              prefixIcon: Icon(Icons.badge_outlined),
            ),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _dobController,
            decoration: const InputDecoration(
              labelText: 'Date of Birth (YYYY-MM-DD)',
              prefixIcon: Icon(Icons.calendar_today_outlined),
            ),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: _selectedSex,
            decoration: const InputDecoration(
              labelText: 'Biological Sex',
              prefixIcon: Icon(Icons.person_outline_rounded),
            ),
            items: const [
              DropdownMenuItem(value: 'unspecified', child: Text('Prefer not to say')),
              DropdownMenuItem(value: 'male', child: Text('Male')),
              DropdownMenuItem(value: 'female', child: Text('Female')),
              DropdownMenuItem(value: 'other', child: Text('Other')),
            ],
            onChanged: (val) {
              if (val != null) setState(() => _selectedSex = val);
            },
          ),
          const SizedBox(height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              PillButton(
                label: 'Save Changes',
                icon: Icons.check_rounded,
                variant: PillButtonVariant.ink,
                loading: _isSaving,
                onPressed: _isSaving ? null : _saveProfile,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDocumentsLinkCard() {
    return HoverCard(
      liftOnHover: true,
      borderRadius: 24,
      padding: const EdgeInsets.all(22),
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => const ClinicalDocumentsScreen(),
          ),
        );
      },
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: AppColors.cream,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.stone),
            ),
            child: const Icon(
              Icons.folder_shared_outlined,
              color: AppColors.accent,
              size: 22,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Clinical Records & Documents',
                  style: AppTypography.heading(
                    size: 16,
                    weight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'Manage uploaded PDF, TXT & DOCX files for RAG',
                  style: AppTypography.body(size: 13, color: AppColors.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          const Icon(Icons.arrow_forward_rounded, size: 18, color: AppColors.muted),
        ],
      ),
    );
  }
}
