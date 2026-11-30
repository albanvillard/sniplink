import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/prestation_model.dart';
import '../models/portfolio_item_model.dart';
import '../models/review_model.dart';
import '../providers/barber_provider.dart';
import '../providers/portfolio_provider.dart';
import '../providers/prestation_provider.dart';
import '../providers/review_provider.dart';
import '../widgets/avatar_widget.dart';
import 'slot_selection_screen.dart';

export '../models/prestation_model.dart';
export '../providers/prestation_provider.dart';

class ServiceSelectionScreen extends ConsumerStatefulWidget {
  final String? salonId;
  final String? coiffeurId;
  final String? coiffeurName;
  final String? salonOwnerId;

  const ServiceSelectionScreen({
    super.key,
    this.salonId,
    this.coiffeurId,
    this.coiffeurName,
    this.salonOwnerId,
  });

  @override
  ConsumerState<ServiceSelectionScreen> createState() =>
      _ServiceSelectionScreenState();
}

class _ServiceSelectionScreenState
    extends ConsumerState<ServiceSelectionScreen> {
  // 'services' ("Prestations") ou 'reviews' ("Avis")
  String _selectedTab = 'services';

  @override
  Widget build(BuildContext context) {
    final targetSalonId = widget.salonId?.trim() ?? '';
    final targetId = widget.coiffeurId?.trim() ?? '';
    final salon = targetSalonId.isNotEmpty
        ? ref.watch(salonByIdProvider(targetSalonId)).value
        : null;
    final socialLinks = salon?.socialLinks ?? const <String, String>{};

    // Charge uniquement les prestations correspondant au salon sélectionné (.where('salonId', isEqualTo: selectedSalon.id))
    final prestationsAsync = targetSalonId.isNotEmpty
        ? ref.watch(salonServicesProvider(targetSalonId))
        : (targetId.isNotEmpty
            ? ref.watch(coiffeurServicesProvider(targetId))
            : ref.watch(prestationsProvider));

    final reviewsAsync = targetSalonId.isNotEmpty
        ? ref.watch(salonReviewsProvider(targetSalonId))
        : const AsyncValue<List<ReviewModel>>.data([]);
    final reviewsCount = reviewsAsync.value?.length ?? 0;

    final portfolioAsync = targetSalonId.isNotEmpty
        ? ref.watch(salonPortfolioProvider(targetSalonId))
        : const AsyncValue<List<PortfolioItemModel>>.data([]);

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        iconTheme: const IconThemeData(color: Colors.black),
        title: Text(
          widget.coiffeurName != null && widget.coiffeurName!.trim().isNotEmpty
              ? widget.coiffeurName!.trim()
              : 'Réservation',
          style: const TextStyle(
            color: Colors.black,
            fontSize: 18,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
          ),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(0.5),
          child: Divider(
            height: 0.5,
            thickness: 0.5,
            color: Colors.grey.shade200,
          ),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // En-tête du salon : Note moyenne / Nouveau, Réseaux sociaux & Onglets Prestations / Avis
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 14, 24, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (targetSalonId.isNotEmpty)
                      Row(
                        children: [
                          SalonRatingBadge(salonId: targetSalonId),
                          if (salon != null &&
                              salon.city.trim().isNotEmpty) ...[
                            const SizedBox(width: 10),
                            Icon(
                              Icons.location_on_outlined,
                              size: 14,
                              color: Colors.grey.shade500,
                            ),
                            const SizedBox(width: 3),
                            Expanded(
                              child: Text(
                                salon.city.trim(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: Colors.grey.shade600,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    if (socialLinks.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      SalonSocialChips(socialLinks: socialLinks),
                    ],
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: _buildTabButton(
                            tabKey: 'services',
                            label: 'Prestations',
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _buildTabButton(
                            tabKey: 'portfolio',
                            label: 'Portfolio',
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _buildTabButton(
                            tabKey: 'reviews',
                            label: reviewsCount > 0
                                ? 'Avis ($reviewsCount)'
                                : 'Avis',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Divider(
                height: 0.5,
                thickness: 0.5,
                color: Colors.grey.shade200,
              ),

              // Contenu selon l'onglet sélectionné : Prestations ou Avis
              Expanded(
                child: _selectedTab == 'services'
                    ? prestationsAsync.when(
                        loading: () => const Center(
                          child: CircularProgressIndicator(
                            color: Colors.black,
                            strokeWidth: 2,
                          ),
                        ),
                        error: (error, _) => Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24.0),
                            child: Text(
                              'Impossible de charger les prestations.\n$error',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.grey.shade600,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ),
                        data: (prestations) {
                          if (prestations.isEmpty) {
                            return Center(
                              child: Padding(
                                padding: const EdgeInsets.all(32.0),
                                child: Text(
                                  'Aucune prestation disponible pour le moment.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 15,
                                    color: Colors.grey.shade500,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            );
                          }

                          return ListView.separated(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            itemCount: prestations.length,
                            separatorBuilder: (_, _) => Divider(
                              height: 1,
                              thickness: 0.5,
                              color: Colors.grey.shade200,
                              indent: 24,
                              endIndent: 24,
                            ),
                            itemBuilder: (context, index) {
                              final prestation = prestations[index];
                              return TweenAnimationBuilder<double>(
                                key: ValueKey(prestation.id),
                                tween: Tween<double>(begin: 0.0, end: 1.0),
                                duration: Duration(
                                  milliseconds:
                                      400 + (index * 40).clamp(0, 300),
                                ),
                                curve: Curves.easeOutCubic,
                                builder: (context, value, child) {
                                  return Opacity(
                                    opacity: value,
                                    child: Transform.translate(
                                      offset: Offset(0, (1.0 - value) * 16.0),
                                      child: child,
                                    ),
                                  );
                                },
                                child: _PrestationTile(
                                  prestation: prestation,
                                  onTap: () {
                                    Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => SlotSelectionScreen(
                                          prestation: prestation,
                                          salonId: targetSalonId.isNotEmpty
                                              ? targetSalonId
                                              : prestation.salonId,
                                          coiffeurId: widget.coiffeurId,
                                          coiffeurName: widget.coiffeurName,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              );
                            },
                          );
                        },
                      )
                    : _selectedTab == 'portfolio'
                        ? portfolioAsync.when(
                            loading: () => const Center(
                              child: CircularProgressIndicator(
                                color: Colors.black,
                                strokeWidth: 2,
                              ),
                            ),
                            error: (error, _) => Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24.0),
                                child: Text(
                                  'Impossible de charger le portfolio.\n$error',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: Colors.grey.shade600,
                                    fontSize: 14,
                                  ),
                                ),
                              ),
                            ),
                            data: (items) {
                              if (items.isEmpty) {
                                return Center(
                                  child: Padding(
                                    padding: const EdgeInsets.all(32.0),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.photo_library_outlined,
                                          size: 42,
                                          color: Colors.grey.shade400,
                                        ),
                                        const SizedBox(height: 12),
                                        Text(
                                          'Aucune réalisation publiée pour le moment.',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 15,
                                            color: Colors.grey.shade500,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              }

                              return PortfolioGridView(
                                items: items,
                                canDelete: false,
                              );
                            },
                          )
                        : reviewsAsync.when(
                        loading: () => const Center(
                          child: CircularProgressIndicator(
                            color: Colors.black,
                            strokeWidth: 2,
                          ),
                        ),
                        error: (error, _) => Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24.0),
                            child: Text(
                              'Impossible de charger les avis.\n$error',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.grey.shade600,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ),
                        data: (reviews) {
                          if (reviews.isEmpty) {
                            return Center(
                              child: Padding(
                                padding: const EdgeInsets.all(32.0),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.star_border_rounded,
                                      size: 42,
                                      color: Colors.grey.shade400,
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      'Aucun avis client pour le moment.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 15,
                                        color: Colors.grey.shade500,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }

                          return ListView.separated(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 24,
                              vertical: 16,
                            ),
                            itemCount: reviews.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 12),
                            itemBuilder: (context, index) {
                              return ReviewCard(review: reviews[index]);
                            },
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTabButton({
    required String tabKey,
    required String label,
  }) {
    final isSelected = _selectedTab == tabKey;
    return GestureDetector(
      onTap: () => setState(() => _selectedTab = tabKey),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: BoxDecoration(
          color: isSelected ? Colors.black : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected ? Colors.black : Colors.grey.shade300,
            width: 1.1,
          ),
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: isSelected ? Colors.white : Colors.black,
            ),
          ),
        ),
      ),
    );
  }
}

class _PrestationTile extends StatelessWidget {
  final PrestationModel prestation;
  final VoidCallback onTap;

  const _PrestationTile({
    required this.prestation,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    prestation.name,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: Colors.black,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    prestation.duration,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w400,
                      color: Colors.grey.shade500,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            Text(
              prestation.formattedPrice,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: Colors.black,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(width: 12),
            Icon(
              Icons.arrow_forward_ios,
              size: 14,
              color: Colors.grey.shade400,
            ),
          ],
        ),
      ),
    );
  }
}
