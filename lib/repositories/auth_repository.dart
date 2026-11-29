import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import '../models/user_model.dart';

// --- PROVIDERS ---
// On utilise Riverpod pour injecter les instances de Firebase,
// ce qui rend le code plus facilement testable (mockable) par la suite.

final firebaseAuthProvider = Provider<FirebaseAuth>((ref) {
  return FirebaseAuth.instance;
});

final firestoreProvider = Provider<FirebaseFirestore>((ref) {
  return FirebaseFirestore.instance;
});

// Le Provider de notre AuthRepository
final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository(
    auth: ref.watch(firebaseAuthProvider),
    firestore: ref.watch(firestoreProvider),
  );
});

// StreamProvider très utile pour écouter les changements d'état de connexion 
// (ex: rediriger l'utilisateur vers LoginScreen ou HomeScreen)
final authStateChangesProvider = StreamProvider<User?>((ref) {
  return ref.watch(authRepositoryProvider).authStateChanges;
});

// Provider pour récupérer les données Firestore de l'utilisateur connecté
final userModelProvider = StreamProvider<UserModel?>((ref) {
  final authUser =
      ref.watch(authStateChangesProvider).value ?? FirebaseAuth.instance.currentUser;
  if (authUser == null) {
    return Stream.value(null);
  }

  final firestore = ref.watch(firestoreProvider);
  return firestore
      .collection('users')
      .doc(authUser.uid)
      .snapshots()
      .map((snapshot) {
    if (snapshot.exists && snapshot.data() != null) {
      return UserModel.fromMap({
        ...snapshot.data()!,
        'id': snapshot.id,
      });
    }
    return null;
  });
});

// --- REPOSITORY ---

class AuthRepository {
  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;

  AuthRepository({
    required FirebaseAuth auth,
    required FirebaseFirestore firestore,
  })  : _auth = auth,
        _firestore = firestore;

  /// Stream exposant l'état de l'utilisateur actuel (connecté / déconnecté)
  Stream<User?> get authStateChanges => _auth.authStateChanges();

  /// Récupère l'utilisateur actuellement connecté de façon synchrone
  User? get currentUser => _auth.currentUser;

  /// Inscription (Sign Up) avec Email et Mot de passe
  Future<UserCredential> signUp(
    String email,
    String password,
    String role, {
    String? displayName,
  }) async {
    try {
      // 1. Création du compte dans Firebase Authentication
      final userCredential = await _auth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );

      final user = userCredential.user;

      // 2. Si la création a réussi, on crée le document Firestore correspondant
      if (user != null) {
        final cleanedName = displayName?.trim() ?? '';
        final isClient = role == 'client';
        final newUserModel = UserModel(
          id: user.uid,
          email: user.email ?? email,
          role: role,
          displayName: cleanedName,
          createdAt: DateTime.now(),
          // Le client qui renseigne son nom à l'inscription arrive directement sur l'accueil client.
          // Le pro doit d'abord configurer son espace dans ProSetupScreen.
          isProfileComplete: isClient && cleanedName.isNotEmpty,
          salonIds: const [],
          activeSalonId: null,
        );

        // 3. Sauvegarde dans la collection 'users' en utilisant l'UID de Auth
        await _firestore.collection('users').doc(user.uid).set(newUserModel.toMap());
      }

      return userCredential;
    } on FirebaseAuthException catch (e) {
      // Tu peux personnaliser ce bloc pour remonter des erreurs spécifiques à l'UI
      // ex: email-already-in-use, weak-password...
      throw Exception(e.message ?? 'Une erreur est survenue lors de l\'inscription');
    } catch (e) {
      throw Exception(e.toString());
    }
  }

  /// Connexion (Sign In) avec Email et Mot de passe
  Future<UserCredential> signIn(String email, String password) async {
    try {
      return await _auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
    } on FirebaseAuthException catch (e) {
      throw Exception(e.message ?? 'Erreur lors de la connexion');
    } catch (e) {
      throw Exception(e.toString());
    }
  }

  /// Connexion avec Google (gère à la fois le Web et le Mobile)
  Future<UserCredential?> signInWithGoogle() async {
    try {
      UserCredential userCredential;

      if (kIsWeb) {
        // Flux spécifique au Web via le popup Firebase Auth
        final GoogleAuthProvider googleProvider = GoogleAuthProvider();
        googleProvider.addScope('email');
        googleProvider.addScope('profile');
        userCredential = await _auth.signInWithPopup(googleProvider);
      } else {
        // Flux Mobile via package google_sign_in
        final GoogleSignIn googleSignIn = GoogleSignIn();
        final GoogleSignInAccount? googleUser = await googleSignIn.signIn();
        if (googleUser == null) {
          // Annulation volontaire par l'utilisateur
          return null;
        }

        final GoogleSignInAuthentication googleAuth =
            await googleUser.authentication;
        final AuthCredential credential = GoogleAuthProvider.credential(
          accessToken: googleAuth.accessToken,
          idToken: googleAuth.idToken,
        );

        userCredential = await _auth.signInWithCredential(credential);
      }

      final user = userCredential.user;
      if (user != null) {
        // Vérifie si le document Firestore de l'utilisateur existe déjà
        final userDocRef = _firestore.collection('users').doc(user.uid);
        final userDoc = await userDocRef.get();

        if (!userDoc.exists) {
          // Première connexion : crée automatiquement le document Firestore
          final displayName = (user.displayName?.trim().isNotEmpty == true)
              ? user.displayName!.trim()
              : 'Client';

          final newUserModel = UserModel(
            id: user.uid,
            email: user.email ?? '',
            role: 'client', // rôle client par défaut
            displayName: displayName,
            createdAt: DateTime.now(),
            isProfileComplete: true,
          );

          await userDocRef.set(newUserModel.toMap());
        }
      }

      return userCredential;
    } on FirebaseAuthException catch (e) {
      throw Exception(e.message ?? 'Erreur lors de la connexion Google');
    } catch (e) {
      throw Exception('Erreur Google Sign-In : ${e.toString()}');
    }
  }

  /// Déconnexion (Sign Out)
  Future<void> signOut() async {
    try {
      await _auth.signOut();
    } catch (e) {
      throw Exception('Erreur lors de la déconnexion : ${e.toString()}');
    }
  }

  /// Met à jour le profil de l'utilisateur (onboarding)
  Future<void> completeProfile({
    required String uid,
    required Map<String, dynamic> data,
  }) async {
    try {
      data['isProfileComplete'] = true;
      await _firestore.collection('users').doc(uid).update(data);
    } catch (e) {
      throw Exception('Erreur lors de la mise à jour du profil : ${e.toString()}');
    }
  }
}
