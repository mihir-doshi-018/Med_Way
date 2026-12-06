import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'screens/auth/supabase_signin_screen.dart';
import 'screens/dashboard/health_dashboard_screen.dart';
import 'screens/chat/ai_chat_screen.dart';
import 'screens/reports/enhanced_reports_screen.dart';
import 'screens/profile/supabase_profile_screen.dart';
import 'services/session_prefs.dart';
import 'services/supabase_service.dart';
import 'theme/app_theme.dart';
import 'widgets/custom_bottom_nav_bar.dart';
import 'widgets/medway_ui.dart';

class MainScreen extends StatefulWidget {
  final String userName;
  final int initialIndex;

  const MainScreen({
    super.key,
    required this.userName,
    this.initialIndex = 0,
  });

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  late int _currentIndex;
  late final List<Widget> _screens;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex.clamp(0, 3);
    _screens = [
      HealthDashboardScreen(userName: widget.userName),
      AiChatScreen(userName: widget.userName),
      EnhancedReportsScreen(userName: widget.userName),
      SupabaseProfileScreen(userName: widget.userName),
    ];
  }

  void _onNavBarTap(int index) {
    if (_currentIndex == index) return;
    setState(() {
      _currentIndex = index;
    });
    SessionPrefs.setLastTabIndex(index);
  }

  Future<void> _handleSignOut() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm Sign Out'),
        content: const Text('Are you sure you want to log out of MedWay?'),
        actions: [
          PillButton(
            label: 'Cancel',
            variant: PillButtonVariant.outline,
            compact: true,
            onPressed: () => Navigator.pop(ctx, false),
          ),
          PillButton(
            label: 'Sign Out',
            variant: PillButtonVariant.destructive,
            compact: true,
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await SessionPrefs.clearSession();
      await supabaseService.signOut();
      if (mounted) {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const SupabaseSignInScreen()),
          (route) => false,
        );
      }
    }
  }

  Future<bool> _onWillPop() async {
    if (_currentIndex != 0) {
      setState(() {
        _currentIndex = 0;
      });
      return false;
    } else {
      final shouldExit = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Exit MedWay'),
          content: const Text('Do you want to close the application?'),
          actions: [
            PillButton(
              label: 'Stay',
              variant: PillButtonVariant.outline,
              compact: true,
              onPressed: () => Navigator.of(context).pop(false),
            ),
            PillButton(
              label: 'Exit',
              variant: PillButtonVariant.ink,
              compact: true,
              onPressed: () => Navigator.of(context).pop(true),
            ),
          ],
        ),
      );

      if (shouldExit == true) {
        SystemNavigator.pop();
        return true;
      }
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final userEmail = supabaseService.currentUser?.email;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        await _onWillPop();
      },
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: Column(
          children: [
            MedWayMainHeader(
              userName: widget.userName,
              userEmail: userEmail,
              onSignOut: _handleSignOut,
              navPill: CustomBottomNavBar(
                currentIndex: _currentIndex,
                onTap: _onNavBarTap,
              ),
            ),
            Expanded(
              child: IndexedStack(
                index: _currentIndex,
                children: _screens,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
