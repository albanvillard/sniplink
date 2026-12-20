import 'package:firebase_auth/firebase_auth.dart';

/// Traduit proprement en français les codes d'erreur de Firebase Authentication.
String getFrenchAuthError(FirebaseAuthException e) {
  final code = e.code.toLowerCase().trim();
  switch (code) {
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
    case 'popup-blocked':
      return 'La fenêtre Google a été bloquée par votre navigateur. Autorisez les pop-ups ou réessayez.';
    case 'popup-closed-by-user':
    case 'cancelled-popup-request':
      return 'Connexion Google annulée.';
    case 'web-storage-unsupported':
      return 'Stockage navigateur bloqué (navigation privée ou cookies tiers désactivés).';
    case 'unauthorized-domain':
      return 'Domaine non autorisé dans Firebase (auth/unauthorized-domain).';
    case 'operation-not-allowed':
      return 'Méthode de connexion désactivée (auth/operation-not-allowed).';
    case 'account-exists-with-different-credential':
      return 'Un compte existe déjà avec cet email via une autre méthode de connexion.';
    default:
      if (code.isNotEmpty) {
        return 'Erreur de connexion (auth/$code). Veuillez réessayer.';
      }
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
