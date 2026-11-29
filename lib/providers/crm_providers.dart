import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/appointment_model.dart';

/// Modèle représentant un client unique dans le Mini-CRM du coiffeur.
class CrmClient {
  final String id;
  final String name;
  final int totalAppointments;
  final DateTime? lastAppointmentDate;
  final String? lastServiceName;

  const CrmClient({
    required this.id,
    required this.name,
    this.totalAppointments = 1,
    this.lastAppointmentDate,
    this.lastServiceName,
  });

  CrmClient copyWith({
    String? id,
    String? name,
    int? totalAppointments,
    DateTime? lastAppointmentDate,
    String? lastServiceName,
  }) {
    return CrmClient(
      id: id ?? this.id,
      name: name ?? this.name,
      totalAppointments: totalAppointments ?? this.totalAppointments,
      lastAppointmentDate: lastAppointmentDate ?? this.lastAppointmentDate,
      lastServiceName: lastServiceName ?? this.lastServiceName,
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

/// Provider de l'Annuaire : écoute la collection `appointments` du coiffeur
/// et retourne une liste dédoublonnée des clients ayant déjà pris rendez-vous.
final coiffeurClientsProvider =
    StreamProvider.family<List<CrmClient>, String>((ref, coiffeurId) {
  if (coiffeurId.trim().isEmpty) {
    return Stream.value([]);
  }

  return FirebaseFirestore.instance
      .collection('appointments')
      .where('coiffeurId', isEqualTo: coiffeurId)
      .snapshots()
      .map((snapshot) {
    final Map<String, CrmClient> uniqueClients = {};

    for (final doc in snapshot.docs) {
      final appointment = AppointmentModel.fromMap({
        ...doc.data(),
        'id': doc.id,
      });

      // On ignore les documents techniques de blocage de pause
      final clientId = appointment.clientId.trim();
      if (clientId.isEmpty || clientId == 'ADMIN') {
        continue;
      }

      final fallbackName = clientId.length > 5
          ? 'Client #${clientId.substring(0, 5)}'
          : 'Client #$clientId';
      final directName = appointment.clientName?.trim();
      final clientName = (directName != null && directName.isNotEmpty)
          ? directName
          : fallbackName;

      final existing = uniqueClients[clientId];
      if (existing == null) {
        uniqueClients[clientId] = CrmClient(
          id: clientId,
          name: clientName,
          totalAppointments: 1,
          lastAppointmentDate: appointment.date,
          lastServiceName: appointment.serviceName,
        );
      } else {
        final isMoreRecent = existing.lastAppointmentDate == null ||
            appointment.date.isAfter(existing.lastAppointmentDate!);

        // On conserve le nom le plus explicite si présent
        final bestName = (existing.name.startsWith('Client #') &&
                !clientName.startsWith('Client #'))
            ? clientName
            : existing.name;

        uniqueClients[clientId] = CrmClient(
          id: clientId,
          name: bestName,
          totalAppointments: existing.totalAppointments + 1,
          lastAppointmentDate: isMoreRecent
              ? appointment.date
              : existing.lastAppointmentDate,
          lastServiceName: isMoreRecent
              ? (appointment.serviceName ?? existing.lastServiceName)
              : existing.lastServiceName,
        );
      }
    }

    // Tri de l'annuaire par dernier rendez-vous décroissant
    final clientsList = uniqueClients.values.toList()
      ..sort((a, b) {
        if (a.lastAppointmentDate == null && b.lastAppointmentDate == null) {
          return a.name.compareTo(b.name);
        }
        if (a.lastAppointmentDate == null) return 1;
        if (b.lastAppointmentDate == null) return -1;
        return b.lastAppointmentDate!.compareTo(a.lastAppointmentDate!);
      });

    return clientsList;
  });
});

/// Tuple identifiant la relation client / coiffeur pour l'historique
typedef ClientHistoryQuery = ({String clientId, String coiffeurId});

/// Provider d'Historique : récupère tous les rendez-vous entre un client et un coiffeur
/// spécifique, triés par date décroissante (du plus récent au plus ancien).
final clientHistoryProvider =
    StreamProvider.family<List<AppointmentModel>, ClientHistoryQuery>(
        (ref, query) {
  if (query.coiffeurId.trim().isEmpty || query.clientId.trim().isEmpty) {
    return Stream.value([]);
  }

  return FirebaseFirestore.instance
      .collection('appointments')
      .where('coiffeurId', isEqualTo: query.coiffeurId)
      .where('clientId', isEqualTo: query.clientId)
      .snapshots()
      .map((snapshot) {
    final appointments = snapshot.docs.map((doc) {
      return AppointmentModel.fromMap({
        ...doc.data(),
        'id': doc.id,
      });
    }).toList();

    // Tri côté client : du plus récent au plus ancien (évite de requérir un index composite Firestore)
    appointments.sort((a, b) {
      final dateCmp = b.date.compareTo(a.date);
      if (dateCmp != 0) return dateCmp;
      return b.timeSlot.compareTo(a.timeSlot);
    });

    return appointments;
  });
});

