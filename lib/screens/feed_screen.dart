import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/salon_model.dart';
import '../providers/barber_provider.dart';
import '../providers/review_provider.dart';
import '../repositories/auth_repository.dart';
import '../widgets/avatar_widget.dart';
import 'not_found_screen.dart';
import 'service_selection_screen.dart';
import 'staff_selection_screen.dart';

class FeedScreen extends ConsumerStatefulWidget {
  const FeedScreen({super.key});

  @override
  ConsumerState<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends ConsumerState<FeedScreen> {
  bool _isHandlingDeepLink = false;

  void _navigateToSalonBooking(BuildContext context, SalonModel salon) {
    final name =
        salon.name.trim().isNotEmpty ? salon.name.trim() : 'Établissement';
    final targetCoiffeurId = salon.staffIds.isNotEmpty
        ? salon.staffIds.first
        : (salon.ownerId.isNotEmpty ? salon.ownerId : salon.id);

    if (salon.staffIds.length > 1) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => StaffSelectionScreen(
            salon: salon,
          ),
        ),
      );
    } else {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => ServiceSelectionScreen(
            salonId: salon.id,
            coiffeurId: targetCoiffeurId,
            coiffeurName: name,
            salonOwnerId: salon.ownerId,
          ),
        ),
      );
    }
  }

  Future<void> _handlePendingSalonDeepLink(String salonId) async {
    if (_isHandlingDeepLink) return;
    _isHandlingDeepLink = true;

    // On remet immédiatement pendingSalonIdProvider à null pour éviter toute boucle
    ref.read(pendingSalonIdProvider.notifier).state = null;

    try {
      final doc = await FirebaseFirestore.instance
          .collection('salons')
          .doc(salonId)
          .get();
      if (!mounted) return;
      if (doc.exists && doc.data() != null) {
        final salon = SalonModel.fromMap(doc.data()!, docId: doc.id);
        _navigateToSalonBooking(context, salon);
      } else {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => const NotFoundScreen(),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => const NotFoundScreen(),
          ),
        );
      }
    } finally {
      _isHandlingDeepLink = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final salonsState = ref.watch(salonsListProvider);
    final pendingSalonId = ref.watch(pendingSalonIdProvider);
    final userModel = ref.watch(userModelProvider).value;

    if (pendingSalonId != null &&
        pendingSalonId.trim().isNotEmpty &&
        userModel != null &&
        !userModel.isPro &&
        !_isHandlingDeepLink) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _handlePendingSalonDeepLink(pendingSalonId.trim());
        }
      });
    }

    return Scaffold(
      backgroundColor: Colors.white,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: salonsState.when(
            loading: () => const Center(
              child: CircularProgressIndicator(
                color: Colors.black,
                strokeWidth: 2,
              ),
            ),
            error: (error, stack) => Center(
              child: Text(
                'Une erreur est survenue lors du chargement.',
                style: TextStyle(
                  color: Colors.grey.shade600,
                  fontSize: 14,
                ),
              ),
            ),
            data: (salons) {
              if (salons.isEmpty) {
                return Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.storefront_outlined,
                        size: 48,
                        color: Colors.grey.shade400,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Aucun établissement disponible pour le moment.',
                        style: TextStyle(
                          color: Colors.grey.shade600,
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                );
              }

              return ListView.separated(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
                itemCount: salons.length,
                separatorBuilder: (context, index) => const SizedBox(height: 16),
                itemBuilder: (context, index) {
                  final salon = salons[index];
                  final name = salon.name.trim().isNotEmpty
                      ? salon.name.trim()
                      : 'Établissement';
                  final city = salon.city.trim().isNotEmpty
                      ? salon.city.trim()
                      : 'Ville non renseignée';
                  final isSalonType = salon.type == 'salon';
                  final badgeLabel = isSalonType ? 'Salon' : 'Indépendant';
                  final initial = name.isNotEmpty ? name[0].toUpperCase() : 'S';

                  void navigateToBooking() {
                    _navigateToSalonBooking(context, salon);
                  }

                  return Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.04),
                          blurRadius: 15,
                          offset: const Offset(0, 4),
                        ),
                      ],
                      border: Border.all(
                        color: Colors.grey.shade200,
                        width: 1,
                      ),
                    ),
                    child: Material(
                      color: Colors.transparent,
                      borderRadius: BorderRadius.circular(16),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: navigateToBooking,
                        splashColor: Colors.black.withValues(alpha: 0.03),
                        highlightColor: Colors.black.withValues(alpha: 0.015),
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  // Photo / Initiale ronde 56x56 de l'établissement
                                  AvatarWidget(
                                    photoBase64: salon.photoBase64,
                                    initial: initial,
                                    size: 56,
                                    isCircle: true,
                                  ),
                                  const SizedBox(width: 14),

                                  // Nom, Ville & Badge discret "Indépendant" ou "Salon"
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                name,
                                                style: const TextStyle(
                                                  fontSize: 18,
                                                  fontWeight: FontWeight.w800,
                                                  color: Colors.black,
                                                  letterSpacing: -0.4,
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 10,
                                                vertical: 4,
                                              ),
                                              decoration: BoxDecoration(
                                                color: Colors.grey.shade100,
                                                borderRadius:
                                                    BorderRadius.circular(20),
                                                border: Border.all(
                                                  color: Colors.grey.shade300,
                                                  width: 0.8,
                                                ),
                                              ),
                                              child: Text(
                                                badgeLabel,
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w600,
                                                  color: Colors.black,
                                                  letterSpacing: 0.1,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 6),
                                        Row(
                                          children: [
                                            Icon(
                                              Icons.location_on_outlined,
                                              size: 15,
                                              color: Colors.grey.shade500,
                                            ),
                                            const SizedBox(width: 4),
                                            Expanded(
                                              child: Text(
                                                city,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  color: Colors.grey.shade600,
                                                  fontWeight: FontWeight.w400,
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            SalonRatingBadge(
                                              salonId: salon.id,
                                              compact: true,
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 18),

                              // Bouton Prendre RDV
                              SizedBox(
                                width: double.infinity,
                                child: ElevatedButton(
                                  onPressed: navigateToBooking,
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Colors.black,
                                    foregroundColor: Colors.white,
                                    elevation: 0,
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 14,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                  child: const Text(
                                    'Prendre RDV',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.2,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}
