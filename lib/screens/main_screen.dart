import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../controllers/auth_controller.dart';
import '../repositories/auth_repository.dart';
import 'agenda_screen.dart';
import 'client/loyalty_screen.dart';
import 'clients_directory_screen.dart';
import 'feed_screen.dart';
import 'profile/profil_screen.dart';

class MainScreen extends ConsumerStatefulWidget {
  const MainScreen({super.key});

  @override
  ConsumerState<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends ConsumerState<MainScreen> {
  int _currentIndex = 0;

  @override
  Widget build(BuildContext context) {
    final userModel = ref.watch(userModelProvider).value;
    final isCoiffeur = userModel?.isPro == true;

    final screens = <Widget>[
      const FeedScreen(), // Onglet 0 : Liste des professionnels / Prestations
      const AgendaScreen(), // Onglet 1 : Agenda Client / Coiffeur
      if (isCoiffeur) const ClientsDirectoryScreen(), // Onglet 2 (Coiffeur) : Fiches Clients CRM
      if (!isCoiffeur) const LoyaltyScreen(), // Onglet 2 (Client) : Programme de Fidélité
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
      if (!isCoiffeur)
        const NavigationDestination(
          icon: Icon(Icons.card_giftcard_outlined),
          selectedIcon: Icon(Icons.card_giftcard),
          label: 'Fidélité',
        ),
      const NavigationDestination(
        icon: Icon(Icons.person_outline),
        selectedIcon: Icon(Icons.person),
        label: 'Profil',
      ),
    ];

    // Sécurité au cas où le rôle bascule à chaud
    final safeIndex = _currentIndex.clamp(0, screens.length - 1);
    // TODO: VIP
    // final isVip = userModel?.isPremium == true;

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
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
