import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:chatapp/services/auth_service.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  final AuthService _authService = AuthService();

  @override
  void initState() {
    super.initState();
    _navigateToNext();
  }

  Future<void> _navigateToNext() async {
    // Show splash for 2 seconds
    await Future.delayed(const Duration(seconds: 2));

    if (!mounted) return;

    // Check if user is already logged in
    final user = FirebaseAuth.instance.currentUser;

    if (user != null) {
      // User is logged in - go directly to home
      Navigator.pushReplacementNamed(context, '/home');
    } else {
      // User not logged in - check onboarding status
      final hasOnboarded = await _authService.hasCompletedOnboarding();
      
      if (hasOnboarded) {
        // Already seen onboarding - go to auth
        Navigator.pushReplacementNamed(context, '/auth');
      } else {
        // First time - show onboarding
        Navigator.pushReplacementNamed(context, '/onboarding');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.chat_bubble_outlined,
              color: Colors.white,
              size: 100,
            ),
            SizedBox(height: 20),
            Text(
              'LETS CHAT',
              style: TextStyle(fontSize: 24, color: Colors.white),
            ),
            SizedBox(height: 20),
            CircularProgressIndicator(
              color: Colors.white,
            ),
          ],
        ),
      ),
    );
  }
}