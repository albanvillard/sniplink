import 'dart:convert';
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/realisation_model.dart';
import 'auth_repository.dart';

// Provider pour le RealisationRepository (100% Firestore / Base64, sans Firebase Storage)
final realisationRepositoryProvider = Provider<RealisationRepository>((ref) {
  return RealisationRepository(
    firestore: ref.watch(firestoreProvider),
  );
});

class RealisationRepository {
  final FirebaseFirestore _firestore;

  RealisationRepository({
    required FirebaseFirestore firestore,
  }) : _firestore = firestore;

  /// Enregistre une nouvelle réalisation dans Firestore (image encodée en Base64)
  Future<void> uploadRealisation({
    required Uint8List imageBytes,
    required String price,
    required String coiffeurId,
    required String coiffeurName,
  }) async {
    try {
      // 1. Créer une référence Firestore pour générer un ID unique
      final docRef = _firestore.collection('realisations').doc();
      final realisationId = docRef.id;

      // 2. Encoder l'image en Base64 (sans Firebase Storage)
      final base64Image = base64Encode(imageBytes);
      final imageUrl = 'data:image/jpeg;base64,$base64Image';

      // 3. Créer l'objet RealisationModel
      final newRealisation = RealisationModel(
        id: realisationId,
        coiffeurId: coiffeurId,
        coiffeurName: coiffeurName,
        imageUrl: imageUrl,
        price: price,
        createdAt: DateTime.now(),
      );

      // 4. Sauvegarder dans Firestore
      await docRef.set(newRealisation.toMap());
    } catch (e) {
      throw Exception("Erreur lors de l'enregistrement de la réalisation : $e");
    }
  }
}
