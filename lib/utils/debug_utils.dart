import 'package:cloud_firestore/cloud_firestore.dart';

Future<void> seedDatabase() async {
  final List<Map<String, dynamic>> dummyRealisations = [
    {
      'coiffeurName': 'Barber Shop Paris',
      'price': '25€',
      'imageUrl': 'https://images.unsplash.com/photo-1585747860715-2ba37e788b70?auto=format&fit=crop&w=500&q=80',
      'coiffeurId': 'fake_id_1',
      'createdAt': FieldValue.serverTimestamp(),
      'description': 'Coupe homme classique avec dégradé.',
      'duration': '30 min',
      'rating': 4.8,
    },
    {
      'coiffeurName': 'L\'Atelier Coiffure',
      'price': '45€',
      'imageUrl': 'https://images.unsplash.com/photo-1562322140-8baeececf3df?auto=format&fit=crop&w=500&q=80',
      'coiffeurId': 'fake_id_2',
      'createdAt': FieldValue.serverTimestamp(),
      'description': 'Coupe ciseaux et finitions tondeuse.',
      'duration': '45 min',
      'rating': 4.9,
    },
    {
      'coiffeurName': 'Céline Hair Expert',
      'price': '120€',
      'imageUrl': 'https://images.unsplash.com/photo-1522337660859-02fbefca4702?auto=format&fit=crop&w=500&q=80',
      'coiffeurId': 'fake_id_3',
      'createdAt': FieldValue.serverTimestamp(),
      'description': 'Balayage et coloration.',
      'duration': '1h30',
      'rating': 5.0,
    },
    {
      'coiffeurName': 'Le Barbier du Coin',
      'price': '30€',
      'imageUrl': 'https://images.unsplash.com/photo-1595152772835-219674b2a8a6?auto=format&fit=crop&w=500&q=80',
      'coiffeurId': 'fake_id_4',
      'createdAt': FieldValue.serverTimestamp(),
      'description': 'Taille de barbe complète.',
      'duration': '30 min',
      'rating': 4.7,
    },
    {
      'coiffeurName': 'Studio Beauté',
      'price': '65€',
      'imageUrl': 'https://images.unsplash.com/photo-1605497788044-5a32c7078486?auto=format&fit=crop&w=500&q=80',
      'coiffeurId': 'fake_id_5',
      'createdAt': FieldValue.serverTimestamp(),
      'description': 'Soins complets et brushing.',
      'duration': '1h',
      'rating': 4.6,
    },
  ];

  final collection = FirebaseFirestore.instance.collection('realisations');
  for (final data in dummyRealisations) {
    await collection.add(data);
  }
}
