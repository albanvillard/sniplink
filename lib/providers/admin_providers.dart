import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/user_model.dart';

final totalUsersProvider = StreamProvider<int>((ref) {
  return FirebaseFirestore.instance
      .collection('users')
      .snapshots()
      .map((snapshot) => snapshot.docs.length);
});

final totalRealisationsProvider = StreamProvider<int>((ref) {
  return FirebaseFirestore.instance
      .collection('realisations')
      .snapshots()
      .map((snapshot) => snapshot.docs.length);
});

final latestUsersProvider = StreamProvider<List<UserModel>>((ref) {
  return FirebaseFirestore.instance
      .collection('users')
      .orderBy('createdAt', descending: true)
      .limit(20)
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
