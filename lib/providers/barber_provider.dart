import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/salon_model.dart';
import '../models/user_model.dart';

/// Écoute en temps réel la liste des établissements depuis la collection Firestore `salons`.
final salonsListProvider = StreamProvider<List<SalonModel>>((ref) {
  return FirebaseFirestore.instance
      .collection('salons')
      .snapshots()
      .map((snapshot) {
    return snapshot.docs.map((doc) {
      return SalonModel.fromMap(doc.data(), docId: doc.id);
    }).toList();
  });
});

final barbersListProvider = StreamProvider<List<UserModel>>((ref) {
  return FirebaseFirestore.instance
      .collection('users')
      .where('role', whereIn: ['coiffeur', 'pro'])
      .snapshots()
      .map((snapshot) {
    return snapshot.docs.map((doc) {
      return UserModel.fromMap({
        ...doc.data(),
        'id': doc.id,
      });
    }).toList();
  });
});

/// Écoute en temps réel le profil (et les horaires) d'un coiffeur par son ID.
final barberProvider = StreamProvider.family<UserModel?, String>((ref, id) {
  if (id.trim().isEmpty) {
    return Stream.value(null);
  }
  return FirebaseFirestore.instance
      .collection('users')
      .doc(id)
      .snapshots()
      .map((doc) {
    if (!doc.exists || doc.data() == null) return null;
    return UserModel.fromMap({
      ...doc.data()!,
      'id': doc.id,
    });
  });
});
