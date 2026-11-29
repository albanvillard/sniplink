import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/realisation_model.dart';

final feedProvider = StreamProvider<List<RealisationModel>>((ref) {
  return FirebaseFirestore.instance
      .collection('realisations')
      .orderBy('createdAt', descending: true)
      .snapshots()
      .map((snapshot) {
    return snapshot.docs.map((doc) {
      return RealisationModel.fromMap({
        ...doc.data(),
        'id': doc.id,
      });
    }).toList();
  });
});
