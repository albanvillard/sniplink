import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/prestation_model.dart';

/// StreamProvider global qui écoute toutes les prestations de la collection Firestore `prestations`
final prestationsProvider = StreamProvider<List<PrestationModel>>((ref) {
  return FirebaseFirestore.instance
      .collection('prestations')
      .snapshots()
      .map((snapshot) {
    return snapshot.docs
        .map((doc) => PrestationModel.fromMap(doc.data(), doc.id))
        .toList();
  });
});

/// StreamProvider filtré par l'identifiant du coiffeur connecté (coiffeurId)
final coiffeurServicesProvider =
    StreamProvider.family<List<PrestationModel>, String>((ref, coiffeurId) {
  if (coiffeurId.trim().isEmpty) {
    return Stream.value([]);
  }

  return FirebaseFirestore.instance
      .collection('prestations')
      .where('coiffeurId', isEqualTo: coiffeurId)
      .snapshots()
      .map((snapshot) {
    return snapshot.docs
        .map((doc) => PrestationModel.fromMap(doc.data(), doc.id))
        .toList();
  });
});
