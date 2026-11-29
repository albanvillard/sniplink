class PrestationModel {
  final String id;
  final String name;
  final String duration;
  final double price;
  final String? description;
  final String? coiffeurId;
  final String salonId;

  const PrestationModel({
    required this.id,
    required this.name,
    required this.duration,
    required this.price,
    this.description,
    this.coiffeurId,
    this.salonId = '',
  });

  factory PrestationModel.fromMap(Map<String, dynamic> map, String documentId) {
    // Supporte "name", "nom" ou "title" depuis Firestore
    final rawName = map['name'] ?? map['nom'] ?? map['title'] ?? 'Prestation';

    // Supporte une durée en int (ex: 30 -> "30 min") ou déjà en String (ex: "30 min")
    final rawDuration = map['duration'] ?? map['duree'] ?? 30;
    final String formattedDuration = rawDuration is num
        ? '${rawDuration.toInt()} min'
        : rawDuration.toString();

    // Supporte un prix en num ou en String (ex: 25, 25.0, "25€")
    final rawPrice = map['price'] ?? map['prix'] ?? 0;
    double parsedPrice = 0.0;
    if (rawPrice is num) {
      parsedPrice = rawPrice.toDouble();
    } else if (rawPrice is String) {
      final cleaned = rawPrice.replaceAll(RegExp(r'[^0-9.]'), '');
      parsedPrice = double.tryParse(cleaned) ?? 0.0;
    }

    return PrestationModel(
      id: documentId,
      name: rawName.toString(),
      duration: formattedDuration,
      price: parsedPrice,
      description: map['description']?.toString(),
      coiffeurId: map['coiffeurId']?.toString(),
      salonId: (map['salonId'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'duration': duration,
      'price': price,
      if (description != null) 'description': description,
      if (coiffeurId != null) 'coiffeurId': coiffeurId,
      'salonId': salonId,
    };
  }

  String get formattedPrice {
    if (price == price.roundToDouble()) {
      return '${price.toInt()} €';
    }
    return '${price.toStringAsFixed(2)} €';
  }
}
