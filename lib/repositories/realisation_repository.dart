import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/realisation_model.dart';
import 'auth_repository.dart';

// Provider pour Firebase Storage
final firebaseStorageProvider = Provider<FirebaseStorage>((ref) {
  return FirebaseStorage.instance;
});

// Provider pour le RealisationRepository
final realisationRepositoryProvider = Provider<RealisationRepository>((ref) {
  return RealisationRepository(
    firestore: ref.watch(firestoreProvider),
    storage: ref.watch(firebaseStorageProvider),
  );
});

class RealisationRepository {
  final FirebaseFirestore _firestore;
  final FirebaseStorage _storage;

  RealisationRepository({
    required FirebaseFirestore firestore,
    required FirebaseStorage storage,
  })  : _firestore = firestore,
        _storage = storage;

  /// Upload une nouvelle réalisation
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

      // 2. Préparer le chemin dans Firebase Storage
      final storageRef = _storage.ref().child('realisations').child('$realisationId.jpg');

      // 3. Uploader le fichier physique
      await storageRef.putData(imageBytes);

      // 4. Récupérer l'URL publique de téléchargement
      final imageUrl = await storageRef.getDownloadURL();

      // 5. Créer l'objet RealisationModel
      final newRealisation = RealisationModel(
        id: realisationId,
        coiffeurId: coiffeurId,
        coiffeurName: coiffeurName,
        imageUrl: imageUrl,
        price: price,
        createdAt: DateTime.now(),
      );

      // 6. Sauvegarder dans Firestore
      await docRef.set(newRealisation.toMap());
    } catch (e) {
      throw Exception("Erreur lors de l'upload de la réalisation : $e");
    }
  }
}
