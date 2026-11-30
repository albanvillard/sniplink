import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../controllers/auth_controller.dart';
import '../repositories/auth_repository.dart';
import 'auth/login_screen.dart';

class LegalScreen extends StatelessWidget {
  const LegalScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.black, size: 22),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text(
          'Mentions légales & Confidentialité',
          style: TextStyle(
            color: Colors.black,
            fontSize: 17,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
          ),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(0.5),
          child: Divider(
            height: 0.5,
            thickness: 0.5,
            color: Colors.grey.shade200,
          ),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildLegalCard(
                  number: '01',
                  title: 'Mentions légales',
                  paragraphs: const [
                    'Éditeur de l\'application : Sniplink — Plateforme digitale de réservation dédiée aux salons de coiffure et barbers indépendants.',
                    'Hébergement de l\'application et de la base de données : Google Firebase (Google Ireland Limited, Gordon House, Barrow Street, Dublin 4, Irlande).',
                    'Hébergement des contenus multimédias (Portfolio photos et vidéos) : Cloudinary Ltd.',
                  ],
                ),
                const SizedBox(height: 20),
                _buildLegalCard(
                  number: '02',
                  title: 'Conditions Générales d\'Utilisation (CGU)',
                  paragraphs: const [
                    'Objet du service : Sniplink assure la mise en relation et la prise de rendez-vous en ligne entre des clients et des professionnels de la coiffure (indépendants ou salons).',
                    'Responsabilité des établissements : Chaque coiffeur ou salon référencé sur Sniplink est seul responsable de l\'exactitude de ses horaires d\'ouverture, de ses tarifs, de l\'exécution de ses prestations et du respect de ses engagements envers ses clients.',
                    'Engagements des clients & Avis vérifiés : Tout utilisateur s\'engage à honorer ses réservations ou à les annuler dans un délai raisonnable. Les avis publiés sont réservés aux clients ayant effectivement réalisé un rendez-vous et doivent respecter les règles de courtoisie et de bonne conduite.',
                  ],
                ),
                const SizedBox(height: 20),
                _buildLegalCard(
                  number: '03',
                  title: 'Politique de confidentialité (RGPD)',
                  paragraphs: const [
                    'Données collectées : Lors de la création de votre compte et de vos réservations, Sniplink collecte uniquement les données strictement nécessaires : nom, adresse email, numéro de téléphone (optionnel) et historique de vos rendez-vous.',
                    'Finalité du traitement : Ces informations sont utilisées exclusivement pour la gestion de vos réservations, l\'affichage de votre agenda et la mise en relation avec votre coiffeur ou salon. Aucune donnée personnelle n\'est vendue ni cédée à des tiers.',
                    'Durée de conservation : Vos données sont conservées tant que votre compte utilisateur reste actif sur la plateforme.',
                    'Vos droits (Accès, Rectification & Suppression) : Conformément au Règlement Général sur la Protection des Données (RGPD), vous disposez d\'un droit d\'accès, de modification et de suppression totale de votre compte et de vos données personnelles à tout moment directement depuis l\'onglet « Profil > Supprimer mon compte ».',
                  ],
                ),
                const SizedBox(height: 32),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLegalCard({
    required String number,
    required String title,
    required List<String> paragraphs,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: Colors.grey.shade200,
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.black,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  number,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: Colors.black,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ...paragraphs.map(
            (text) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                text,
                style: TextStyle(
                  fontSize: 13.5,
                  color: Colors.grey.shade800,
                  height: 1.5,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Utilitaire partagé pour la suppression complète d'un compte (Client ou Pro) conforme RGPD.
class AccountDeletionHelper {
  static Future<void> confirmAndDeleteAccount(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final shouldDelete = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        title: const Text(
          'Supprimer mon compte',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: Colors.black,
            letterSpacing: -0.3,
          ),
        ),
        content: const Text(
          'Cette action est irréversible. Votre compte et vos données personnelles seront supprimés.',
          style: TextStyle(
            color: Colors.black87,
            fontSize: 14,
            height: 1.4,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              'Annuler',
              style: TextStyle(
                color: Colors.grey.shade700,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red.shade700,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: const Text(
              'Supprimer définitivement',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );

    if (shouldDelete != true) return;

    final currentUser = FirebaseAuth.instance.currentUser;
    final userModel = ref.read(userModelProvider).value;
    final uid = currentUser?.uid ?? userModel?.id ?? '';

    if (currentUser == null || uid.isEmpty) return;

    try {
      final firestore = FirebaseFirestore.instance;

      // 1. Si c'est un Pro propriétaire de salons, supprimer ses salons dont ownerId == uid
      final ownedSalons = await firestore
          .collection('salons')
          .where('ownerId', isEqualTo: uid)
          .get();
      for (final salonDoc in ownedSalons.docs) {
        await salonDoc.reference.delete();
      }

      // 2. Supprimer le document utilisateur dans users/{uid}
      await firestore.collection('users').doc(uid).delete();

      // 3. Supprimer le compte Firebase Authentication
      await currentUser.delete();

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text(
              'Votre compte a été supprimé.',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
            backgroundColor: Colors.black,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        );
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const LoginScreen()),
          (route) => false,
        );
      }
    } on FirebaseAuthException catch (e) {
      if (e.code == 'requires-recent-login') {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text(
                'Par sécurité, veuillez vous déconnecter puis vous reconnecter avant de supprimer votre compte.',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
              backgroundColor: Colors.red.shade800,
              behavior: SnackBarBehavior.floating,
              duration: const Duration(seconds: 5),
            ),
          );
        }
        return;
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text(
              'Une erreur est survenue lors de la suppression du compte.',
            ),
            backgroundColor: Colors.red.shade800,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (_) {
      // Si la suppression Firestore a réussi mais que la session Auth doit être fermée
      await ref.read(authControllerProvider.notifier).signOut();
    }
  }
}
