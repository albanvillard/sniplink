import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../providers/admin_providers.dart';

class AdminProfileView extends ConsumerWidget {
  const AdminProfileView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final totalUsers = ref.watch(totalUsersProvider);
    final totalRealisations = ref.watch(totalRealisationsProvider);
    final latestUsers = ref.watch(latestUsersProvider);

    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // L'en-tête personnalisé (sans utiliser AppBar pour éviter le doublon)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: const [
                      Icon(
                        Icons.shield_outlined,
                        size: 32,
                        color: Colors.black,
                      ),
                      SizedBox(width: 12),
                      Text(
                        "Dashboard Admin",
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w900,
                          color: Colors.black,
                          letterSpacing: -0.5,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 32),

              // Les Métriques Clés
              Row(
                children: [
                  Expanded(
                    child: totalUsers.when(
                      data: (count) => _buildMetricCard(
                        "Total\nUtilisateurs",
                        count.toString(),
                      ),
                      loading: () =>
                          _buildMetricCard("Total\nUtilisateurs", "-"),
                      error: (_, __) =>
                          _buildMetricCard("Total\nUtilisateurs", "Err"),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: totalRealisations.when(
                      data: (count) => _buildMetricCard(
                        "Réalisations\npubliées",
                        count.toString(),
                      ),
                      loading: () =>
                          _buildMetricCard("Réalisations\npubliées", "-"),
                      error: (_, __) =>
                          _buildMetricCard("Réalisations\npubliées", "Err"),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 32),

              // // Modération Button
              // ElevatedButton.icon(
              //   onPressed: () {
              //     // TODO: Navigation vers page de modération
              //   },
              //   icon: const Icon(Icons.flag_outlined, color: Colors.black),
              //   label: const Text(
              //     "Voir les signalements / Modérer le Feed",
              //     style: TextStyle(
              //       fontSize: 14,
              //       fontWeight: FontWeight.bold,
              //       color: Colors.black,
              //     ),
              //   ),
              //   style: ElevatedButton.styleFrom(
              //     backgroundColor: Colors.white,
              //     minimumSize: const Size(double.infinity, 56),
              //     shape: RoundedRectangleBorder(
              //       borderRadius: BorderRadius.circular(12),
              //       side: BorderSide(color: Colors.grey.shade300),
              //     ),
              //     elevation: 0,
              //   ),
              // ),
              const SizedBox(height: 40),

              // Gestion des Utilisateurs Title
              const Text(
                "Derniers inscrits",
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: Colors.black,
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(height: 16),

              // Gestion des Utilisateurs List
              latestUsers.when(
                data: (users) {
                  if (users.isEmpty) {
                    return const Text("Aucun utilisateur trouvé.");
                  }
                  return ListView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: users.length,
                    itemBuilder: (context, index) {
                      final user = users[index];
                      return Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.grey.shade200),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 4,
                          ),
                          title: Text(
                            user.email,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 15,
                            ),
                          ),
                          subtitle: Text(
                            "Rôle : ${user.role}",
                            style: TextStyle(
                              color: Colors.grey.shade600,
                              fontSize: 13,
                            ),
                          ),
                          trailing: IconButton(
                            icon: const Icon(
                              Icons.edit_outlined,
                              color: Colors.black,
                            ),
                            onPressed: () {
                              // TODO: Logique pour modifier le rôle
                            },
                          ),
                        ),
                      );
                    },
                  );
                },
                loading: () => const Center(
                  child: CircularProgressIndicator(color: Colors.black),
                ),
                error: (error, stack) => const Text("Erreur de chargement"),
              ),
              const SizedBox(height: 48),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMetricCard(String label, String value) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: const TextStyle(
              fontSize: 32,
              fontWeight: FontWeight.w900,
              color: Colors.black,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            style: TextStyle(
              fontSize: 14,
              color: Colors.grey.shade600,
              fontWeight: FontWeight.w500,
              height: 1.3,
            ),
          ),
        ],
      ),
    );
  }
}
