import 'package:cloud_firestore/cloud_firestore.dart';

class PortfolioItemModel {
  final String id;
  final String salonId;
  final String coiffeurId;
  final String url;
  final String mediaType; // 'image' ou 'video'
  final String? caption;
  final DateTime createdAt;

  const PortfolioItemModel({
    required this.id,
    required this.salonId,
    required this.coiffeurId,
    required this.url,
    required this.mediaType,
    this.caption,
    required this.createdAt,
  });

  bool get isVideo => mediaType.toLowerCase().trim() == 'video';

  /// Génère une miniature JPEG Cloudinary pour les vidéos afin d'afficher un aperçu dans la grille 3 colonnes.
  String get thumbnailUrl {
    if (!isVideo) return url;
    final cleanUrl = url.trim();
    final dotIndex = cleanUrl.lastIndexOf('.');
    if (dotIndex != -1 && dotIndex > cleanUrl.lastIndexOf('/')) {
      return '${cleanUrl.substring(0, dotIndex)}.jpg';
    }
    return cleanUrl;
  }

  PortfolioItemModel copyWith({
    String? id,
    String? salonId,
    String? coiffeurId,
    String? url,
    String? mediaType,
    String? caption,
    DateTime? createdAt,
  }) {
    return PortfolioItemModel(
      id: id ?? this.id,
      salonId: salonId ?? this.salonId,
      coiffeurId: coiffeurId ?? this.coiffeurId,
      url: url ?? this.url,
      mediaType: mediaType ?? this.mediaType,
      caption: caption ?? this.caption,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'salonId': salonId,
      'coiffeurId': coiffeurId,
      'url': url,
      'mediaType': isVideo ? 'video' : 'image',
      if (caption != null && caption!.trim().isNotEmpty)
        'caption': caption!.trim(),
      'createdAt': Timestamp.fromDate(createdAt),
    };
  }

  factory PortfolioItemModel.fromMap(
    Map<String, dynamic> map, {
    String? docId,
  }) {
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

    final rawMediaType =
        (map['mediaType'] ?? 'image').toString().toLowerCase().trim();
    final normalizedMediaType = rawMediaType == 'video' ? 'video' : 'image';
    final rawCaption = map['caption']?.toString().trim();

    return PortfolioItemModel(
      id: (docId != null && docId.isNotEmpty)
          ? docId
          : (map['id'] ?? '').toString(),
      salonId: (map['salonId'] ?? '').toString(),
      coiffeurId: (map['coiffeurId'] ?? '').toString(),
      url: (map['url'] ?? '').toString(),
      mediaType: normalizedMediaType,
      caption: (rawCaption != null && rawCaption.isNotEmpty) ? rawCaption : null,
      createdAt: parsedCreatedAt,
    );
  }
}
