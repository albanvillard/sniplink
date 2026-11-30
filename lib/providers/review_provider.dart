import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../models/review_model.dart';

/// Écoute en temps réel les avis d'un salon (`salonId`), triés par `createdAt` décroissant.
final salonReviewsProvider =
    StreamProvider.family<List<ReviewModel>, String>((ref, salonId) {
  final targetSalonId = salonId.trim();
  if (targetSalonId.isEmpty) {
    return Stream.value(const <ReviewModel>[]);
  }

  return FirebaseFirestore.instance
      .collection('reviews')
      .where('salonId', isEqualTo: targetSalonId)
      .snapshots()
      .map((snapshot) {
    final reviews = snapshot.docs.map((doc) {
      return ReviewModel.fromMap(doc.data(), docId: doc.id);
    }).toList();

    reviews.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return reviews;
  });
});

/// Vérifie en temps réel s'il existe déjà un avis pour un rendez-vous donné (`appointmentId == appointment.id`).
final appointmentReviewProvider =
    StreamProvider.family<ReviewModel?, String>((ref, appointmentId) {
  final targetId = appointmentId.trim();
  if (targetId.isEmpty) {
    return Stream.value(null);
  }

  return FirebaseFirestore.instance
      .collection('reviews')
      .where('appointmentId', isEqualTo: targetId)
      .limit(1)
      .snapshots()
      .map((snapshot) {
    if (snapshot.docs.isEmpty) return null;
    final doc = snapshot.docs.first;
    return ReviewModel.fromMap(doc.data(), docId: doc.id);
  });
});

/// Badge minimaliste qui affiche la note moyenne et le nombre d'avis d'un salon
/// (ex: "★ 4.9 (12 avis)") ou "Nouveau" s'il n'y a pas encore d'avis.
class SalonRatingBadge extends ConsumerWidget {
  final String salonId;
  final bool compact;

  const SalonRatingBadge({
    super.key,
    required this.salonId,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reviewsAsync = ref.watch(salonReviewsProvider(salonId));
    final reviews = reviewsAsync.value ?? const <ReviewModel>[];

    if (reviews.isEmpty) {
      return Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 8 : 10,
          vertical: compact ? 3 : 4,
        ),
        decoration: BoxDecoration(
          color: const Color(0xFFF4F4F6),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: Colors.grey.shade300,
            width: 0.8,
          ),
        ),
        child: Text(
          'Nouveau',
          style: TextStyle(
            fontSize: compact ? 11 : 12,
            fontWeight: FontWeight.w600,
            color: Colors.grey.shade700,
            letterSpacing: 0.1,
          ),
        ),
      );
    }

    final sum = reviews.fold<int>(0, (acc, item) => acc + item.rating);
    final avg = sum / reviews.length;

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 3 : 4,
      ),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F4F6),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: Colors.grey.shade300,
          width: 0.8,
        ),
      ),
      child: Text(
        '★ ${avg.toStringAsFixed(1)} (${reviews.length} avis)',
        style: TextStyle(
          fontSize: compact ? 11 : 12,
          fontWeight: FontWeight.w700,
          color: Colors.black,
          letterSpacing: -0.1,
        ),
      ),
    );
  }
}

/// Carte minimaliste affichant un avis client (nom, étoiles, date et commentaire).
class ReviewCard extends StatelessWidget {
  final ReviewModel review;

  const ReviewCard({
    super.key,
    required this.review,
  });

  @override
  Widget build(BuildContext context) {
    final formattedDate =
        DateFormat('d MMM yyyy', 'fr_FR').format(review.createdAt);
    final clientName = review.clientName.trim().isNotEmpty
        ? review.clientName.trim()
        : 'Client vérifié';

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: Colors.grey.shade200,
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  clientName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Colors.black,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                formattedDate,
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.grey.shade500,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: List.generate(5, (index) {
              final isFilled = index < review.rating;
              return Padding(
                padding: const EdgeInsets.only(right: 2),
                child: Icon(
                  isFilled ? Icons.star_rounded : Icons.star_border_rounded,
                  size: 16,
                  color: isFilled ? Colors.black : Colors.grey.shade300,
                ),
              );
            }),
          ),
          if (review.comment.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              review.comment.trim(),
              style: const TextStyle(
                fontSize: 14,
                color: Color(0xFF222222),
                height: 1.4,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
