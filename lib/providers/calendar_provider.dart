import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/appointment_model.dart';

bool _isSameDay(DateTime a, DateTime b) {
  final localA = a.toLocal();
  final localB = b.toLocal();
  return (localA.year == localB.year &&
          localA.month == localB.month &&
          localA.day == localB.day) ||
      (a.year == b.year && a.month == b.month && a.day == b.day);
}

final coiffeurAppointmentsProvider =
    StreamProvider.family<List<AppointmentModel>, String>((ref, coiffeurId) {
  return FirebaseFirestore.instance
      .collection('appointments')
      .where('coiffeurId', isEqualTo: coiffeurId)
      .snapshots()
      .map((snapshot) {
    final appointments = snapshot.docs.map((doc) {
      return AppointmentModel.fromMap({
        ...doc.data(),
        'id': doc.id,
      });
    }).toList();

    appointments.sort((a, b) {
      final dateCmp = a.date.compareTo(b.date);
      if (dateCmp != 0) return dateCmp;
      return a.timeSlot.compareTo(b.timeSlot);
    });

    return appointments;
  });
});

/// Provider filtrant strictement les rendez-vous d'un coiffeur pour un jour précis
final coiffeurDailyAppointmentsProvider = StreamProvider.family<
    List<AppointmentModel>,
    ({String coiffeurId, DateTime date})>((ref, arg) {
  return FirebaseFirestore.instance
      .collection('appointments')
      .where('coiffeurId', isEqualTo: arg.coiffeurId)
      .snapshots()
      .map((snapshot) {
    final appointments = snapshot.docs
        .map((doc) => AppointmentModel.fromMap({
              ...doc.data(),
              'id': doc.id,
            }))
        .where((app) => _isSameDay(app.date, arg.date))
        .toList();

    appointments.sort((a, b) => a.timeSlot.compareTo(b.timeSlot));
    return appointments;
  });
});
