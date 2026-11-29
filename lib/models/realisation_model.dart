import 'package:cloud_firestore/cloud_firestore.dart';

class RealisationModel {
  final String id;
  final String coiffeurId;
  final String coiffeurName;
  final String imageUrl;
  final String price;
  final DateTime createdAt;
  final String? coiffeurProfileImageUrl;
  final String? description;
  final String? duration;
  final double? rating;

  RealisationModel({
    required this.id,
    required this.coiffeurId,
    required this.coiffeurName,
    required this.imageUrl,
    required this.price,
    required this.createdAt,
    this.coiffeurProfileImageUrl,
    this.description,
    this.duration,
    this.rating,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'coiffeurId': coiffeurId,
      'coiffeurName': coiffeurName,
      'imageUrl': imageUrl,
      'price': price,
      'createdAt': createdAt,
      if (coiffeurProfileImageUrl != null) 'coiffeurProfileImageUrl': coiffeurProfileImageUrl,
      if (description != null) 'description': description,
      if (duration != null) 'duration': duration,
      if (rating != null) 'rating': rating,
    };
  }

  factory RealisationModel.fromMap(Map<String, dynamic> map) {
    return RealisationModel(
      id: map['id'] ?? '',
      coiffeurId: map['coiffeurId'] ?? '',
      coiffeurName: map['coiffeurName'] ?? '',
      imageUrl: map['imageUrl'] ?? '',
      price: map['price'] ?? '',
      createdAt: map['createdAt'] != null
          ? (map['createdAt'].runtimeType.toString() == 'Timestamp'
              ? (map['createdAt'] as Timestamp).toDate()
              : map['createdAt'] is DateTime
                  ? map['createdAt']
                  : DateTime.tryParse(map['createdAt'].toString()) ?? DateTime.now())
          : DateTime.now(),
      coiffeurProfileImageUrl: map['coiffeurProfileImageUrl'],
      description: map['description'],
      duration: map['duration'],
      rating: map['rating']?.toDouble(),
    );
  }
}
