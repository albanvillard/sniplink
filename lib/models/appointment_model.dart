import 'package:cloud_firestore/cloud_firestore.dart';

class AppointmentModel {
  final String id;
  final String clientId;
  final String? clientName;
  final String? serviceId;
  final String? serviceName;
  final String coiffeurId;
  final String coiffeurName;
  final String salonId;
  final double price;
  final DateTime date;
  final String timeSlot;
  final String status;
  final String? description;
  final String? note;

  AppointmentModel({
    required this.id,
    required this.clientId,
    this.clientName,
    this.serviceId,
    this.serviceName,
    required this.coiffeurId,
    required this.coiffeurName,
    this.salonId = '',
    required this.price,
    required this.date,
    required this.timeSlot,
    this.status = "pending",
    this.description,
    this.note,
  });

  AppointmentModel copyWith({
    String? id,
    String? clientId,
    String? clientName,
    String? serviceId,
    String? serviceName,
    String? coiffeurId,
    String? coiffeurName,
    String? salonId,
    double? price,
    DateTime? date,
    String? timeSlot,
    String? status,
    String? description,
    String? note,
  }) {
    return AppointmentModel(
      id: id ?? this.id,
      clientId: clientId ?? this.clientId,
      clientName: clientName ?? this.clientName,
      serviceId: serviceId ?? this.serviceId,
      serviceName: serviceName ?? this.serviceName,
      coiffeurId: coiffeurId ?? this.coiffeurId,
      coiffeurName: coiffeurName ?? this.coiffeurName,
      salonId: salonId ?? this.salonId,
      price: price ?? this.price,
      date: date ?? this.date,
      timeSlot: timeSlot ?? this.timeSlot,
      status: status ?? this.status,
      description: description ?? this.description,
      note: note ?? this.note,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'clientId': clientId,
      if (clientName != null) 'clientName': clientName,
      if (serviceId != null) 'serviceId': serviceId,
      if (serviceName != null) 'serviceName': serviceName,
      'coiffeurId': coiffeurId,
      'coiffeurName': coiffeurName,
      'salonId': salonId,
      'price': price,
      'date': Timestamp.fromDate(date),
      'timeSlot': timeSlot,
      'status': status,
      if (description != null) 'description': description,
      if (note != null) 'note': note,
    };
  }

  Map<String, dynamic> toJson() => toMap();

  factory AppointmentModel.fromMap(Map<String, dynamic> map) {
    final timeSlot = map['timeSlot']?.toString() ?? '';

    DateTime parseDate(dynamic raw, String slot) {
      DateTime parsed;
      if (raw is Timestamp) {
        parsed = raw.toDate();
      } else if (raw is DateTime) {
        parsed = raw;
      } else if (raw is String) {
        parsed = DateTime.tryParse(raw) ?? DateTime(1970, 1, 1);
      } else if (raw is int) {
        parsed = DateTime.fromMillisecondsSinceEpoch(raw);
      } else if (raw is Map) {
        final seconds = raw['seconds'] ?? raw['_seconds'];
        if (seconds is int) {
          parsed = DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
        } else {
          parsed = DateTime(1970, 1, 1);
        }
      } else {
        try {
          final dynamic dyn = raw;
          parsed = dyn.toDate() as DateTime;
        } catch (_) {
          parsed = DateTime(1970, 1, 1);
        }
      }

      // Si un timeSlot est présent (ex: "14:30"), on synchronise l'heure et la minute exactes
      if (slot.contains(':')) {
        final parts = slot.split(':');
        final hour = int.tryParse(parts[0]) ?? parsed.hour;
        final minute = parts.length > 1
            ? (int.tryParse(parts[1]) ?? parsed.minute)
            : parsed.minute;
        parsed = DateTime(parsed.year, parsed.month, parsed.day, hour, minute);
      }

      return parsed;
    }

    return AppointmentModel(
      id: (map['id'] ?? '').toString(),
      clientId: (map['clientId'] ?? '').toString(),
      clientName: map['clientName']?.toString(),
      serviceId: map['serviceId']?.toString(),
      serviceName: map['serviceName']?.toString(),
      coiffeurId: (map['coiffeurId'] ?? '').toString(),
      coiffeurName: (map['coiffeurName'] ?? '').toString(),
      salonId: (map['salonId'] ?? '').toString(),
      price: (map['price'] as num?)?.toDouble() ?? 0.0,
      date: parseDate(map['date'], timeSlot),
      timeSlot: timeSlot,
      status: (map['status'] ?? 'pending').toString(),
      description: map['description']?.toString(),
      note: map['note']?.toString(),
    );
  }
}
