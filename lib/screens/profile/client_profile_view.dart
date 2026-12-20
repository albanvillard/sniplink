import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../controllers/auth_controller.dart';
import '../../repositories/auth_repository.dart';
import '../../widgets/avatar_widget.dart';
import '../edit_profile_screen.dart';
import '../legal_screen.dart';

class ClientProfileView extends ConsumerWidget {
  const ClientProfileView({super.key});

  Future<void> _handleLogout(BuildContext context, WidgetRef ref) async {
    final shouldLogout = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        title: const Text(
          'Déconnexion',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: Colors.black,
            letterSpacing: -0.3,
          ),
        ),
        content: const Text(
          'Êtes-vous sûr de vouloir vous déconnecter ?',
          style: TextStyle(color: Colors.black87, fontSize: 15),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              'Annuler',
              style: TextStyle(
                color: Colors.grey.shade700,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text(
              'Se déconnecter',
              style: TextStyle(
                color: Colors.red,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );

    if (shouldLogout == true) {
      await ref.read(authControllerProvider.notifier).signOut();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userModel = ref.watch(userModelProvider).value;
    final firebaseUser = FirebaseAuth.instance.currentUser;

    final String displayName = (userModel?.displayName.trim().isNotEmpty == true)
        ? userModel!.displayName.trim()
        : (userModel?.firstName != null && userModel!.firstName!.trim().isNotEmpty)
            ? '${userModel.firstName} ${userModel.lastName ?? ''}'.trim()
            : (firebaseUser?.displayName?.trim().isNotEmpty == true)
                ? firebaseUser!.displayName!.trim()
                : 'Client';

    final String email = userModel?.email.isNotEmpty == true
        ? userModel!.email
        : (firebaseUser?.email ?? '');

    final String? photoUrl = firebaseUser?.photoURL;

    return Scaffold(
      backgroundColor: Colors.white,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 12),

                // En-tête dynamique : Photo de profil ronde & Nom
                Center(
                  child: Column(
                    children: [
                      AvatarWidget(
                        photoBase64: userModel?.photoBase64,
                        fallbackImageUrl: photoUrl,
                        initial: displayName,
                        size: 96,
                        isCircle: true,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        displayName,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: Colors.black,
                          letterSpacing: -0.5,
                        ),
                      ),
                      if (email.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          email,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 14,
                            color: Colors.grey.shade600,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ],
                      if (userModel?.phoneNumber?.trim().isNotEmpty == true) ...[
                        const SizedBox(height: 4),
                        Text(
                          userModel!.phoneNumber!.trim(),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13.5,
                            color: Colors.grey.shade600,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                const SizedBox(height: 36),

                // SECTION COMPTE
                _buildSectionHeader('COMPTE'),
                const SizedBox(height: 8),
                _buildMenuContainer(
                  children: [
                    ListTile(
                      leading: const Icon(
                        Icons.person_outline,
                        color: Colors.black,
                        size: 22,
                      ),
                      title: const Text(
                        'Modifier mon profil',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: Colors.black,
                        ),
                      ),
                      trailing: Icon(
                        Icons.chevron_right,
                        color: Colors.grey.shade400,
                        size: 20,
                      ),
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => const EditProfileScreen(),
                          ),
                        );
                      },
                    ),
                    Divider(height: 1, thickness: 0.5, color: Colors.grey[200]),
                    ListTile(
                      leading: const Icon(
                        Icons.gavel_outlined,
                        color: Colors.black,
                        size: 22,
                      ),
                      title: const Text(
                        'Mentions légales & Confidentialité',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: Colors.black,
                        ),
                      ),
                      trailing: Icon(
                        Icons.chevron_right,
                        color: Colors.grey.shade400,
                        size: 20,
                      ),
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => const LegalScreen(),
                          ),
                        );
                      },
                    ),
                    Divider(height: 1, thickness: 0.5, color: Colors.grey[200]),
                    ListTile(
                      leading: const Icon(
                        Icons.logout,
                        color: Colors.red,
                        size: 22,
                      ),
                      title: const Text(
                        'Déconnexion',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: Colors.red,
                        ),
                      ),
                      trailing: Icon(
                        Icons.chevron_right,
                        color: Colors.red.shade300,
                        size: 20,
                      ),
                      onTap: () => _handleLogout(context, ref),
                    ),
                    Divider(height: 1, thickness: 0.5, color: Colors.grey[200]),
                    ListTile(
                      leading: Icon(
                        Icons.delete_forever_outlined,
                        color: Colors.red.shade700,
                        size: 22,
                      ),
                      title: Text(
                        'Supprimer mon compte',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Colors.red.shade700,
                        ),
                      ),
                      trailing: Icon(
                        Icons.chevron_right,
                        color: Colors.red.shade200,
                        size: 20,
                      ),
                      onTap: () => AccountDeletionHelper.confirmAndDeleteAccount(
                        context,
                        ref,
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 40),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 4),
      child: Text(
        title,
        style: TextStyle(
          color: Colors.grey.shade600,
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.1,
        ),
      ),
    );
  }

  Widget _buildMenuContainer({required List<Widget> children}) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: Colors.grey.shade200,
          width: 0.8,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: children,
      ),
    );
  }
}
