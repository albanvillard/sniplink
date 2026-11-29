import 'package:firebase_auth/firebase_auth.dart';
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
    final currentUid = FirebaseAuth.instance.currentUser?.uid;

    return userModelAsync.when(
      data: (userModel) {
        if (userModel == null) {
          if (currentUid != null && currentUid.isNotEmpty) {
            return const Scaffold(
              backgroundColor: Colors.white,
              body: Center(
                child: CircularProgressIndicator(color: Colors.black),
              ),
            );
          }
          return const Scaffold(
            backgroundColor: Colors.white,
            body: Center(child: Text('Erreur: Utilisateur non trouvé')),
          );
        }

        final role = userModel.role.toLowerCase().trim();
        switch (role) {
          case 'pro':
          case 'coiffeur':
            return const CoiffeurProfileView();
          case 'admin':
            return const AdminProfileView();
          case 'client':
          case 'user':
          default:
            return const ClientProfileView();
        }
      },
      loading: () => const Scaffold(
        backgroundColor: Colors.white,
        body: Center(child: CircularProgressIndicator(color: Colors.black)),
      ),
      error: (e, st) => Scaffold(
        backgroundColor: Colors.white,
        body: Center(child: Text('Erreur: $e')),
      ),
    );
  }
}
