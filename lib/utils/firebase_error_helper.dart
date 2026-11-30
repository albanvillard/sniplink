import 'package:firebase_auth/firebase_auth.dart';

/// Traduit proprement en français les codes d'erreur de Firebase Authentication.
String getFrenchAuthError(FirebaseAuthException e) {
  switch (e.code.toLowerCase().trim()) {
    case 'user-not-found':
    case 'invalid-credential':
    case 'invalid-login-credentials':
      return 'Email ou mot de passe incorrect.';
    case 'wrong-password':
      return 'Mot de passe incorrect.';
    case 'email-already-in-use':
      return 'Un compte existe déjà avec cet email.';
    case 'weak-password':
      return 'Le mot de passe doit contenir au moins 6 caractères.';
    case 'invalid-email':
      return 'Adresse email invalide.';
    case 'too-many-requests':
      return 'Trop de tentatives. Réessayez dans quelques minutes.';
    case 'network-request-failed':
      return 'Connexion internet indisponible.';
    default:
      return 'Une erreur est survenue. Veuillez réessayer.';
  }
}

/// Convertit n'importe quelle erreur d'authentification (FirebaseAuthException ou Exception)
/// en message français propre pour l'interface utilisateur, sans aucun préfixe technique.
String formatAuthError(Object error) {
  if (error is FirebaseAuthException) {
    return getFrenchAuthError(error);
  }
  String raw = error
      .toString()
      .replaceAll('Erreur Firebase :', '')
      .replaceAll('Exception:', '')
      .trim();

  final lower = raw.toLowerCase();
  if (lower.contains('user-not-found') ||
      lower.contains('invalid-credential') ||
      lower.contains('invalid-login-credentials')) {
    return 'Email ou mot de passe incorrect.';
  }
  if (lower.contains('wrong-password')) {
    return 'Mot de passe incorrect.';
  }
  if (lower.contains('email-already-in-use')) {
    return 'Un compte existe déjà avec cet email.';
  }
  if (lower.contains('weak-password')) {
    return 'Le mot de passe doit contenir au moins 6 caractères.';
  }
  if (lower.contains('invalid-email')) {
    return 'Adresse email invalide.';
  }
  if (lower.contains('too-many-requests')) {
    return 'Trop de tentatives. Réessayez dans quelques minutes.';
  }
  if (lower.contains('network-request-failed')) {
    return 'Connexion internet indisponible.';
  }

  if (raw.isEmpty) {
    return 'Une erreur est survenue. Veuillez réessayer.';
  }
  return raw;
}
