import 'package:cloud_firestore/cloud_firestore.dart';
import '../utils/appointment_utils.dart';

class AppointmentModel {
  final String id;
  final String clientId;
  final String? clientName;
  final String? clientPhone;
  final bool isManual;
  final String? source; // 'sur_place', 'instagram', 'telephone', 'autre'
  final String? serviceId;
  final String? serviceName;
  final String coiffeurId;
  final String coiffeurName;
  final String salonId;
  final double price;
  final int durationMinutes;
  final DateTime date;
  final String timeSlot;
  final String status;
  final String? description;
  final String? note;

  AppointmentModel({
    required this.id,
    required this.clientId,
    this.clientName,
    this.clientPhone,
    this.isManual = false,
    this.source,
    this.serviceId,
    this.serviceName,
    required this.coiffeurId,
    required this.coiffeurName,
    this.salonId = '',
    required this.price,
    this.durationMinutes = 30,
    required this.date,
    required this.timeSlot,
    this.status = "pending",
    this.description,
    this.note,
  });

  /// Extrait une durée en minutes depuis un int (ex: 45) ou une chaîne (ex: "45 min", "1h30").
  static int parseDurationMinutes(dynamic raw, {int fallback = 30}) {
    return parseDurationMinutesValue(raw, fallback: fallback);
  }

  /// Indique que `clientId` n'est pas un UID de compte Firestore `users/{uid}` (`MANUAL` ou `ADMIN`).
  bool get isSyntheticClient {
    final normalized = clientId.trim().toUpperCase();
    return normalized == 'MANUAL' || normalized == 'ADMIN' || normalized.isEmpty;
  }

  /// Libellé discret de provenance pour un RDV de passage (`De passage`, `Instagram`, `Téléphone`).
  String? get manualSourceLabel {
    if (!isManual && clientId.trim().toUpperCase() != 'MANUAL') return null;
    switch ((source ?? '').toLowerCase().trim()) {
      case 'instagram':
        return 'Instagram';
      case 'telephone':
      case 'téléphone':
        return 'Téléphone';
      case 'sur_place':
      case 'autre':
      default:
        return 'De passage';
    }
  }

  DateTime get startTime => date;

  /// Heure de fin calculée systématiquement à partir de `startTime + durationMinutes`.
  DateTime get endTime => date.add(
        Duration(minutes: durationMinutes > 0 ? durationMinutes : 30),
      );

  String get formattedDuration => formatDurationText(durationMinutes);

  String get timeRangeLabel => formatTimeRange(startTime, endTime);

  AppointmentModel copyWith({
    String? id,
    String? clientId,
    String? clientName,
    String? clientPhone,
    bool? isManual,
    String? source,
    String? serviceId,
    String? serviceName,
    String? coiffeurId,
    String? coiffeurName,
    String? salonId,
    double? price,
    int? durationMinutes,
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
      clientPhone: clientPhone ?? this.clientPhone,
      isManual: isManual ?? this.isManual,
      source: source ?? this.source,
      serviceId: serviceId ?? this.serviceId,
      serviceName: serviceName ?? this.serviceName,
      coiffeurId: coiffeurId ?? this.coiffeurId,
      coiffeurName: coiffeurName ?? this.coiffeurName,
      salonId: salonId ?? this.salonId,
      price: price ?? this.price,
      durationMinutes: durationMinutes ?? this.durationMinutes,
      date: date ?? this.date,
      timeSlot: timeSlot ?? this.timeSlot,
      status: status ?? this.status,
      description: description ?? this.description,
      note: note ?? this.note,
    );
  }

  Map<String, dynamic> toMap() {
    final safeDuration = durationMinutes > 0 ? durationMinutes : 30;
    final computedEnd = date.add(Duration(minutes: safeDuration));
    return {
      'id': id,
      'clientId': clientId,
      if (clientName != null) 'clientName': clientName,
      if (clientPhone != null) 'clientPhone': clientPhone,
      if (isManual) 'isManual': true,
      if (source != null) 'source': source,
      if (serviceId != null) 'serviceId': serviceId,
      if (serviceName != null) 'serviceName': serviceName,
      'coiffeurId': coiffeurId,
      'coiffeurName': coiffeurName,
      'salonId': salonId,
      'price': price,
      'prix': price,
      'duree': safeDuration,
      'duration': formatDurationText(safeDuration),
      'durationMinutes': safeDuration,
      'date': Timestamp.fromDate(date),
      'startTime': Timestamp.fromDate(date),
      'endTime': Timestamp.fromDate(computedEnd),
      'timeSlot': timeSlot,
      'status': status,
      if (description != null) 'description': description,
      if (note != null) 'note': note,
      if (note != null) 'notes': note,
    };
  }

  Map<String, dynamic> toJson() => toMap();

  factory AppointmentModel.fromMap(Map<String, dynamic> map) {
    final timeSlot = map['timeSlot']?.toString() ?? '';
    final parsedDate = getStartTime(map);
    final rawPrice = map['price'] ?? map['prix'] ?? 0;
    double parsedPrice = 0.0;
    if (rawPrice is num) {
      parsedPrice = rawPrice.toDouble();
    } else if (rawPrice is String) {
      final cleaned = rawPrice.replaceAll(RegExp(r'[^0-9.]'), '');
      parsedPrice = double.tryParse(cleaned) ?? 0.0;
    }

    String? firstNonEmptyPhone(List<dynamic> candidates) {
      for (final item in candidates) {
        if (item == null) continue;
        final trimmed = item.toString().trim();
        if (trimmed.isNotEmpty) return trimmed;
      }
      return null;
    }

    final parsedClientId = (map['clientId'] ?? '').toString().trim();
    final parsedIsManual =
        map['isManual'] == true || parsedClientId.toUpperCase() == 'MANUAL';
    final rawPhone = firstNonEmptyPhone([
      map['clientPhone'],
      map['phone'],
      map['phoneNumber'],
      map['telephone'],
      map['tel'],
    ]);
    final rawSource = map['source']?.toString().trim();
    final rawNote = (map['notes'] ?? map['note'])?.toString();

    return AppointmentModel(
      id: (map['id'] ?? '').toString(),
      clientId: parsedClientId,
      clientName: map['clientName']?.toString(),
      clientPhone:
          (rawPhone != null && rawPhone.isNotEmpty) ? rawPhone : null,
      isManual: parsedIsManual,
      source: (rawSource != null && rawSource.isNotEmpty) ? rawSource : null,
      serviceId: map['serviceId']?.toString(),
      serviceName: map['serviceName']?.toString(),
      coiffeurId: (map['coiffeurId'] ?? '').toString(),
      coiffeurName: (map['coiffeurName'] ?? '').toString(),
      salonId: (map['salonId'] ?? '').toString(),
      price: parsedPrice,
      durationMinutes: getDurationMinutes(map),
      date: parsedDate,
      timeSlot: timeSlot.isNotEmpty ? timeSlot : formatHourMinute(parsedDate),
      status: (map['status'] ?? 'pending').toString(),
      description: map['description']?.toString(),
      note: rawNote,
    );
  }
}
