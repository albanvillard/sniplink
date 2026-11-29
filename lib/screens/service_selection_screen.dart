import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/prestation_model.dart';
import '../providers/barber_provider.dart';
import '../providers/prestation_provider.dart';
import '../widgets/avatar_widget.dart';
import 'slot_selection_screen.dart';

export '../models/prestation_model.dart';
export '../providers/prestation_provider.dart';

class ServiceSelectionScreen extends ConsumerWidget {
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
  Widget build(BuildContext context, WidgetRef ref) {
    final targetSalonId = salonId?.trim() ?? '';
    final targetId = coiffeurId?.trim() ?? '';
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

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        iconTheme: const IconThemeData(color: Colors.black),
        title: Text(
          coiffeurName != null && coiffeurName!.trim().isNotEmpty
              ? 'Prestations · $coiffeurName'
              : 'Prestations',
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
              if (socialLinks.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 14, 24, 10),
                  child: SalonSocialChips(socialLinks: socialLinks),
                ),
                Divider(
                  height: 0.5,
                  thickness: 0.5,
                  color: Colors.grey.shade200,
                ),
              ],
              Expanded(
                child: prestationsAsync.when(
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
              // Gestion du cas où aucune prestation n'est trouvée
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

              // Liste dynamique construite à partir des données Firestore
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
                      milliseconds: 400 + (index * 40).clamp(0, 300),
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
                              coiffeurId: coiffeurId,
                              coiffeurName: coiffeurName,
                            ),
                          ),
                        );
                      },
                    ),
                  );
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
      splashColor: Colors.grey.shade100,
      highlightColor: Colors.grey.shade50,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        child: Row(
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
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: Colors.black,
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              Icons.chevron_right,
              size: 18,
              color: Colors.grey.shade400,
            ),
          ],
        ),
      ),
    );
  }
}
