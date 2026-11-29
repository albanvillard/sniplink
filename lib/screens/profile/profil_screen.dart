import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../repositories/auth_repository.dart';
import 'client_profile_view.dart';
import 'coiffeur_profile_view.dart';
import 'admin_profile_view.dart';

class ProfilScreen extends ConsumerWidget {
  const ProfilScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userModelAsync = ref.watch(userModelProvider);

    return userModelAsync.when(
      data: (userModel) {
        if (userModel == null) {
          return const Scaffold(
            body: Center(child: Text('Erreur: Utilisateur non trouvé')),
          );
        }

        switch (userModel.role) {
          case 'pro':
          case 'coiffeur':
            return const CoiffeurProfileView();
          case 'admin':
            return const AdminProfileView();
          case 'client':
          case 'user': // "user" est la valeur par défaut actuelle dans le UserModel
          default:
            return const ClientProfileView();
        }
      },
      loading: () => const Scaffold(
        body: Center(child: CircularProgressIndicator(color: Colors.black)),
      ),
      error: (e, st) => Scaffold(
        body: Center(child: Text('Erreur: $e')),
      ),
    );
  }
}
