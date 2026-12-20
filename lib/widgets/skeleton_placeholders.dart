import 'package:flutter/material.dart';

/// Boîte squelette minimaliste gris clair avec pulsation douce (style Apple)
/// pour offrir un ressenti de chargement instantané.
class SkeletonBox extends StatefulWidget {
  final double? width;
  final double height;
  final double borderRadius;
  final bool isCircle;

  const SkeletonBox({
    super.key,
    this.width,
    required this.height,
    this.borderRadius = 8,
    this.isCircle = false,
  });

  @override
  State<SkeletonBox> createState() => _SkeletonBoxState();
}

class _SkeletonBoxState extends State<SkeletonBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<Color?> _colorAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 950),
    )..repeat(reverse: true);

    _colorAnimation = ColorTween(
      begin: const Color(0xFFF2F2F4),
      end: const Color(0xFFE5E5EA),
    ).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _colorAnimation,
      builder: (context, _) {
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            color: _colorAnimation.value ?? const Color(0xFFF2F2F4),
            shape: widget.isCircle ? BoxShape.circle : BoxShape.rectangle,
            borderRadius: widget.isCircle
                ? null
                : BorderRadius.circular(widget.borderRadius),
          ),
        );
      },
    );
  }
}

/// Squelette minimaliste pour la liste d'établissements de l'accueil (`FeedScreen`).
class FeedSkeletonList extends StatelessWidget {
  final int itemCount;

  const FeedSkeletonList({super.key, this.itemCount = 4});

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      itemCount: itemCount,
      separatorBuilder: (_, _) => const SizedBox(height: 16),
      itemBuilder: (context, index) {
        return Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.grey.shade200, width: 1),
          ),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  SkeletonBox(width: 56, height: 56, isCircle: true),
                  SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            SkeletonBox(width: 140, height: 16, borderRadius: 6),
                            SkeletonBox(width: 64, height: 22, borderRadius: 12),
                          ],
                        ),
                        SizedBox(height: 10),
                        SkeletonBox(width: 100, height: 13, borderRadius: 6),
                      ],
                    ),
                  ),
                ],
              ),
              SizedBox(height: 18),
              SkeletonBox(
                width: double.infinity,
                height: 46,
                borderRadius: 12,
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Squelette minimaliste pour la liste des prestations (`ServiceSelectionScreen` / `ManageServicesScreen`).
class PrestationsSkeletonList extends StatelessWidget {
  final int itemCount;
  final bool shrinkWrap;

  const PrestationsSkeletonList({
    super.key,
    this.itemCount = 5,
    this.shrinkWrap = true,
  });

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      shrinkWrap: shrinkWrap,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.only(top: 4, bottom: 32),
      itemCount: itemCount,
      separatorBuilder: (_, _) => Divider(
        height: 1,
        thickness: 0.5,
        color: Colors.grey.shade200,
        indent: 24,
        endIndent: 24,
      ),
      itemBuilder: (context, index) {
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SkeletonBox(
                      width: index.isEven ? 160 : 125,
                      height: 15,
                      borderRadius: 6,
                    ),
                    const SizedBox(height: 8),
                    const SkeletonBox(width: 64, height: 12, borderRadius: 6),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              const SkeletonBox(width: 48, height: 16, borderRadius: 6),
            ],
          ),
        );
      },
    );
  }
}

/// Squelette minimaliste 3 colonnes pour l'onglet Portfolio.
class PortfolioSkeletonGrid extends StatelessWidget {
  const PortfolioSkeletonGrid({super.key});

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 6,
        mainAxisSpacing: 6,
        childAspectRatio: 1,
      ),
      itemCount: 9,
      itemBuilder: (_, _) => const SkeletonBox(
        height: 100,
        borderRadius: 6,
      ),
    );
  }
}

/// Squelette minimaliste pour la liste d'avis clients.
class ReviewsSkeletonList extends StatelessWidget {
  const ReviewsSkeletonList({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 40),
      itemCount: 3,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (_, _) => Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.grey.shade200),
        ),
        child: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                SkeletonBox(width: 110, height: 14, borderRadius: 6),
                SkeletonBox(width: 64, height: 12, borderRadius: 6),
              ],
            ),
            SizedBox(height: 10),
            SkeletonBox(width: 90, height: 13, borderRadius: 6),
            SizedBox(height: 12),
            SkeletonBox(width: double.infinity, height: 12, borderRadius: 6),
            SizedBox(height: 6),
            SkeletonBox(width: 200, height: 12, borderRadius: 6),
          ],
        ),
      ),
    );
  }
}

/// Squelette minimaliste pour la sélection d'équipe (`StaffSelectionScreen`).
class StaffSkeletonList extends StatelessWidget {
  const StaffSkeletonList({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      itemCount: 3,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (_, _) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.grey.shade200),
        ),
        child: const Row(
          children: [
            SkeletonBox(width: 48, height: 48, isCircle: true),
            SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkeletonBox(width: 130, height: 15, borderRadius: 6),
                  SizedBox(height: 8),
                  SkeletonBox(width: 95, height: 12, borderRadius: 6),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Squelette minimaliste pour le Fichier client (`ProClientsScreen`).
class ClientsSkeletonList extends StatelessWidget {
  final int itemCount;

  const ClientsSkeletonList({super.key, this.itemCount = 6});

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      itemCount: itemCount,
      separatorBuilder: (_, _) => Divider(
        height: 1,
        thickness: 0.5,
        color: Colors.grey.shade200,
      ),
      itemBuilder: (_, index) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
        child: Row(
          children: [
            const SkeletonBox(width: 44, height: 44, isCircle: true),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkeletonBox(
                    width: index.isEven ? 140 : 115,
                    height: 14,
                    borderRadius: 6,
                  ),
                  const SizedBox(height: 8),
                  SkeletonBox(
                    width: index.isEven ? 190 : 155,
                    height: 11,
                    borderRadius: 6,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const SkeletonBox(width: 54, height: 20, borderRadius: 10),
          ],
        ),
      ),
    );
  }
}
