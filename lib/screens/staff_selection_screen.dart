import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/salon_model.dart';
import '../models/user_model.dart';
import '../providers/review_provider.dart';
import '../widgets/avatar_widget.dart';
import 'service_selection_screen.dart';

/// Provider qui récupère la liste des profils UserModel à partir d'une liste d'UIDs (staffIds).
final salonStaffUsersProvider =
    FutureProvider.family<List<UserModel>, String>((ref, staffKey) async {
  final ids = staffKey
      .split(',')
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();
  if (ids.isEmpty) return const <UserModel>[];

  final firestore = FirebaseFirestore.instance;
  final List<UserModel> result = [];

  for (final uid in ids) {
    try {
      final doc = await firestore.collection('users').doc(uid).get();
      if (doc.exists && doc.data() != null) {
        result.add(
          UserModel.fromMap({
            ...doc.data()!,
            'id': doc.id,
          }),
        );
      } else {
        result.add(
          UserModel(
            id: uid,
            email: '',
            role: 'pro',
            displayName: 'Coiffeur',
            createdAt: DateTime.now(),
          ),
        );
      }
    } catch (_) {}
  }

  return result;
});

class StaffSelectionScreen extends ConsumerWidget {
  final SalonModel salon;

  const StaffSelectionScreen({
    super.key,
    required this.salon,
  });

  void _navigateToServices(
    BuildContext context, {
    required String selectedCoiffeurId,
    required String displayTitle,
  }) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ServiceSelectionScreen(
          salonId: salon.id,
          coiffeurId: selectedCoiffeurId,
          coiffeurName: displayTitle,
          salonOwnerId: salon.ownerId,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final staffKey = salon.staffIds.join(',');
    final staffAsync = ref.watch(salonStaffUsersProvider(staffKey));
    final salonName =
        salon.name.trim().isNotEmpty ? salon.name.trim() : 'Salon';

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        iconTheme: const IconThemeData(color: Colors.black),
        title: Text(
          'Choisir un coiffeur · $salonName',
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
          child: staffAsync.when(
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
                  'Impossible de charger l\'équipe.\n$error',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey.shade600, fontSize: 14),
                ),
              ),
            ),
            data: (staffMembers) {
              // Coiffeur sélectionné pour l'option "Sans préférence"
              final defaultAvailableId = salon.staffIds.isNotEmpty
                  ? salon.staffIds.first
                  : salon.ownerId;

              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 24,
                ),
                children: [
                  const Text(
                    'Avec qui souhaitez-vous réserver ?',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: Colors.black,
                      letterSpacing: -0.6,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Sélectionnez un professionnel de l\'équipe ou choisissez sans préférence.',
                    style: TextStyle(
                      fontSize: 14,
                      color: Colors.grey.shade600,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      SalonRatingBadge(salonId: salon.id),
                    ],
                  ),
                  if (salon.socialLinks.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    SalonSocialChips(socialLinks: salon.socialLinks),
                  ],
                  const SizedBox(height: 24),

                  // 1. OPTION "SANS PRÉFÉRENCE"
                  _buildChoiceCard(
                    leadingWidget: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: Colors.black,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.auto_awesome_outlined,
                        size: 20,
                        color: Colors.white,
                      ),
                    ),
                    title: 'Sans préférence',
                    subtitle: 'Premier coiffeur disponible au salon',
                    isHighlighted: true,
                    onTap: () => _navigateToServices(
                      context,
                      selectedCoiffeurId: defaultAvailableId,
                      displayTitle: salonName,
                    ),
                  ),
                  const SizedBox(height: 20),

                  Text(
                    'L\'ÉQUIPE DU SALON',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.2,
                      color: Colors.grey.shade500,
                    ),
                  ),
                  const SizedBox(height: 12),

                  // 2. LISTE DES MEMBRES DU STAFF
                  ...staffMembers.map((member) {
                    final fullName =
                        '${member.firstName ?? ''} ${member.lastName ?? ''}'
                            .trim();
                    final memberName = fullName.isNotEmpty
                        ? fullName
                        : (member.displayName.trim().isNotEmpty
                            ? member.displayName.trim()
                            : (member.email.isNotEmpty
                                ? member.email.split('@').first
                                : 'Coiffeur'));
                    final subtitle = (member.specialty != null &&
                            member.specialty!.trim().isNotEmpty)
                        ? member.specialty!.trim()
                        : (member.id == salon.ownerId
                            ? 'Responsable · Barber'
                            : 'Coiffeur · Barber');

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _buildChoiceCard(
                        leadingWidget: AvatarWidget(
                          photoBase64: member.photoBase64,
                          initial: memberName,
                          size: 44,
                          borderRadius: 12,
                        ),
                        title: memberName,
                        subtitle: subtitle,
                        isHighlighted: false,
                        onTap: () => _navigateToServices(
                          context,
                          selectedCoiffeurId: member.id,
                          displayTitle: '$salonName · $memberName',
                        ),
                      ),
                    );
                  }),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildChoiceCard({
    required Widget leadingWidget,
    required String title,
    required String subtitle,
    required bool isHighlighted,
    required VoidCallback onTap,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isHighlighted ? Colors.black : Colors.grey.shade200,
          width: isHighlighted ? 1.3 : 1.0,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
            child: Row(
              children: [
                leadingWidget,
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Colors.black,
                          letterSpacing: -0.3,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 13,
                          color: Colors.grey.shade600,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: Colors.black,
                  size: 22,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
