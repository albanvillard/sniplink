import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../repositories/auth_repository.dart';

// Provider de notre AuthController utilisant Riverpod 2 (AsyncNotifierProvider)
final authControllerProvider = AsyncNotifierProvider<AuthController, User?>(() {
  return AuthController();
});

/// L'AuthController agit comme le lien entre l'UI et le Repository.
/// Il expose un état asynchrone (AsyncValue<User?>) qui peut être :
/// - .data() : connecté (User) ou déconnecté (null)
/// - .loading() : requête en cours
/// - .error() : erreur rencontrée
class AuthController extends AsyncNotifier<User?> {
  late final AuthRepository _authRepository;
  StreamSubscription<User?>? _authStateSubscription;

  @override
  FutureOr<User?> build() {
    _authRepository = ref.watch(authRepositoryProvider);

    // On écoute le flux de connexion Firebase en continu.
    // Dès que l'état change (connexion/déconnexion), on met à jour notre state.
    // On s'assure d'annuler une éventuelle souscription précédente si le provider est reconstruit.
    _authStateSubscription?.cancel();
    _authStateSubscription = _authRepository.authStateChanges.listen(
      (user) {
        state = AsyncValue.data(user);
      },
      onError: (error, stackTrace) {
        state = AsyncValue.error(error, stackTrace);
      },
    );

    // Nettoyage de la souscription lorsque le provider est détruit (Optionnel mais recommandé)
    ref.onDispose(() {
      _authStateSubscription?.cancel();
    });

    // On retourne l'état actuel synchrone pour l'initialisation
    return _authRepository.currentUser;
  }

  /// Appelle la méthode signIn du repository
  Future<void> signIn(String email, String password) async {
    // On passe l'état en mode chargement pour afficher un spinner dans l'UI
    state = const AsyncValue.loading();
    try {
      await _authRepository.signIn(email, password);
      // Remarque : Pas besoin de faire `state = AsyncValue.data(...)` ici
      // car notre Stream de build() détectera le succès et mettra à jour l'état tout seul.
    } catch (e, st) {
      // En cas d'erreur, on repasse l'état en erreur
      state = AsyncValue.error(e, st);
    }
  }

  /// Appelle la méthode signUp du repository
  Future<void> signUp(
    String email,
    String password,
    String role, {
    String? displayName,
  }) async {
    state = const AsyncValue.loading();
    try {
      await _authRepository.signUp(
        email,
        password,
        role,
        displayName: displayName,
      );
    } catch (e, st) {
      state = AsyncValue.error(e, st);
      rethrow;
    }
  }

  /// Appelle la méthode signInWithGoogle du repository
  Future<void> signInWithGoogle() async {
    state = const AsyncValue.loading();
    try {
      final credential = await _authRepository.signInWithGoogle();
      if (credential == null) {
        // Annulation par l'utilisateur : on remet l'état de l'utilisateur actuel
        state = AsyncValue.data(_authRepository.currentUser);
      }
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  /// Appelle la méthode signOut du repository
  Future<void> signOut() async {
    state = const AsyncValue.loading();
    try {
      await _authRepository.signOut();
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }
}
