import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_core/firebase_core.dart';
import 'firebase_options.dart';

import 'providers/barber_provider.dart';
import 'providers/crm_providers.dart';
import 'providers/prestation_provider.dart';
import 'repositories/auth_repository.dart';
import 'screens/agenda_screen.dart';
import 'screens/auth/login_screen.dart';
import 'screens/auth/pro_setup_screen.dart';
import 'screens/complete_profile_screen.dart';
import 'screens/main_screen.dart';
import 'screens/not_found_screen.dart';
import 'theme/app_theme.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('fr_FR', null);

  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );

    // Active le cache / persistance locale Firestore et, sur Web, la détection
    // automatique long-polling (corrige les erreurs Fetch/CORS Safari sur Listen/channel)
    // ainsi que la gestion multi-onglets sans conflit avec la persistance.
    try {
      FirebaseFirestore.instance.settings = kIsWeb
          ? const Settings(
              persistenceEnabled: true,
              cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
              webExperimentalAutoDetectLongPolling: true,
              webPersistentTabManager: WebPersistentMultipleTabManager(),
            )
          : const Settings(
              persistenceEnabled: true,
              cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
            );
    } catch (e) {
      debugPrint('Configuration Firestore non appliquée : $e');
    }

    // Sur Web, récupère un éventuel résultat de signInWithRedirect Google
    if (kIsWeb) {
      try {
        await FirebaseAuth.instance.getRedirectResult();
      } catch (e) {
        debugPrint('Résultat redirect Google ignoré : $e');
      }
    }
  } catch (e) {
    debugPrint('Firebase non initialisé ou erreur : $e');
  }

  runApp(const ProviderScope(child: MainApp()));
}

class MainApp extends ConsumerWidget {
  const MainApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Invalide automatiquement les providers dépendant de l'utilisateur dès que l'UID change
    ref.listen<AsyncValue<User?>>(authStateChangesProvider, (previous, next) {
      final prevUid = previous?.value?.uid;
      final nextUid = next.value?.uid;
      if (prevUid != nextUid) {
        ref.invalidate(userModelProvider);
        ref.invalidate(salonsListProvider);
        ref.invalidate(activeSalonServicesProvider);
        ref.invalidate(agendaAppointmentsProvider);
        ref.invalidate(salonClientsProvider);
      }
    });

    final authState = ref.watch(authStateChangesProvider);

    return MaterialApp(
      title: 'Sniplink',
      debugShowCheckedModeBanner: false,
      theme: lightTheme,
      onUnknownRoute: (settings) => MaterialPageRoute(
        builder: (_) => const NotFoundScreen(),
      ),
      home: authState.when(
        loading: () => const Scaffold(
          backgroundColor: Colors.white,
          body: Center(child: CircularProgressIndicator(color: Colors.black)),
        ),
        error: (_, _) => const LoginScreen(),
        data: (user) {
          final currentUser = user ?? FirebaseAuth.instance.currentUser;
          if (currentUser == null) {
            return const LoginScreen();
          }
          return AuthWrapper(user: currentUser);
        },
      ),
    );
  }
}

class AuthWrapper extends ConsumerStatefulWidget {
  final User user;

  const AuthWrapper({super.key, required this.user});

  @override
  ConsumerState<AuthWrapper> createState() => _AuthWrapperState();
}

class _AuthWrapperState extends ConsumerState<AuthWrapper> {
  Timer? _graceTimer;
  bool _gracePeriodExpired = false;

  @override
  void initState() {
    super.initState();
    _scheduleGraceTimerIfNeeded();
  }

  @override
  void didUpdateWidget(covariant AuthWrapper oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.user.uid != widget.user.uid) {
      _graceTimer?.cancel();
      _gracePeriodExpired = false;
      _scheduleGraceTimerIfNeeded();
    }
  }

  void _scheduleGraceTimerIfNeeded() {
    final creationTime = widget.user.metadata.creationTime;
    if (creationTime == null) {
      _gracePeriodExpired = true;
      return;
    }
    final elapsedSeconds = DateTime.now().difference(creationTime).inSeconds;
    if (elapsedSeconds > 5) {
      _gracePeriodExpired = true;
    } else {
      final remainingSeconds = (5 - elapsedSeconds).clamp(1, 5);
      _graceTimer = Timer(Duration(seconds: remainingSeconds), () {
        if (mounted) {
          setState(() {
            _gracePeriodExpired = true;
          });
        }
      });
    }
  }

  @override
  void dispose() {
    _graceTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
        final role = userModel?.role.toLowerCase().trim() ?? '';
        final hasValidRole =
            role == 'client' || role == 'pro' || role == 'coiffeur';

        // 1. Le document users/{user.uid} existe et contient un role valide
        if (userModel != null && hasValidRole) {
          if (role == 'pro' || role == 'coiffeur') {
            if (userModel.salonIds.isEmpty) {
              return const ProSetupScreen();
            }
            return const MainScreen(isProView: true);
          }
          return const MainScreen(isProView: false);
        }

        // 2. Le document users/{user.uid} n'existe pas encore (!doc.exists) ou role est vide/null
        final isGoogleUser = widget.user.providerData
            .any((p) => p.providerId == 'google.com');
        final creationTime = widget.user.metadata.creationTime;
        final isOlderThan5Seconds = _gracePeriodExpired ||
            creationTime == null ||
            DateTime.now().difference(creationTime).inSeconds > 5;

        if (isGoogleUser || isOlderThan5Seconds) {
          return const CompleteProfileScreen();
        }

        // Pendant les 5 premières secondes d'une inscription email/mot de passe classique
        return const Scaffold(
          backgroundColor: Colors.white,
          body: Center(
            child: CircularProgressIndicator(color: Colors.black),
          ),
        );
      },
    );
  }
}
