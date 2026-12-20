import '../utils/appointment_utils.dart';

class PrestationModel {
  final String id;
  final String name;
  final String duration;
  final int durationMinutes;
  final double price;
  final String? description;
  final String? coiffeurId;
  final String salonId;
  final String? color;

  const PrestationModel({
    required this.id,
    required this.name,
    required this.duration,
    int? durationMinutes,
    required this.price,
    this.description,
    this.coiffeurId,
    this.salonId = '',
    this.color,
  }) : durationMinutes = durationMinutes ?? 30;

  factory PrestationModel.fromMap(Map<String, dynamic> map, String documentId) {
    // Supporte "name", "nom" ou "title" depuis Firestore
    final rawName = map['name'] ?? map['nom'] ?? map['title'] ?? 'Prestation';

    // Source de vérité unique : `duree` numérique prioritaire, sinon parsing du texte `duration`
    final parsedDurationMins = getDurationMinutes(map);
    final rawDurationText = map['duration']?.toString().trim();
    final formattedDuration = (rawDurationText != null &&
            rawDurationText.isNotEmpty &&
            parseDurationMinutesValue(rawDurationText, fallback: -1) ==
                parsedDurationMins)
        ? rawDurationText
        : formatDurationText(parsedDurationMins);

    // Supporte un prix en num ou en String (ex: 25, 25.0, "25€")
    final rawPrice = map['price'] ?? map['prix'] ?? 0;
    double parsedPrice = 0.0;
    if (rawPrice is num) {
      parsedPrice = rawPrice.toDouble();
    } else if (rawPrice is String) {
      final cleaned = rawPrice.replaceAll(RegExp(r'[^0-9.]'), '');
      parsedPrice = double.tryParse(cleaned) ?? 0.0;
    }

    final rawColor = map['color']?.toString().trim();

    return PrestationModel(
      id: documentId,
      name: rawName.toString(),
      duration: formattedDuration,
      durationMinutes: parsedDurationMins,
      price: parsedPrice,
      description: map['description']?.toString(),
      coiffeurId: map['coiffeurId']?.toString(),
      salonId: (map['salonId'] ?? '').toString(),
      color: (rawColor != null && rawColor.isNotEmpty) ? rawColor : null,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'nom': name,
      'duration': formatDurationText(durationMinutes),
      'duree': durationMinutes,
      'price': price,
      'prix': price,
      if (description != null) 'description': description,
      if (coiffeurId != null) 'coiffeurId': coiffeurId,
      'salonId': salonId,
      if (color != null && color!.trim().isNotEmpty) 'color': color!.trim(),
    };
  }

  String get formattedPrice {
    if (price == price.roundToDouble()) {
      return '${price.toInt()} €';
    }
    return '${price.toStringAsFixed(2)} €';
  }
}
