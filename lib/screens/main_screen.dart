import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../controllers/auth_controller.dart';
import '../models/salon_model.dart';
import '../models/user_model.dart';
import '../providers/barber_provider.dart';
import '../providers/crm_providers.dart';
import '../repositories/auth_repository.dart';
import 'agenda_screen.dart';
import 'auth/pro_setup_screen.dart';
// TODO: FIDELITE
// import 'client/loyalty_screen.dart';
import 'feed_screen.dart';
import 'pro_clients_screen.dart';
import 'profile/profil_screen.dart';

class MainScreen extends ConsumerStatefulWidget {
  final bool? isProView;

  const MainScreen({super.key, this.isProView});

  @override
  ConsumerState<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends ConsumerState<MainScreen> {
  int _currentIndex = 0;

  Future<void> _switchActiveSalon(String salonId, UserModel? userModel) async {
    final uid = (userModel != null && userModel.id.isNotEmpty)
        ? userModel.id
        : (FirebaseAuth.instance.currentUser?.uid ?? '');
    if (uid.isEmpty) return;

    await FirebaseFirestore.instance.collection('users').doc(uid).set(
      {'activeSalonId': salonId},
      SetOptions(merge: true),
    );
    ref.invalidate(userModelProvider);
    ref.invalidate(agendaAppointmentsProvider);
    ref.invalidate(salonClientsProvider);
  }

  void _showSalonSwitcherBottomSheet(
    BuildContext context,
    UserModel? userModel,
    List<SalonModel> userSalons,
    SalonModel? activeSalon,
  ) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                const Text(
                  'Vos espaces de travail',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: Colors.black,
                    letterSpacing: -0.4,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Sélectionnez un établissement pour basculer d\'agenda.',
                  style: TextStyle(
                    fontSize: 13,
                    color: Colors.grey.shade600,
                  ),
                ),
                const SizedBox(height: 20),
                if (userSalons.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade50,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.grey.shade200),
                    ),
                    child: Text(
                      'Aucun espace rattaché pour le moment.',
                      style: TextStyle(
                        fontSize: 14,
                        color: Colors.grey.shade700,
                      ),
                    ),
                  )
                else
                  ...userSalons.map((salon) {
                    final isSelected = activeSalon?.id == salon.id;
                    final typeLabel =
                        salon.type == 'salon' ? 'Salon' : 'Indépendant';
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () async {
                          Navigator.of(sheetContext).pop();
                          await _switchActiveSalon(salon.id, userModel);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 14,
                          ),
                          decoration: BoxDecoration(
                            color: isSelected ? Colors.black : Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isSelected
                                  ? Colors.black
                                  : Colors.grey.shade300,
                              width: 1.2,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                salon.type == 'salon'
                                    ? Icons.storefront_outlined
                                    : Icons.person_outline,
                                size: 20,
                                color:
                                    isSelected ? Colors.white : Colors.black,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      salon.name.isNotEmpty
                                          ? salon.name
                                          : 'Espace Pro',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: isSelected
                                            ? Colors.white
                                            : Colors.black,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${salon.city.isNotEmpty ? salon.city : 'Ville non renseignée'} · $typeLabel',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: isSelected
                                            ? Colors.grey.shade300
                                            : Colors.grey.shade600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (isSelected)
                                const Icon(
                                  Icons.check_circle,
                                  size: 18,
                                  color: Colors.white,
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () {
                    Navigator.of(sheetContext).pop();
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const ProSetupScreen(),
                      ),
                    );
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.black,
                    side: const BorderSide(color: Colors.black, width: 1.2),
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    '+ Créer ou rejoindre un autre espace',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: Colors.black,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final userModelAsync = ref.watch(userModelProvider);
    final userModel = userModelAsync.value;

    if (userModelAsync.isLoading &&
        userModel == null &&
        widget.isProView == null) {
      return const Scaffold(
        backgroundColor: Colors.white,
        body: Center(
          child: CircularProgressIndicator(color: Colors.black),
        ),
      );
    }

    final role = userModel?.role.toLowerCase().trim();
    final isCoiffeur = (role == 'pro' || role == 'coiffeur') ||
        (userModel == null && widget.isProView == true);

    final userSalons = ref.watch(userSalonsProvider);
    final activeSalon = ref.watch(activeSalonProvider);

    final screens = <Widget>[
      const FeedScreen(), // Onglet 0 : Liste des professionnels / Prestations
      const AgendaScreen(), // Onglet 1 : Agenda Client / Coiffeur
      if (isCoiffeur)
        const ProClientsScreen(), // Onglet 2 (Pro) : Annuaire Clients Mini-CRM isolé par activeSalonId
      // TODO: FIDELITE
      // if (!isCoiffeur) const LoyaltyScreen(), // Onglet 2 (Client) : Programme de Fidélité
      const ProfilScreen(), // Onglet Profil
    ];

    final destinations = <NavigationDestination>[
      const NavigationDestination(
        icon: Icon(Icons.home_outlined),
        selectedIcon: Icon(Icons.home),
        label: 'Accueil',
      ),
      const NavigationDestination(
        icon: Icon(Icons.calendar_today_outlined),
        selectedIcon: Icon(Icons.calendar_today),
        label: 'Agenda',
      ),
      if (isCoiffeur)
        const NavigationDestination(
          icon: Icon(Icons.people_outline),
          selectedIcon: Icon(Icons.people),
          label: 'Clients',
        ),
      // TODO: FIDELITE
      // if (!isCoiffeur)
      //   const NavigationDestination(
      //     icon: Icon(Icons.card_giftcard_outlined),
      //     selectedIcon: Icon(Icons.card_giftcard),
      //     label: 'Fidélité',
      //   ),
      const NavigationDestination(
        icon: Icon(Icons.person_outline),
        selectedIcon: Icon(Icons.person),
        label: 'Profil',
      ),
    ];

    // Sécurité anti-RangeError (3 onglets côté Client : Accueil, Agenda, Profil)
    final safeIndex = _currentIndex.clamp(0, screens.length - 1);
    // TODO: VIP
    // final isVip = userModel?.isPremium == true;

    final activeSpaceLabel = (activeSalon != null &&
            activeSalon.name.trim().isNotEmpty)
        ? activeSalon.name.trim()
        : ((userModel?.displayName.trim().isNotEmpty == true)
            ? userModel!.displayName.trim()
            : 'Mon espace');

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Sniplink',
              style: TextStyle(
                color: Colors.black,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
              ),
            ),
            // TODO: VIP
            // if (isVip) ...[
            //   const SizedBox(width: 8),
            //   Container(
            //     padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            //     decoration: BoxDecoration(
            //       color: Colors.black,
            //       borderRadius: BorderRadius.circular(6),
            //     ),
            //     child: const Text(
            //       'VIP',
            //       style: TextStyle(
            //         color: Colors.white,
            //         fontSize: 10,
            //         fontWeight: FontWeight.w800,
            //         letterSpacing: 1.2,
            //       ),
            //     ),
            //   ),
            // ],
            if (isCoiffeur) ...[
              const SizedBox(width: 12),
              Flexible(
                child: InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => _showSalonSwitcherBottomSheet(
                    context,
                    userModel,
                    userSalons,
                    activeSalon,
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade100,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: Colors.grey.shade300,
                        width: 1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            activeSpaceLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.black,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.2,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 18,
                          color: Colors.black,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        backgroundColor: Colors.white,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(
              Icons.logout,
              color: Colors.black,
            ),
            onPressed: () {
              ref.read(authControllerProvider.notifier).signOut();
            },
          )
        ],
      ),
      body: IndexedStack(
        index: safeIndex,
        children: screens,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: safeIndex,
        onDestinationSelected: (index) => setState(() => _currentIndex = index),
        backgroundColor: Colors.white,
        indicatorColor: Colors.grey.shade200,
        elevation: 0,
        destinations: destinations,
      ),
    );
  }
}
