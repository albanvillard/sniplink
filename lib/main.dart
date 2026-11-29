import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_core/firebase_core.dart';
import 'firebase_options.dart';

import 'controllers/auth_controller.dart';
import 'repositories/auth_repository.dart';
import 'screens/auth/login_screen.dart';
import 'screens/auth/onboarding_screen.dart';
import 'screens/auth/pro_setup_screen.dart';
import 'screens/main_screen.dart';
import 'theme/app_theme.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('fr_FR', null);

  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } catch (e) {
    debugPrint('Firebase non initialisé ou erreur : $e');
  }

  runApp(const ProviderScope(child: MainApp()));
}

class MainApp extends ConsumerWidget {
  const MainApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authControllerProvider);
    // TODO: VIP
    // final user = ref.watch(userModelProvider).value;

    return MaterialApp(
      title: 'Sniplink',
      debugShowCheckedModeBanner: false,
      // TODO: VIP
      // theme: (user?.isPremium == true) ? vipTheme : lightTheme,
      theme: lightTheme,
      home: authState.when(
        loading: () => const Scaffold(
          backgroundColor: Colors.white,
          body: Center(child: CircularProgressIndicator(color: Colors.black)),
        ),
        error: (error, _) => Scaffold(
          backgroundColor: Colors.white,
          body: Padding(
            padding: const EdgeInsets.all(32.0),
            child: Center(
              child: Text(
                'Erreur Firebase :\n$error',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.red),
              ),
            ),
          ),
        ),
        data: (user) {
          if (user == null) {
            return const LoginScreen();
          }
          // L'utilisateur est connecté dans Firebase Auth, on vérifie son profil Firestore
          return Consumer(
            builder: (context, ref, child) {
              final userModelAsync = ref.watch(userModelProvider);
              return userModelAsync.when(
                loading: () => const Scaffold(
                  backgroundColor: Colors.white,
                  body: Center(
                    child: CircularProgressIndicator(color: Colors.black),
                  ),
                ),
                error: (error, _) => Scaffold(
                  backgroundColor: Colors.white,
                  body: Center(child: Text('Erreur profil :\n$error')),
                ),
                data: (userModel) {
                  if (userModel == null) {
                    // Document pas encore créé ou introuvable
                    return const Scaffold(
                      backgroundColor: Colors.white,
                      body: Center(
                        child: CircularProgressIndicator(color: Colors.black),
                      ),
                    );
                  }

                  final role = userModel.role.toLowerCase().trim();
                  if (role == 'pro' &&
                      (!userModel.isProfileComplete ||
                          userModel.salonIds.isEmpty)) {
                    return const ProSetupScreen();
                  }

                  if (!userModel.isProfileComplete) {
                    return const OnboardingScreen();
                  }

                  if (role == 'pro' || role == 'coiffeur') {
                    return const MainScreen(isProView: true);
                  }

                  return const MainScreen(isProView: false);
                },
              );
            },
          );
        },
      ),
    );
  }
}
