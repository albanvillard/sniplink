import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/appointment_model.dart';
import '../utils/appointment_utils.dart';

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

  /// Vérifie strictement l'absence de chevauchement avec tous les RDV non annulés du coiffeur
  /// pour la journée donnée : conflit dès que `newStart < existingEnd && newEnd > existingStart`.
  Future<void> _assertNoOverlap({
    required String coiffeurId,
    required DateTime newStart,
    required DateTime newEnd,
    String? excludeAppointmentId,
  }) async {
    final cleanCoiffeurId = coiffeurId.trim();
    if (cleanCoiffeurId.isEmpty) return;

    final existingSnap = await FirebaseFirestore.instance
        .collection('appointments')
        .where('coiffeurId', isEqualTo: cleanCoiffeurId)
        .get();

    for (final doc in existingSnap.docs) {
      if (excludeAppointmentId != null && doc.id == excludeAppointmentId) {
        continue;
      }
      final other = AppointmentModel.fromMap({
        ...doc.data(),
        'id': doc.id,
      });
      if (isCancelledStatus(other.status)) {
        continue;
      }

      final existingStart = getStartTime(other);
      final sameDay = existingStart.year == newStart.year &&
          existingStart.month == newStart.month &&
          existingStart.day == newStart.day;
      if (!sameDay) continue;

      final existingEnd = getEndTime(other);
      if (hasTimeOverlap(
        newStart: newStart,
        newEnd: newEnd,
        existingStart: existingStart,
        existingEnd: existingEnd,
      )) {
        final range = formatTimeRange(existingStart, existingEnd);
        final conflictLabel = other.status.toLowerCase().trim() == 'blocked'
            ? 'une pause ($range)'
            : 'un rendez-vous existant ($range)';
        throw Exception('Ce créneau chevauche $conflictLabel.');
      }
    }
  }

  Future<void> bookAppointment(AppointmentModel appointment) async {
    state = const AsyncValue.loading();
    try {
      final docRef = appointment.id.isEmpty
          ? FirebaseFirestore.instance.collection('appointments').doc()
          : FirebaseFirestore.instance
              .collection('appointments')
              .doc(appointment.id);

      final exactStart = combineDateAndSlot(
        appointment.date,
        appointment.timeSlot,
      );
      final safeDuration = getDurationMinutes(appointment);
      final exactEnd = exactStart.add(Duration(minutes: safeDuration));

      // Contrôle anti-chevauchement strict côté serveur avant l'écriture
      await _assertNoOverlap(
        coiffeurId: appointment.coiffeurId,
        newStart: exactStart,
        newEnd: exactEnd,
        excludeAppointmentId: appointment.id.isNotEmpty ? appointment.id : null,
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
        durationMinutes: safeDuration,
        date: exactStart,
        timeSlot: appointment.timeSlot.trim(),
        status: appointment.status,
        description: appointment.description,
        note: appointment.note,
      );

      final data = appointmentToSave.toMap();
      data['date'] = Timestamp.fromDate(exactStart);
      data['startTime'] = Timestamp.fromDate(exactStart);
      data['endTime'] = Timestamp.fromDate(exactEnd);
      data['duree'] = safeDuration;
      data['duration'] = formatDurationText(safeDuration);
      data['durationMinutes'] = safeDuration;
      data['price'] = appointment.price;
      data['prix'] = appointment.price;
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
    String newTimeSlot, {
    String? coiffeurId,
    int? durationMinutes,
  }) async {
    state = const AsyncValue.loading();
    try {
      final docRef = FirebaseFirestore.instance
          .collection('appointments')
          .doc(appointmentId);

      String targetCoiffeurId = coiffeurId?.trim() ?? '';
      int resolvedDuration =
          (durationMinutes != null && durationMinutes > 0) ? durationMinutes : 0;

      if (targetCoiffeurId.isEmpty || resolvedDuration <= 0) {
        final snap = await docRef.get();
        if (snap.exists && snap.data() != null) {
          final existing = AppointmentModel.fromMap({
            ...snap.data()!,
            'id': snap.id,
          });
          if (targetCoiffeurId.isEmpty) {
            targetCoiffeurId = existing.coiffeurId;
          }
          if (resolvedDuration <= 0) {
            resolvedDuration = getDurationMinutes(existing);
          }
        }
      }
      if (resolvedDuration <= 0) resolvedDuration = 30;

      final mergedStart = combineDateAndSlot(newDate, newTimeSlot);
      final mergedEnd = mergedStart.add(Duration(minutes: resolvedDuration));

      await _assertNoOverlap(
        coiffeurId: targetCoiffeurId,
        newStart: mergedStart,
        newEnd: mergedEnd,
        excludeAppointmentId: appointmentId,
      );

      await docRef.update({
        'date': Timestamp.fromDate(mergedStart),
        'startTime': Timestamp.fromDate(mergedStart),
        'endTime': Timestamp.fromDate(mergedEnd),
        'timeSlot': newTimeSlot.trim(),
        'duree': resolvedDuration,
        'duration': formatDurationText(resolvedDuration),
        'durationMinutes': resolvedDuration,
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
    int durationMinutes = 30,
  }) async {
    state = const AsyncValue.loading();
    try {
      final safeDuration = durationMinutes > 0 ? durationMinutes : 30;
      final mergedStart = combineDateAndSlot(date, timeSlot);
      final mergedEnd = mergedStart.add(Duration(minutes: safeDuration));

      await _assertNoOverlap(
        coiffeurId: coiffeurId,
        newStart: mergedStart,
        newEnd: mergedEnd,
      );

      final docRef =
          FirebaseFirestore.instance.collection('appointments').doc();

      await docRef.set({
        'id': docRef.id,
        'clientId': 'ADMIN',
        'serviceId': 'PAUSE',
        'serviceName': 'Pause',
        'coiffeurId': coiffeurId,
        'coiffeurName': '',
        'salonId': salonId,
        'price': 0.0,
        'prix': 0.0,
        'duree': safeDuration,
        'duration': formatDurationText(safeDuration),
        'durationMinutes': safeDuration,
        'date': Timestamp.fromDate(mergedStart),
        'startTime': Timestamp.fromDate(mergedStart),
        'endTime': Timestamp.fromDate(mergedEnd),
        'timeSlot': timeSlot.trim(),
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

  /// Met à jour les champs `note` et `notes` d'un rendez-vous dans Firestore.
  Future<void> updateAppointmentNote(
    String appointmentId,
    String newNote,
  ) async {
    state = const AsyncValue.loading();
    try {
      await FirebaseFirestore.instance
          .collection('appointments')
          .doc(appointmentId)
          .update({
        'note': newNote,
        'notes': newNote,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      state = const AsyncValue.data(null);
    } catch (e, stack) {
      state = AsyncValue.error(e, stack);
    }
  }

  /// Crée rapidement un RDV côté Pro dans `appointments` :
  /// - Par défaut (`clientId == 'MANUAL'`, `isManual: true`) : RDV de passage sans fiche client.
  /// - Depuis le Fichier client (`clientId == client.uid`, `isManual: false`, `source: 'en_ligne'`) :
  ///   RDV rattaché au compte inscrit existant, cohérent avec la page Statistiques.
  Future<void> createManualAppointment({
    required String clientName,
    required String coiffeurId,
    required String coiffeurName,
    required String salonId,
    required String serviceId,
    required String serviceName,
    required double price,
    required int durationMinutes,
    required DateTime date,
    required String timeSlot,
    String clientId = 'MANUAL',
    bool isManual = true,
    String source = 'sur_place',
    String clientPhone = '',
    String notes = '',
  }) async {
    state = const AsyncValue.loading();
    try {
      final safeDuration = durationMinutes > 0 ? durationMinutes : 30;
      final exactStart = combineDateAndSlot(date, timeSlot);
      final exactEnd = exactStart.add(Duration(minutes: safeDuration));

      // Vérification stricte des chevauchements avec tous les RDV non annulés du coiffeur
      await _assertNoOverlap(
        coiffeurId: coiffeurId,
        newStart: exactStart,
        newEnd: exactEnd,
      );

      final docRef =
          FirebaseFirestore.instance.collection('appointments').doc();
      final cleanedNote = notes.trim();
      final cleanedPhone = clientPhone.trim();
      final effectiveClientId =
          clientId.trim().isNotEmpty ? clientId.trim() : 'MANUAL';

      await docRef.set({
        'id': docRef.id,
        'clientId': effectiveClientId,
        'isManual': isManual,
        'source': source,
        'clientName': clientName.trim(),
        'clientPhone': cleanedPhone,
        'notes': cleanedNote,
        'note': cleanedNote,
        'coiffeurId': coiffeurId,
        'coiffeurName': coiffeurName,
        'salonId': salonId,
        'serviceId': serviceId,
        'serviceName': serviceName,
        'price': price,
        'prix': price,
        'duree': safeDuration,
        'duration': formatDurationText(safeDuration),
        'durationMinutes': safeDuration,
        'date': Timestamp.fromDate(exactStart),
        'startTime': Timestamp.fromDate(exactStart),
        'endTime': Timestamp.fromDate(exactEnd),
        'timeSlot': formatHourMinute(exactStart),
        'status': 'confirmé',
        'createdAt': FieldValue.serverTimestamp(),
      });

      state = const AsyncValue.data(null);
    } catch (e, stack) {
      state = AsyncValue.error(e, stack);
      rethrow;
    }
  }

  /// Met à jour rapidement le statut d'un rendez-vous (`confirmed`, `completed`, `absent`, `cancelled`).
  Future<void> updateAppointmentStatus(
    String appointmentId,
    String newStatus,
  ) async {
    state = const AsyncValue.loading();
    try {
      await FirebaseFirestore.instance
          .collection('appointments')
          .doc(appointmentId)
          .update({
        'status': newStatus,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      state = const AsyncValue.data(null);
    } catch (e, stack) {
      state = AsyncValue.error(e, stack);
      rethrow;
    }
  }

  /// Supprime définitivement un rendez-vous dans Firestore (`appointments/{id}`).
  Future<void> deleteAppointment(String appointmentId) async {
    state = const AsyncValue.loading();
    try {
      await FirebaseFirestore.instance
          .collection('appointments')
          .doc(appointmentId)
          .delete();
      state = const AsyncValue.data(null);
    } catch (e, stack) {
      state = AsyncValue.error(e, stack);
      rethrow;
    }
  }

  /// Modifie un rendez-vous côté coiffeur (date, horaire, prestation, prix, durée)
  /// en vérifiant d'abord qu'il n'y a aucun chevauchement avec un autre RDV non annulé du coiffeur,
  /// puis met à jour simultanément `serviceId`, `serviceName`, `price`, `prix`, `duree`, `duration`,
  /// `durationMinutes`, `date`, `startTime`, `endTime` et `timeSlot`.
  Future<void> updateAppointmentDetails({
    required AppointmentModel appointment,
    required DateTime newDate,
    required String newTimeSlot,
    required String serviceId,
    required String serviceName,
    required double price,
    required int durationMinutes,
  }) async {
    state = const AsyncValue.loading();
    try {
      final safeDuration = durationMinutes > 0 ? durationMinutes : 30;
      final mergedStart = combineDateAndSlot(newDate, newTimeSlot);
      final mergedEnd = mergedStart.add(Duration(minutes: safeDuration));

      await _assertNoOverlap(
        coiffeurId: appointment.coiffeurId,
        newStart: mergedStart,
        newEnd: mergedEnd,
        excludeAppointmentId: appointment.id,
      );

      await FirebaseFirestore.instance
          .collection('appointments')
          .doc(appointment.id)
          .update({
        'serviceId': serviceId,
        'serviceName': serviceName,
        'price': price,
        'prix': price,
        'duree': safeDuration,
        'duration': formatDurationText(safeDuration),
        'durationMinutes': safeDuration,
        'date': Timestamp.fromDate(mergedStart),
        'startTime': Timestamp.fromDate(mergedStart),
        'endTime': Timestamp.fromDate(mergedEnd),
        'timeSlot': newTimeSlot.trim(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      state = const AsyncValue.data(null);
    } catch (e, stack) {
      state = AsyncValue.error(e, stack);
      rethrow;
    }
  }
}

final bookingProvider = AsyncNotifierProvider<BookingNotifier, void>(() {
  return BookingNotifier();
});

typedef BookedSlotsQuery = ({DateTime date, String coiffeurId});

/// StreamProvider.family qui retourne tous les rendez-vous NON ANNULÉS d'un coiffeur
/// pour une date donnée (avec leurs plages exactes `[startTime, endTime[`).
final coiffeurDayBlockingAppointmentsProvider =
    StreamProvider.family<List<AppointmentModel>, BookedSlotsQuery>(
        (ref, query) {
  final targetDate =
      DateTime(query.date.year, query.date.month, query.date.day);
  final cleanCoiffeurId = query.coiffeurId.trim();
  if (cleanCoiffeurId.isEmpty) {
    return Stream.value(const <AppointmentModel>[]);
  }

  return FirebaseFirestore.instance
      .collection('appointments')
      .where('coiffeurId', isEqualTo: cleanCoiffeurId)
      .snapshots()
      .map((snapshot) {
    final result = <AppointmentModel>[];
    for (final doc in snapshot.docs) {
      final appointment = AppointmentModel.fromMap({
        ...doc.data(),
        'id': doc.id,
      });
      if (isCancelledStatus(appointment.status)) continue;

      final start = getStartTime(appointment);
      if (start.year == targetDate.year &&
          start.month == targetDate.month &&
          start.day == targetDate.day) {
        result.add(appointment);
      }
    }
    result.sort((a, b) => getStartTime(a).compareTo(getStartTime(b)));
    return result;
  });
});

/// StreamProvider.family (rétrocompatibilité) retournant les tranches de 30 min occupées.
final bookedSlotsProvider =
    StreamProvider.family<List<String>, BookedSlotsQuery>((ref, query) {
  final targetDate =
      DateTime(query.date.year, query.date.month, query.date.day);
  final cleanCoiffeurId = query.coiffeurId.trim();
  if (cleanCoiffeurId.isEmpty) {
    return Stream.value(const <String>[]);
  }

  return FirebaseFirestore.instance
      .collection('appointments')
      .where('coiffeurId', isEqualTo: cleanCoiffeurId)
      .snapshots()
      .map((snapshot) {
    final slots = <String>{};
    for (final doc in snapshot.docs) {
      final appointment = AppointmentModel.fromMap({
        ...doc.data(),
        'id': doc.id,
      });
      if (isCancelledStatus(appointment.status)) continue;

      final start = getStartTime(appointment);
      if (start.year != targetDate.year ||
          start.month != targetDate.month ||
          start.day != targetDate.day) {
        continue;
      }

      final end = getEndTime(appointment);
      DateTime cursor = start;
      while (cursor.isBefore(end)) {
        slots.add(formatHourMinute(cursor));
        cursor = cursor.add(const Duration(minutes: 30));
      }
    }
    return slots.toList();
  });
});
