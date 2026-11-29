import 'dart:ui';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../repositories/auth_repository.dart';
// TODO: VIP
// import 'premium_club_screen.dart';

/// Provider réactif qui calcule les tampons acquis par le client connecté.
/// En l'absence de rendez-vous dans Firestore, 6 tampons sont affichés par défaut pour la démo visuelle.
final clientLoyaltyPointsProvider = StreamProvider<int>((ref) {
  final user = ref.watch(authStateChangesProvider).value;
  if (user == null) return Stream.value(6);

  return FirebaseFirestore.instance
      .collection('appointments')
      .where('clientId', isEqualTo: user.uid)
      .snapshots()
      .map((snapshot) {
    final completedCount = snapshot.docs.where((doc) {
      final status =
          (doc.data()['status'] ?? '').toString().toLowerCase().trim();
      return status == 'confirmed' ||
          status == 'confirmé' ||
          status == 'completed' ||
          status == 'terminé';
    }).length;

    if (completedCount == 0) return 6;
    final currentCycle = completedCount % 10;
    return currentCycle == 0 ? 10 : currentCycle;
  });
});

// TODO: VIP - Composant GlassCard conservé pour réactivation ultérieure du mode VIP
class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(24),
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1A2B4C).withValues(alpha: 0.06),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 15.0, sigmaY: 15.0),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(24),
              splashColor: Colors.white.withValues(alpha: 0.2),
              highlightColor: Colors.white.withValues(alpha: 0.1),
              child: Container(
                padding: padding,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.8),
                    width: 1.5,
                  ),
                ),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class LoyaltyScreen extends ConsumerWidget {
  const LoyaltyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // TODO: VIP
    // final userModel = ref.watch(userModelProvider).value;
    // final isPremium = userModel?.isPremium == true;

    final pointsAsync = ref.watch(clientLoyaltyPointsProvider);
    final acquiredPoints = pointsAsync.value ?? 6;
    final remaining = (10 - acquiredPoints).clamp(0, 10);

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        // TODO: VIP
        // title: Text(isPremium ? 'Sniplink VIP Club' : 'Fidélité'),
        title: const Text(
          'Fidélité',
          style: TextStyle(
            color: Colors.black,
            fontWeight: FontWeight.w800,
            fontSize: 20,
            letterSpacing: -0.5,
          ),
        ),
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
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
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 1. CARTE DE FIDÉLITÉ CLASSIQUE EN MODE CLAIR
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.black, width: 1.2),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.04),
                        blurRadius: 16,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Votre fidélité',
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: Colors.black,
                              letterSpacing: -0.6,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              '$acquiredPoints / 10',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Cumulez 10 tampons et bénéficiez d\'une coupe offerte.',
                        style: TextStyle(
                          fontSize: 13,
                          color: Colors.grey.shade600,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                      const SizedBox(height: 28),

                      // Ligne de 10 petits cercles
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: List.generate(10, (index) {
                          final isFilled = index < acquiredPoints;
                          return Container(
                            width: 24,
                            height: 24,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isFilled ? Colors.black : Colors.white,
                              border: Border.all(
                                color: Colors.black,
                                width: 1.2,
                              ),
                            ),
                            child: isFilled
                                ? const Icon(
                                    Icons.check,
                                    size: 14,
                                    color: Colors.white,
                                  )
                                : null,
                          );
                        }),
                      ),
                      const SizedBox(height: 24),
                      Divider(
                        height: 1,
                        thickness: 0.5,
                        color: Colors.grey.shade200,
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Icon(
                            Icons.card_giftcard,
                            size: 18,
                            color: Colors.grey.shade800,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              remaining == 0
                                  ? 'Félicitations ! Votre prochaine coupe est offerte.'
                                  : 'Encore $remaining coupe${remaining > 1 ? 's' : ''} avant votre récompense',
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: Colors.black,
                                letterSpacing: -0.2,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                // TODO: VIP - Bouton "Découvrir le Club Premium" & Navigation vers PremiumClubScreen
                // const SizedBox(height: 28),
                // Container(
                //   width: double.infinity,
                //   height: 56,
                //   decoration: BoxDecoration(
                //     borderRadius: BorderRadius.circular(14),
                //     boxShadow: [
                //       BoxShadow(
                //         color: Colors.black.withValues(alpha: 0.12),
                //         blurRadius: 18,
                //         offset: const Offset(0, 8),
                //       ),
                //     ],
                //   ),
                //   child: ElevatedButton(
                //     onPressed: () {
                //       Navigator.push(
                //         context,
                //         MaterialPageRoute(
                //           builder: (context) => const PremiumClubScreen(),
                //         ),
                //       );
                //     },
                //     style: ElevatedButton.styleFrom(
                //       backgroundColor: Colors.black,
                //       foregroundColor: Colors.white,
                //       elevation: 0,
                //       shape: RoundedRectangleBorder(
                //         borderRadius: BorderRadius.circular(14),
                //       ),
                //       padding: const EdgeInsets.symmetric(horizontal: 20),
                //     ),
                //     child: const Row(
                //       mainAxisAlignment: MainAxisAlignment.center,
                //       children: [
                //         Icon(
                //           Icons.workspace_premium_outlined,
                //           size: 20,
                //           color: Colors.white,
                //         ),
                //         SizedBox(width: 10),
                //         Text(
                //           'Découvrir le Club Premium',
                //           style: TextStyle(
                //             fontSize: 15,
                //             fontWeight: FontWeight.w700,
                //             letterSpacing: -0.2,
                //           ),
                //         ),
                //         SizedBox(width: 8),
                //         Icon(
                //           Icons.arrow_forward_rounded,
                //           size: 18,
                //           color: Colors.white,
                //         ),
                //       ],
                //     ),
                //   ),
                // ),

                // TODO: VIP - Affichage VIP (GlassCard / Vos Avantages VIP)
                // if (isPremium) ...[
                //   const Text(
                //     'Vos Avantages VIP',
                //     style: TextStyle(
                //       fontSize: 18,
                //       fontWeight: FontWeight.w800,
                //       color: Colors.black,
                //       letterSpacing: -0.4,
                //     ),
                //   ),
                //   const SizedBox(height: 16),
                //   GlassCard(
                //     padding: const EdgeInsets.all(20),
                //     child: const Text('Créneaux d\'urgence débloqués'),
                //   ),
                //   const SizedBox(height: 16),
                //   GlassCard(
                //     padding: const EdgeInsets.all(20),
                //     child: const Text(
                //       '-20% sur la prochaine coupe si vous taguez @banban.cuts en Story aujourd\'hui.',
                //     ),
                //   ),
                // ],

                const SizedBox(height: 36),

                // SECTION AVANTAGES DU PROGRAMME STANDARD
                Text(
                  'AVANTAGES DU PROGRAMME',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                    color: Colors.grey.shade500,
                  ),
                ),
                const SizedBox(height: 16),
                _buildStandardBenefitTile(
                  icon: Icons.cut,
                  title: '10ème coupe offerte',
                  subtitle:
                      'Valable sur l\'ensemble des prestations du catalogue.',
                ),
                Divider(
                  height: 20,
                  thickness: 0.5,
                  color: Colors.grey.shade200,
                ),
                _buildStandardBenefitTile(
                  icon: Icons.flash_on_outlined,
                  title: 'Priorité sur les créneaux',
                  subtitle:
                      'Accès anticipé aux créneaux du week-end et soirées.',
                ),
                Divider(
                  height: 20,
                  thickness: 0.5,
                  color: Colors.grey.shade200,
                ),
                _buildStandardBenefitTile(
                  icon: Icons.percent_outlined,
                  title: 'Réductions sur les soins',
                  subtitle:
                      '-15% sur tous les produits coiffants et soins barbe.',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStandardBenefitTile({
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.grey.shade100,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 18, color: Colors.black),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Colors.black,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 13,
                    color: Colors.grey.shade600,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
