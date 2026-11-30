import 'package:cloud_firestore/cloud_firestore.dart';

class ReviewModel {
  final String id;
  final String salonId;
  final String coiffeurId;
  final String clientId;
  final String clientName;
  final String appointmentId;
  final int rating; // de 1 à 5
  final String comment;
  final DateTime createdAt;

  const ReviewModel({
    required this.id,
    required this.salonId,
    required this.coiffeurId,
    required this.clientId,
    required this.clientName,
    required this.appointmentId,
    required this.rating,
    this.comment = '',
    required this.createdAt,
  });

  ReviewModel copyWith({
    String? id,
    String? salonId,
    String? coiffeurId,
    String? clientId,
    String? clientName,
    String? appointmentId,
    int? rating,
    String? comment,
    DateTime? createdAt,
  }) {
    return ReviewModel(
      id: id ?? this.id,
      salonId: salonId ?? this.salonId,
      coiffeurId: coiffeurId ?? this.coiffeurId,
      clientId: clientId ?? this.clientId,
      clientName: clientName ?? this.clientName,
      appointmentId: appointmentId ?? this.appointmentId,
      rating: rating ?? this.rating,
      comment: comment ?? this.comment,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'salonId': salonId,
      'coiffeurId': coiffeurId,
      'clientId': clientId,
      'clientName': clientName,
      'appointmentId': appointmentId,
      'rating': rating.clamp(1, 5),
      'comment': comment.trim(),
      'createdAt': Timestamp.fromDate(createdAt),
    };
  }

  factory ReviewModel.fromMap(Map<String, dynamic> map, {String? docId}) {
    DateTime parsedCreatedAt = DateTime.now();
    try {
      final rawCreatedAt = map['createdAt'];
      if (rawCreatedAt is Timestamp) {
        parsedCreatedAt = rawCreatedAt.toDate();
      } else if (rawCreatedAt is DateTime) {
        parsedCreatedAt = rawCreatedAt;
      } else if (rawCreatedAt != null) {
        if (rawCreatedAt.runtimeType.toString().contains('Timestamp')) {
          parsedCreatedAt = (rawCreatedAt as dynamic).toDate();
        } else {
          parsedCreatedAt =
              DateTime.tryParse(rawCreatedAt.toString()) ?? DateTime.now();
        }
      }
    } catch (_) {
      parsedCreatedAt = DateTime.now();
    }

    final rawRating = map['rating'];
    final parsedRating = (rawRating is num)
        ? rawRating.toInt().clamp(1, 5)
        : (int.tryParse(rawRating?.toString() ?? '5') ?? 5).clamp(1, 5);

    final resolvedId = (docId != null && docId.isNotEmpty)
        ? docId
        : (map['id'] ?? map['appointmentId'] ?? '').toString();

    return ReviewModel(
      id: resolvedId,
      salonId: (map['salonId'] ?? '').toString(),
      coiffeurId: (map['coiffeurId'] ?? '').toString(),
      clientId: (map['clientId'] ?? '').toString(),
      clientName: (map['clientName'] ?? 'Client').toString(),
      appointmentId: (map['appointmentId'] ?? resolvedId).toString(),
      rating: parsedRating,
      comment: (map['comment'] ?? '').toString(),
      createdAt: parsedCreatedAt,
    );
  }
}
