import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/prestation_model.dart';
import '../providers/barber_provider.dart';
import '../providers/portfolio_provider.dart';
import '../providers/prestation_provider.dart';
import '../providers/review_provider.dart';
import '../utils/cloudinary_helper.dart';
import '../widgets/avatar_widget.dart';
import '../widgets/skeleton_placeholders.dart';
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
  // 'services' ("Prestations"), 'portfolio' ("Portfolio") ou 'reviews' ("Avis")
  String _selectedTab = 'services';
  bool _hasOpenedReviewsTab = false;

  String _buildShareLink(String salonId) {
    final base = Uri.base;
    final hasHttpOrigin =
        base.hasScheme && (base.scheme == 'http' || base.scheme == 'https');
    final origin = hasHttpOrigin ? base.origin : 'https://sniplink.app';
    return '$origin/?salon=$salonId';
  }

  Future<void> _copySalonLink(BuildContext context, String salonId) async {
    final link = _buildShareLink(salonId);
    await Clipboard.setData(ClipboardData(text: link));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: Colors.black,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          content: const Text(
            'Lien du salon copié dans le presse-papiers !',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final targetSalonId = widget.salonId?.trim() ?? '';
    final targetId = widget.coiffeurId?.trim() ?? '';
    final salon = targetSalonId.isNotEmpty
        ? ref.watch(salonByIdProvider(targetSalonId)).value
        : null;
    final socialLinks = salon?.socialLinks ?? const <String, String>{};

    final displayName = (widget.coiffeurName != null &&
            widget.coiffeurName!.trim().isNotEmpty)
        ? widget.coiffeurName!.trim()
        : ((salon != null && salon.name.trim().isNotEmpty)
            ? salon.name.trim()
            : 'Salon Sniplink');
    final displayCity =
        (salon != null && salon.city.trim().isNotEmpty) ? salon.city.trim() : '';
    final isSalonType = salon?.type == 'salon';
    final typeBadgeLabel = isSalonType ? 'Salon' : 'Indépendant';
    final initial =
        displayName.isNotEmpty ? displayName[0].toUpperCase() : 'S';

    final rawCoverPhoto = salon?.photoBase64;
    final coverNetworkUrl = AvatarWidget.isHttpUrl(rawCoverPhoto)
        ? CloudinaryHelper.salonCoverUrl(rawCoverPhoto!)
        : null;
    final coverBytes = coverNetworkUrl == null
        ? AvatarWidget.decodeBase64Safely(rawCoverPhoto)
        : null;

    // Prestations filtrées strictement par salonId (ou coiffeurId), jamais la collection entière
    final prestationsAsync = targetSalonId.isNotEmpty
        ? ref.watch(salonServicesProvider(targetSalonId))
        : (targetId.isNotEmpty
            ? ref.watch(coiffeurServicesProvider(targetId))
            : const AsyncValue<List<PrestationModel>>.data([]));

    final isDesktop = MediaQuery.of(context).size.width > 600;

    return Scaffold(
      backgroundColor: isDesktop ? const Color(0xFFFAFAFA) : Colors.white,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: ColoredBox(
            color: Colors.white,
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                // 1. HEADER IMMERSIF (SliverAppBar 300px, contraint à 600px sur desktop)
                SliverAppBar(
                  expandedHeight: 300,
                  pinned: true,
                  stretch: true,
                  backgroundColor: Colors.white,
                  surfaceTintColor: Colors.white,
                  elevation: 0,
                  scrolledUnderElevation: 0,
                  automaticallyImplyLeading: false,
                  leadingWidth: 64,
                  leading: Center(
                    child: _buildTranslucentCircleButton(
                      icon: Icons.arrow_back_ios_new_rounded,
                      tooltip: 'Retour',
                      onTap: () => Navigator.of(context).pop(),
                    ),
                  ),
                  actions: [
                    if (targetSalonId.isNotEmpty) ...[
                      _buildTranslucentCircleButton(
                        icon: Icons.link_rounded,
                        tooltip: 'Copier le lien',
                        onTap: () => _copySalonLink(context, targetSalonId),
                      ),
                      const SizedBox(width: 8),
                      _buildTranslucentCircleButton(
                        icon: Icons.share_outlined,
                        tooltip: 'Partager',
                        onTap: () => _copySalonLink(context, targetSalonId),
                      ),
                      const SizedBox(width: 16),
                    ],
                  ],
                  flexibleSpace: FlexibleSpaceBar(
                    collapseMode: CollapseMode.parallax,
                    background: ClipRRect(
                      borderRadius: isDesktop
                          ? const BorderRadius.vertical(
                              bottom: Radius.circular(20),
                            )
                          : BorderRadius.zero,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          // Photo de couverture haute qualité (Cloudinary f_auto,q_auto,w_1200 ou mémoire) ou fond élégant noir mat
                          if (coverNetworkUrl != null)
                            Image.network(
                              coverNetworkUrl,
                              fit: BoxFit.cover,
                              alignment: Alignment.center,
                              filterQuality: FilterQuality.high,
                              errorBuilder: (_, _, _) =>
                                  _buildFallbackCoverBackground(initial),
                            )
                          else if (coverBytes != null)
                            Image.memory(
                              coverBytes,
                              fit: BoxFit.cover,
                              alignment: Alignment.center,
                              filterQuality: FilterQuality.high,
                              gaplessPlayback: true,
                            )
                          else
                            _buildFallbackCoverBackground(initial),

                          // Dégradé sombre en haut pour la lisibilité des boutons flottants
                          Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            height: 110,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.black.withValues(alpha: 0.45),
                                    Colors.transparent,
                                  ],
                                ),
                              ),
                            ),
                          ),

                          // Dégradé doux vers le blanc en bas pour une transition fluide
                          Positioned(
                            bottom: -1,
                            left: 0,
                            right: 0,
                            height: 90,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.white.withValues(alpha: 0.0),
                                    Colors.white.withValues(alpha: 0.85),
                                    Colors.white,
                                  ],
                                  stops: const [0.0, 0.7, 1.0],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                // 2. BLOC D'INFOS DU SALON & ONGLETS SOULIGNÉS (sur fond blanc)
                SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 4, 24, 18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Ligne 1 : Nom en grand et gras + badge discret ("Indépendant" ou "Salon")
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  child: Text(
                                    displayName,
                                    style: const TextStyle(
                                      fontSize: 26,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.black,
                                      letterSpacing: -0.7,
                                      height: 1.15,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 11,
                                    vertical: 5,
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
                                    typeBadgeLabel,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.black,
                                      letterSpacing: 0.1,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),

                            // Ligne 2 : Note / accès rapide Avis, Ville avec icône localisation & Réseaux sociaux
                            Wrap(
                              spacing: 12,
                              runSpacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (targetSalonId.isNotEmpty)
                                  _hasOpenedReviewsTab
                                      ? SalonRatingBadge(salonId: targetSalonId)
                                      : GestureDetector(
                                          onTap: () {
                                            setState(() {
                                              _selectedTab = 'reviews';
                                              _hasOpenedReviewsTab = true;
                                            });
                                          },
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 4,
                                            ),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFF4F4F6),
                                              borderRadius:
                                                  BorderRadius.circular(20),
                                              border: Border.all(
                                                color: Colors.grey.shade300,
                                                width: 0.8,
                                              ),
                                            ),
                                            child: const Text(
                                              '★ Voir les avis',
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                                color: Colors.black,
                                                letterSpacing: -0.1,
                                              ),
                                            ),
                                          ),
                                        ),
                                if (displayCity.isNotEmpty)
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.location_on_outlined,
                                        size: 16,
                                        color: Colors.grey.shade600,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        displayCity,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          color: Colors.grey.shade700,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                            if (socialLinks.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              SalonSocialChips(socialLinks: socialLinks),
                            ],
                          ],
                        ),
                      ),

                      // 3. ONGLETS ÉPURÉS STYLE SOULIGNEMENT (Prestations | Portfolio | Avis)
                      Container(
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: Colors.grey.shade200,
                              width: 1,
                            ),
                          ),
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: Row(
                          children: [
                            _buildUnderlineTab(
                              tabKey: 'services',
                              label: 'Prestations',
                            ),
                            const SizedBox(width: 28),
                            _buildUnderlineTab(
                              tabKey: 'portfolio',
                              label: 'Portfolio',
                            ),
                            const SizedBox(width: 28),
                            _buildUnderlineTab(
                              tabKey: 'reviews',
                              label: 'Avis',
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // 4. CONTENU DE L'ONGLET SÉLECTIONNÉ (Portfolio et Avis chargés uniquement au clic)
                SliverToBoxAdapter(
                  child: _buildTabBody(
                    context: context,
                    targetSalonId: targetSalonId,
                    prestationsAsync: prestationsAsync,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFallbackCoverBackground(String initial) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF26262A),
            Color(0xFF111113),
          ],
        ),
      ),
      child: Center(
        child: Container(
          width: 84,
          height: 84,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white.withValues(alpha: 0.08),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.18),
              width: 1.2,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            initial,
            style: const TextStyle(
              fontSize: 34,
              fontWeight: FontWeight.w800,
              color: Colors.white,
              letterSpacing: -0.5,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTranslucentCircleButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.black.withValues(alpha: 0.4),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 38,
            height: 38,
            child: Icon(
              icon,
              color: Colors.white,
              size: 18,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildUnderlineTab({
    required String tabKey,
    required String label,
  }) {
    final isSelected = _selectedTab == tabKey;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() {
        _selectedTab = tabKey;
        if (tabKey == 'reviews') {
          _hasOpenedReviewsTab = true;
        }
      }),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 15,
                fontWeight: isSelected ? FontWeight.w800 : FontWeight.w500,
                color: isSelected ? Colors.black : Colors.grey.shade500,
                letterSpacing: -0.2,
              ),
            ),
          ),
          AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            height: 2,
            width: isSelected ? (label.length * 8.2).clamp(44.0, 110.0) : 0,
            decoration: BoxDecoration(
              color: isSelected ? Colors.black : Colors.transparent,
              borderRadius: BorderRadius.circular(1),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabBody({
    required BuildContext context,
    required String targetSalonId,
    required AsyncValue<List<PrestationModel>> prestationsAsync,
  }) {
    if (_selectedTab == 'services') {
      return prestationsAsync.when(
        loading: () => const PrestationsSkeletonList(),
        error: (error, _) => Padding(
          padding: const EdgeInsets.all(32.0),
          child: Center(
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
            return Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 32,
                vertical: 64,
              ),
              child: Center(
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
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: const EdgeInsets.only(top: 4, bottom: 40),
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
                  milliseconds: 300 + (index * 30).clamp(0, 200),
                ),
                curve: Curves.easeOutCubic,
                builder: (context, value, child) {
                  return Opacity(
                    opacity: value,
                    child: Transform.translate(
                      offset: Offset(0, (1.0 - value) * 12.0),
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
      );
    }

    if (_selectedTab == 'portfolio') {
      return _SalonPortfolioTab(salonId: targetSalonId);
    }

    return _SalonReviewsTab(salonId: targetSalonId);
  }
}

/// Onglet Portfolio chargé paresseusement (uniquement lorsque l'utilisateur clique sur "Portfolio").
class _SalonPortfolioTab extends ConsumerWidget {
  final String salonId;

  const _SalonPortfolioTab({required this.salonId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (salonId.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 64),
        child: Center(
          child: Text(
            'Aucune réalisation publiée pour le moment.',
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

    final portfolioAsync = ref.watch(salonPortfolioProvider(salonId));

    return portfolioAsync.when(
      loading: () => const PortfolioSkeletonGrid(),
      error: (error, _) => Padding(
        padding: const EdgeInsets.all(32.0),
        child: Center(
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
          return Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 32,
              vertical: 64,
            ),
            child: Center(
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

        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
          child: PortfolioGridView(
            items: items,
            canDelete: false,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
          ),
        );
      },
    );
  }
}

/// Onglet Avis chargé paresseusement (uniquement lorsque l'utilisateur clique sur "Avis").
class _SalonReviewsTab extends ConsumerWidget {
  final String salonId;

  const _SalonReviewsTab({required this.salonId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (salonId.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 64),
        child: Center(
          child: Text(
            'Aucun avis client pour le moment.',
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

    final reviewsAsync = ref.watch(salonReviewsProvider(salonId));

    return reviewsAsync.when(
      loading: () => const ReviewsSkeletonList(),
      error: (error, _) => Padding(
        padding: const EdgeInsets.all(32.0),
        child: Center(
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
          return Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 32,
              vertical: 64,
            ),
            child: Center(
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
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 40),
          itemCount: reviews.length,
          separatorBuilder: (_, _) => const SizedBox(height: 12),
          itemBuilder: (context, index) {
            return ReviewCard(review: reviews[index]);
          },
        );
      },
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
