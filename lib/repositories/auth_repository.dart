import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import '../models/user_model.dart';
import '../utils/firebase_error_helper.dart';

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

// Provider temps réel (.snapshots()) pour récupérer le document Firestore users/{uid}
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
      .map((doc) {
    if (!doc.exists || doc.data() == null) {
      return null;
    }
    return UserModel.fromMap({
      ...doc.data()!,
      'id': doc.id,
    });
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
    String? phone,
  }) async {
    try {
      // 1. Création du compte dans Firebase Authentication
      final userCredential = await _auth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );

      final user = userCredential.user;

      // 2. Si la création a réussi, on crée le document Firestore correspondant
      // avec le schéma strictement aligné sur pro_setup_screen & CompleteProfileScreen
      if (user != null) {
        final cleanedName = displayName?.trim() ?? '';
        final cleanedPhone = phone?.trim() ?? '';

        await _firestore.collection('users').doc(user.uid).set(
          {
            'id': user.uid,
            'email': user.email ?? email.trim(),
            'displayName': cleanedName,
            'phone': cleanedPhone,
            'role': role.trim(),
            'isProfileComplete': true,
            'salonIds': const <String>[],
            'activeSalonId': null,
            'createdAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );
      }

      return userCredential;
    } on FirebaseAuthException catch (e) {
      throw Exception(getFrenchAuthError(e));
    } catch (e) {
      throw Exception(
        'Erreur lors de l\'inscription (${e.runtimeType}). Veuillez réessayer.',
      );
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
      throw Exception(getFrenchAuthError(e));
    } catch (e) {
      throw Exception(
        'Erreur de connexion (${e.runtimeType}). Veuillez réessayer.',
      );
    }
  }

  /// Connexion avec Google (gère à la fois le Web et le Mobile)
  /// Sans création automatique silencieuse du document users/{uid} :
  /// CompleteProfileScreen prendra le relais lors d'une première connexion.
  Future<UserCredential?> signInWithGoogle() async {
    try {
      UserCredential userCredential;

      if (kIsWeb) {
        // Flux spécifique au Web via le popup Firebase Auth, avec repli automatique
        // sur signInWithRedirect si les pop-ups ou le stockage sont bloqués.
        final GoogleAuthProvider googleProvider = GoogleAuthProvider();
        googleProvider.addScope('email');
        googleProvider.addScope('profile');
        try {
          userCredential = await _auth.signInWithPopup(googleProvider);
        } on FirebaseAuthException catch (e) {
          final code = e.code.toLowerCase().trim();
          if (code == 'popup-blocked' ||
              code == 'web-storage-unsupported' ||
              code == 'operation-not-supported-in-this-environment') {
            await _auth.signInWithRedirect(googleProvider);
            return null;
          }
          if (code == 'popup-closed-by-user' ||
              code == 'cancelled-popup-request') {
            return null;
          }
          rethrow;
        }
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

      return userCredential;
    } on FirebaseAuthException catch (e) {
      throw Exception(getFrenchAuthError(e));
    } catch (e) {
      throw Exception(
        'Erreur de connexion Google (${e.runtimeType}). Veuillez réessayer.',
      );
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
