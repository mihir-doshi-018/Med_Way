import 'package:flutter/material.dart';

class CustomBottomNavBar extends StatelessWidget {
  final int currentIndex;
  final Function(int) onTap;

  const CustomBottomNavBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return BottomNavigationBar(
      selectedItemColor: const Color(0xFF2B6CB0),
      unselectedItemColor: const Color(0xFF718096),
      backgroundColor: Colors.white,
      elevation: 8,
      type: BottomNavigationBarType.fixed,
      iconSize: 26,
      selectedLabelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11),
      unselectedLabelStyle: const TextStyle(fontSize: 11),
      currentIndex: currentIndex,
      onTap: onTap,
      items: [
        BottomNavigationBarItem(
          icon: AnimatedScale(
            scale: currentIndex == 0 ? 1.15 : 1.0,
            duration: const Duration(milliseconds: 200),
            child: const Icon(Icons.favorite_rounded),
          ),
          label: 'Dashboard',
          tooltip: 'Live Heart Rate Dashboard',
        ),
        BottomNavigationBarItem(
          icon: AnimatedScale(
            scale: currentIndex == 1 ? 1.15 : 1.0,
            duration: const Duration(milliseconds: 200),
            child: const Icon(Icons.smart_toy_rounded),
          ),
          label: 'AI Assistant',
          tooltip: 'AI Clinical Health Chatbot',
        ),
        BottomNavigationBarItem(
          icon: AnimatedScale(
            scale: currentIndex == 2 ? 1.15 : 1.0,
            duration: const Duration(milliseconds: 200),
            child: const Icon(Icons.description_rounded),
          ),
          label: 'Reports',
          tooltip: 'Clinical PDF Reports',
        ),
        BottomNavigationBarItem(
          icon: AnimatedScale(
            scale: currentIndex == 3 ? 1.15 : 1.0,
            duration: const Duration(milliseconds: 200),
            child: const Icon(Icons.person_rounded),
          ),
          label: 'Profile',
          tooltip: 'Patient Profile & Account',
        ),
      ],
    );
  }
}
