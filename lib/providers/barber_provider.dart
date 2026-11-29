import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/salon_model.dart';
import '../models/user_model.dart';
import '../repositories/auth_repository.dart';

/// Notifier qui capture le paramètre d'URL `?salon=...` au lancement de l'application
/// et permet de le remettre à `null` une fois la redirection effectuée.
class PendingSalonIdNotifier extends Notifier<String?> {
  @override
  String? build() {
    final raw = Uri.base.queryParameters['salon']?.trim();
    return (raw != null && raw.isNotEmpty) ? raw : null;
  }

  @override
  set state(String? value) {
    super.state = value;
  }

  void clear() {
    super.state = null;
  }
}

final pendingSalonIdProvider =
    NotifierProvider<PendingSalonIdNotifier, String?>(() {
  return PendingSalonIdNotifier();
});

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

/// Écoute en temps réel un salon spécifique par son ID.
final salonByIdProvider = StreamProvider.family<SalonModel?, String>((ref, id) {
  if (id.trim().isEmpty) {
    return Stream.value(null);
  }
  return FirebaseFirestore.instance
      .collection('salons')
      .doc(id)
      .snapshots()
      .map((doc) {
    if (!doc.exists || doc.data() == null) return null;
    return SalonModel.fromMap(doc.data()!, docId: doc.id);
  });
});

/// Retourne la liste des salons appartenant à l'utilisateur connecté (via user.salonIds ou staffIds).
final userSalonsProvider = Provider<List<SalonModel>>((ref) {
  final userModel = ref.watch(userModelProvider).value;
  final allSalons = ref.watch(salonsListProvider).value ?? const <SalonModel>[];
  if (userModel == null) return const <SalonModel>[];

  final salonIdsSet = userModel.salonIds.toSet();
  return allSalons.where((salon) {
    return salonIdsSet.contains(salon.id) ||
        salon.ownerId == userModel.id ||
        salon.staffIds.contains(userModel.id);
  }).toList();
});

/// Retourne l'espace (SalonModel) actuellement actif pour le Pro connecté.
final activeSalonProvider = Provider<SalonModel?>((ref) {
  final userModel = ref.watch(userModelProvider).value;
  final userSalons = ref.watch(userSalonsProvider);
  if (userModel == null) return null;

  final activeId = userModel.activeSalonId?.trim() ?? '';
  if (activeId.isNotEmpty) {
    for (final salon in userSalons) {
      if (salon.id == activeId) return salon;
    }
    final directSalon = ref.watch(salonByIdProvider(activeId)).value;
    if (directSalon != null) return directSalon;
  }

  if (userSalons.isNotEmpty) {
    return userSalons.first;
  }
  return null;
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
