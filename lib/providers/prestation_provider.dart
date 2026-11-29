import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/prestation_model.dart';
import '../repositories/auth_repository.dart';
import 'barber_provider.dart';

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

/// StreamProvider filtré par l'identifiant du salon (`salonId`)
final salonServicesProvider =
    StreamProvider.family<List<PrestationModel>, String>((ref, salonId) {
  final targetSalonId = salonId.trim();
  if (targetSalonId.isEmpty) {
    return Stream.value([]);
  }

  return FirebaseFirestore.instance
      .collection('prestations')
      .where('salonId', isEqualTo: targetSalonId)
      .snapshots()
      .map((snapshot) {
    return snapshot.docs
        .map((doc) => PrestationModel.fromMap(doc.data(), doc.id))
        .toList();
  });
});

/// StreamProvider réactif qui écoute `activeSalonId` du Pro connecté
/// et retourne uniquement les prestations de l'espace de travail actif.
final activeSalonServicesProvider = StreamProvider<List<PrestationModel>>((ref) {
  final userModel = ref.watch(userModelProvider).value;
  final activeSalon = ref.watch(activeSalonProvider);
  final activeSalonId =
      (userModel?.activeSalonId?.trim().isNotEmpty == true)
          ? userModel!.activeSalonId!.trim()
          : (activeSalon?.id.trim() ?? '');

  if (activeSalonId.isEmpty) {
    return Stream.value([]);
  }

  return FirebaseFirestore.instance
      .collection('prestations')
      .where('salonId', isEqualTo: activeSalonId)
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
