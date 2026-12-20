import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/appointment_model.dart';
import '../models/user_model.dart';
import '../repositories/auth_repository.dart';
import 'barber_provider.dart';

/// Modèle représentant un client unique dans le Mini-CRM du coiffeur pour un espace donné.
class CrmClient {
  final String id;
  final String name;
  final String email;
  final String? phone;
  final int totalAppointments;
  final DateTime? lastAppointmentDate;
  final String? lastServiceName;
  final List<AppointmentModel> appointments;

  const CrmClient({
    required this.id,
    required this.name,
    this.email = '',
    this.phone,
    this.totalAppointments = 0,
    this.lastAppointmentDate,
    this.lastServiceName,
    this.appointments = const [],
  });

  String get initials {
    final cleaned = name.trim();
    if (cleaned.isEmpty) return 'C';
    final parts =
        cleaned.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.length >= 2) {
      return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    }
    return cleaned[0].toUpperCase();
  }

  CrmClient copyWith({
    String? id,
    String? name,
    String? email,
    String? phone,
    int? totalAppointments,
    DateTime? lastAppointmentDate,
    String? lastServiceName,
    List<AppointmentModel>? appointments,
  }) {
    return CrmClient(
      id: id ?? this.id,
      name: name ?? this.name,
      email: email ?? this.email,
      phone: phone ?? this.phone,
      totalAppointments: totalAppointments ?? this.totalAppointments,
      lastAppointmentDate: lastAppointmentDate ?? this.lastAppointmentDate,
      lastServiceName: lastServiceName ?? this.lastServiceName,
      appointments: appointments ?? this.appointments,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CrmClient &&
          runtimeType == other.runtimeType &&
          id == other.id;

  @override
  int get hashCode => id.hashCode;
}

bool _isCancelledStatus(String status) {
  final s = status.toLowerCase().trim();
  return s == 'cancelled' || s == 'annulé';
}

bool _isBlockedStatus(String status) {
  return status.toLowerCase().trim() == 'blocked';
}

/// Provider principal du Mini-CRM Pro : écoute `activeSalonId` et `currentUserId`,
/// récupère les rendez-vous où `coiffeurId == currentUserId` ET `salonId == activeSalonId`,
/// croise chaque `clientId` unique avec la collection `users`, et calcule ses statistiques.
final salonClientsProvider = StreamProvider<List<CrmClient>>((ref) {
  final userModel = ref.watch(userModelProvider).value;
  final activeSalon = ref.watch(activeSalonProvider);
  final authUid = FirebaseAuth.instance.currentUser?.uid ??
      ref.watch(authStateChangesProvider).value?.uid ??
      '';

  final currentUserId =
      (userModel != null && userModel.id.isNotEmpty) ? userModel.id : authUid;
  final activeSalonId =
      (userModel?.activeSalonId?.trim().isNotEmpty == true)
          ? userModel!.activeSalonId!.trim()
          : (activeSalon?.id.trim() ?? '');

  if (currentUserId.isEmpty || activeSalonId.isEmpty) {
    return Stream.value(const <CrmClient>[]);
  }

  final firestore = FirebaseFirestore.instance;

  return firestore
      .collection('appointments')
      .where('coiffeurId', isEqualTo: currentUserId)
      .where('salonId', isEqualTo: activeSalonId)
      .snapshots()
      .asyncMap((snapshot) async {
    // 1. Regrouper les rendez-vous par clientId unique (en ignorant 'ADMIN', 'MANUAL', isManual ou vide)
    final Map<String, List<AppointmentModel>> appointmentsByClient = {};

    for (final doc in snapshot.docs) {
      final appointment = AppointmentModel.fromMap({
        ...doc.data(),
        'id': doc.id,
      });

      final clientId = appointment.clientId.trim();
      final upperClientId = clientId.toUpperCase();
      if (clientId.isEmpty ||
          upperClientId == 'ADMIN' ||
          upperClientId == 'MANUAL' ||
          appointment.isManual ||
          _isBlockedStatus(appointment.status)) {
        continue;
      }

      appointmentsByClient.putIfAbsent(clientId, () => []).add(appointment);
    }

    if (appointmentsByClient.isEmpty) {
      return const <CrmClient>[];
    }

    // 2. Récupérer en parallèle les documents `users/{clientId}` et construire chaque fiche CrmClient
    final clientFutures = appointmentsByClient.entries.map((entry) async {
      final clientId = entry.key;
      final clientAppointments = List<AppointmentModel>.from(entry.value);

      // Tri du plus récent au plus ancien
      clientAppointments.sort((a, b) {
        final dateCmp = b.date.compareTo(a.date);
        if (dateCmp != 0) return dateCmp;
        return b.timeSlot.compareTo(a.timeSlot);
      });

      // Calcul du nombre total de RDV hors annulés
      final nonCancelledAppointments = clientAppointments
          .where((a) => !_isCancelledStatus(a.status))
          .toList();
      final totalVisits = nonCancelledAppointments.length;

      // Date du dernier rendez-vous (hors annulé si disponible, sinon le plus récent)
      final DateTime? lastDate = nonCancelledAppointments.isNotEmpty
          ? nonCancelledAppointments.first.date
          : (clientAppointments.isNotEmpty
              ? clientAppointments.first.date
              : null);

      final String? lastService = nonCancelledAppointments.isNotEmpty
          ? nonCancelledAppointments.first.serviceName
          : (clientAppointments.isNotEmpty
              ? clientAppointments.first.serviceName
              : null);

      // Lecture du profil dans la collection `users`
      UserModel? clientUser;
      try {
        final userDoc =
            await firestore.collection('users').doc(clientId).get();
        if (userDoc.exists && userDoc.data() != null) {
          clientUser = UserModel.fromMap({
            ...userDoc.data()!,
            'id': userDoc.id,
          });
        }
      } catch (_) {}

      // Résolution du nom, email et téléphone
      final fullNameFromUser =
          '${clientUser?.firstName ?? ''} ${clientUser?.lastName ?? ''}'.trim();
      final nameFromAppointments = clientAppointments
          .map((a) => a.clientName?.trim() ?? '')
          .firstWhere((n) => n.isNotEmpty, orElse: () => '');
      final shortId =
          clientId.length > 5 ? clientId.substring(0, 5) : clientId;

      final resolvedName =
          (clientUser != null && clientUser.displayName.trim().isNotEmpty)
              ? clientUser.displayName.trim()
              : (fullNameFromUser.isNotEmpty
                  ? fullNameFromUser
                  : (nameFromAppointments.isNotEmpty
                      ? nameFromAppointments
                      : 'Client #$shortId'));

      final resolvedEmail = clientUser?.email.trim() ?? '';
      final resolvedPhone = clientUser?.phoneNumber?.trim();

      return CrmClient(
        id: clientId,
        name: resolvedName,
        email: resolvedEmail,
        phone: (resolvedPhone != null && resolvedPhone.isNotEmpty)
            ? resolvedPhone
            : null,
        totalAppointments: totalVisits,
        lastAppointmentDate: lastDate,
        lastServiceName: lastService,
        appointments: clientAppointments,
      );
    });

    final clientsList = await Future.wait(clientFutures);

    // Tri de l'annuaire par dernier rendez-vous décroissant
    clientsList.sort((a, b) {
      if (a.lastAppointmentDate == null && b.lastAppointmentDate == null) {
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      }
      if (a.lastAppointmentDate == null) return 1;
      if (b.lastAppointmentDate == null) return -1;
      return b.lastAppointmentDate!.compareTo(a.lastAppointmentDate!);
    });

    return clientsList;
  });
});

/// Provider de l'Annuaire (rétrocompatibilité) : redirige vers `salonClientsProvider`
final coiffeurClientsProvider =
    FutureProvider.family<List<CrmClient>, String>((ref, coiffeurId) {
  return ref.watch(salonClientsProvider.future);
});

/// Tuple identifiant la relation client / coiffeur pour l'historique
typedef ClientHistoryQuery = ({String clientId, String coiffeurId});

/// Provider d'Historique : récupère tous les rendez-vous entre un client et un coiffeur
/// dans l'espace actif, triés par date décroissante (du plus récent au plus ancien).
final clientHistoryProvider =
    StreamProvider.family<List<AppointmentModel>, ClientHistoryQuery>(
        (ref, query) {
  final userModel = ref.watch(userModelProvider).value;
  final activeSalon = ref.watch(activeSalonProvider);
  final activeSalonId =
      (userModel?.activeSalonId?.trim().isNotEmpty == true)
          ? userModel!.activeSalonId!.trim()
          : (activeSalon?.id.trim() ?? '');

  final upperClientId = query.clientId.trim().toUpperCase();
  if (query.coiffeurId.trim().isEmpty ||
      upperClientId.isEmpty ||
      upperClientId == 'MANUAL' ||
      upperClientId == 'ADMIN') {
    return Stream.value([]);
  }

  Query<Map<String, dynamic>> firestoreQuery = FirebaseFirestore.instance
      .collection('appointments')
      .where('coiffeurId', isEqualTo: query.coiffeurId)
      .where('clientId', isEqualTo: query.clientId);

  if (activeSalonId.isNotEmpty) {
    firestoreQuery =
        firestoreQuery.where('salonId', isEqualTo: activeSalonId);
  }

  return firestoreQuery.snapshots().map((snapshot) {
    final appointments = snapshot.docs.map((doc) {
      return AppointmentModel.fromMap({
        ...doc.data(),
        'id': doc.id,
      });
    }).toList();

    appointments.sort((a, b) {
      final dateCmp = b.date.compareTo(a.date);
      if (dateCmp != 0) return dateCmp;
      return b.timeSlot.compareTo(a.timeSlot);
    });

    return appointments;
  });
});
