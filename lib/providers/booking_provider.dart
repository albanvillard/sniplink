import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/appointment_model.dart';

/// Notifier Riverpod qui conserve la date sélectionnée dans le calendrier de réservation
class SelectedDateNotifier extends Notifier<DateTime> {
  @override
  DateTime build() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  void setDate(DateTime date) {
    state = DateTime(date.year, date.month, date.day);
  }
}

final selectedDateProvider =
    NotifierProvider<SelectedDateNotifier, DateTime>(() {
  return SelectedDateNotifier();
});

class BookingNotifier extends AsyncNotifier<void> {
  @override
  Future<void> build() async {
    // Initial state is nothing
  }

  Future<void> bookAppointment(AppointmentModel appointment) async {
    state = const AsyncValue.loading();
    try {
      final docRef = appointment.id.isEmpty
          ? FirebaseFirestore.instance.collection('appointments').doc()
          : FirebaseFirestore.instance.collection('appointments').doc(appointment.id);

      // Fusion propre de la date et de l'heure du créneau
      final parts = appointment.timeSlot.split(':');
      final hour = parts.isNotEmpty ? int.tryParse(parts[0]) ?? 0 : 0;
      final minute = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
      final exactDateTime = DateTime(
        appointment.date.year,
        appointment.date.month,
        appointment.date.day,
        hour,
        minute,
      );

      final appointmentToSave = AppointmentModel(
        id: docRef.id,
        clientId: appointment.clientId,
        clientName: appointment.clientName,
        serviceId: appointment.serviceId,
        serviceName: appointment.serviceName,
        coiffeurId: appointment.coiffeurId,
        coiffeurName: appointment.coiffeurName,
        salonId: appointment.salonId,
        price: appointment.price,
        date: exactDateTime,
        timeSlot: appointment.timeSlot,
        status: appointment.status,
        description: appointment.description,
        note: appointment.note,
      );

      final data = appointmentToSave.toMap();
      data['date'] = Timestamp.fromDate(exactDateTime);
      data['createdAt'] = FieldValue.serverTimestamp();

      await docRef.set(data);
      state = const AsyncValue.data(null);
    } catch (e, stack) {
      state = AsyncValue.error(e, stack);
      rethrow;
    }
  }

  /// Annule un rendez-vous en passant son statut à `cancelled` (sans supprimer le document).
  Future<void> cancelAppointment(String appointmentId) async {
    state = const AsyncValue.loading();
    try {
      await FirebaseFirestore.instance
          .collection('appointments')
          .doc(appointmentId)
          .update({
        'status': 'cancelled',
        'updatedAt': FieldValue.serverTimestamp(),
      });
      state = const AsyncValue.data(null);
    } catch (e, stack) {
      state = AsyncValue.error(e, stack);
      rethrow;
    }
  }

  /// Reprogramme un rendez-vous avec une nouvelle date, un nouvel horaire et le statut `confirmed`.
  Future<void> rescheduleAppointment(
    String appointmentId,
    DateTime newDate,
    String newTimeSlot,
  ) async {
    state = const AsyncValue.loading();
    try {
      final parts = newTimeSlot.split(':');
      final hour = parts.isNotEmpty ? int.tryParse(parts[0]) ?? 0 : 0;
      final minute = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
      final mergedDate =
          DateTime(newDate.year, newDate.month, newDate.day, hour, minute);

      await FirebaseFirestore.instance
          .collection('appointments')
          .doc(appointmentId)
          .update({
        'date': Timestamp.fromDate(mergedDate),
        'timeSlot': newTimeSlot,
        'status': 'confirmed',
        'updatedAt': FieldValue.serverTimestamp(),
      });
      state = const AsyncValue.data(null);
    } catch (e, stack) {
      state = AsyncValue.error(e, stack);
      rethrow;
    }
  }

  /// Bloque un créneau (pause / indisponibilité) dans la collection `appointments`.
  Future<void> blockTimeSlot(
    DateTime date,
    String timeSlot,
    String coiffeurId, {
    String salonId = '',
  }) async {
    state = const AsyncValue.loading();
    try {
      final docRef =
          FirebaseFirestore.instance.collection('appointments').doc();
      final parts = timeSlot.split(':');
      final hour = parts.isNotEmpty ? int.tryParse(parts[0]) ?? 0 : 0;
      final minute = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
      final mergedDate = DateTime(date.year, date.month, date.day, hour, minute);

      await docRef.set({
        'id': docRef.id,
        'clientId': 'ADMIN',
        'serviceId': 'PAUSE',
        'serviceName': 'Pause',
        'coiffeurId': coiffeurId,
        'coiffeurName': '',
        'salonId': salonId,
        'price': 0.0,
        'date': Timestamp.fromDate(mergedDate),
        'timeSlot': timeSlot,
        'status': 'blocked',
        'createdAt': FieldValue.serverTimestamp(),
      });
      state = const AsyncValue.data(null);
    } catch (e, stack) {
      state = AsyncValue.error(e, stack);
      rethrow;
    }
  }

  /// Supprime un créneau bloqué (pause) de Firestore.
  Future<void> unblockTimeSlot(String appointmentId) async {
    state = const AsyncValue.loading();
    try {
      await FirebaseFirestore.instance
          .collection('appointments')
          .doc(appointmentId)
          .delete();
      state = const AsyncValue.data(null);
    } catch (e, stack) {
      state = AsyncValue.error(e, stack);
    }
  }

  /// Met à jour uniquement le champ `note` d'un rendez-vous dans Firestore.
  Future<void> updateAppointmentNote(
    String appointmentId,
    String newNote,
  ) async {
    state = const AsyncValue.loading();
    try {
      await FirebaseFirestore.instance
          .collection('appointments')
          .doc(appointmentId)
          .update({'note': newNote});
      state = const AsyncValue.data(null);
    } catch (e, stack) {
      state = AsyncValue.error(e, stack);
    }
  }
}

final bookingProvider = AsyncNotifierProvider<BookingNotifier, void>(() {
  return BookingNotifier();
});

typedef BookedSlotsQuery = ({DateTime date, String coiffeurId});

const Set<String> _blockingStatuses = {
  'confirmed',
  'pending',
  'blocked',
  // Rétrocompatibilité avec les anciens statuts en français
  'confirmé',
  'en attente',
};

/// StreamProvider.family qui retourne la liste des `timeSlot` déjà réservés
/// ou bloqués (`confirmed`, `pending`, `blocked`) pour un coiffeur et une date donnés.
final bookedSlotsProvider =
    StreamProvider.family<List<String>, BookedSlotsQuery>((ref, query) {
  final targetDate =
      DateTime(query.date.year, query.date.month, query.date.day);

  return FirebaseFirestore.instance
      .collection('appointments')
      .where('coiffeurId', isEqualTo: query.coiffeurId)
      .snapshots()
      .map((snapshot) {
    final slots = <String>{};
    for (final doc in snapshot.docs) {
      final appointment = AppointmentModel.fromMap({
        ...doc.data(),
        'id': doc.id,
      });
      final appDate = DateTime(
        appointment.date.year,
        appointment.date.month,
        appointment.date.day,
      );
      final normalizedStatus = appointment.status.toLowerCase().trim();
      final isBlockingStatus = _blockingStatuses.contains(normalizedStatus);
      if (isBlockingStatus &&
          appDate == targetDate &&
          appointment.timeSlot.trim().isNotEmpty) {
        slots.add(appointment.timeSlot.trim());
      }
    }
    return slots.toList();
  });
});
