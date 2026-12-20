import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../controllers/auth_controller.dart';
import '../../models/salon_model.dart';
import '../../providers/barber_provider.dart';
import '../../repositories/auth_repository.dart';
import '../../services/cloudinary_service.dart';
import '../../widgets/avatar_widget.dart';
import '../edit_profile_screen.dart';
import '../legal_screen.dart';
import '../manage_services_screen.dart';
import '../pro_portfolio_screen.dart';
import '../pro_reviews_screen.dart';
import '../pro_social_links_screen.dart';
import '../pro_stats_screen.dart';
import '../schedule_settings_screen.dart';

class CoiffeurProfileView extends ConsumerStatefulWidget {
  const CoiffeurProfileView({super.key});

  @override
  ConsumerState<CoiffeurProfileView> createState() =>
      _CoiffeurProfileViewState();
}

class _CoiffeurProfileViewState extends ConsumerState<CoiffeurProfileView> {
  bool _isUploadingPhoto = false;

  Future<void> _pickAndSavePhoto({
    required String currentUid,
    required String? activeSalonId,
  }) async {
    if (_isUploadingPhoto || currentUid.isEmpty) return;

    try {
      final pickedFile = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1400,
        maxHeight: 1400,
        imageQuality: 85,
      );
      if (pickedFile == null) return;

      setState(() => _isUploadingPhoto = true);

      final bytes = await pickedFile.readAsBytes();
      final filename = pickedFile.name.trim().isNotEmpty
          ? pickedFile.name.trim()
          : 'salon_cover.jpg';

      final uploadedUrl = await CloudinaryService.uploadMedia(
        bytes,
        filename,
        isVideo: false,
      );

      if (uploadedUrl == null || uploadedUrl.isEmpty) {
        if (mounted) {
          setState(() => _isUploadingPhoto = false);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text(
                'Échec de l\'envoi de la photo vers Cloudinary. Veuillez réessayer.',
              ),
              backgroundColor: Colors.red.shade800,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        return;
      }

      final firestore = FirebaseFirestore.instance;

      // 1. Sauvegarde de l'URL Cloudinary dans users/{uid}
      await firestore.collection('users').doc(currentUid).set(
        {
          'photoUrl': uploadedUrl,
          'photoBase64': uploadedUrl,
        },
        SetOptions(merge: true),
      );

      // 2. Sauvegarde de l'URL Cloudinary dans salons/{activeSalonId} si un espace est actif
      if (activeSalonId != null && activeSalonId.trim().isNotEmpty) {
        await firestore.collection('salons').doc(activeSalonId.trim()).set(
          {
            'photoUrl': uploadedUrl,
            'photoBase64': uploadedUrl,
          },
          SetOptions(merge: true),
        );
      }

      if (mounted) {
        setState(() => _isUploadingPhoto = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text(
              'Photo haute définition mise à jour avec succès.',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
            backgroundColor: Colors.black,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isUploadingPhoto = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Erreur lors de l\'import de la photo : $e'),
            backgroundColor: Colors.red.shade800,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _handleLogout(BuildContext context) async {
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

  String _buildSalonShareLink(String salonId) {
    final base = Uri.base;
    final hasHttpOrigin =
        base.hasScheme && (base.scheme == 'http' || base.scheme == 'https');
    final origin = hasHttpOrigin ? base.origin : 'https://sniplink.app';
    return '$origin/?salon=$salonId';
  }

  void _showShareSalonBottomSheet(
    BuildContext context, {
    required SalonModel? activeSalon,
    required String fallbackName,
    required String fallbackCity,
    required String fallbackId,
  }) {
    final salonId = (activeSalon != null && activeSalon.id.trim().isNotEmpty)
        ? activeSalon.id.trim()
        : fallbackId;
    final salonName =
        (activeSalon != null && activeSalon.name.trim().isNotEmpty)
            ? activeSalon.name.trim()
            : fallbackName;
    final salonCity =
        (activeSalon != null && activeSalon.city.trim().isNotEmpty)
            ? activeSalon.city.trim()
            : fallbackCity;
    final shareLink = _buildSalonShareLink(salonId);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 28),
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
                const SizedBox(height: 24),
                Text(
                  salonName,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: Colors.black,
                    letterSpacing: -0.5,
                  ),
                ),
                if (salonCity.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    salonCity,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      color: Colors.grey.shade600,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
                const SizedBox(height: 24),

                // QR Code noir sur blanc
                Center(
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: Colors.grey.shade200,
                        width: 1.2,
                      ),
                    ),
                    child: QrImageView(
                      data: shareLink,
                      version: QrVersions.auto,
                      size: 200.0,
                      backgroundColor: Colors.white,
                      eyeStyle: const QrEyeStyle(
                        eyeShape: QrEyeShape.square,
                        color: Colors.black,
                      ),
                      dataModuleStyle: const QrDataModuleStyle(
                        dataModuleShape: QrDataModuleShape.square,
                        color: Colors.black,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 24),

                // Encadré gris très clair affichant le lien
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF7F7F8),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: Colors.grey.shade200,
                      width: 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.link_rounded,
                        size: 18,
                        color: Colors.grey.shade600,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          shareLink,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Colors.black87,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Bouton noir "Copier le lien"
                SizedBox(
                  height: 52,
                  child: ElevatedButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: shareLink));
                      if (sheetContext.mounted) {
                        Navigator.of(sheetContext).pop();
                      }
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            backgroundColor: Colors.black,
                            behavior: SnackBarBehavior.floating,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                            content: const Text(
                              'Lien copié !',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        );
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.black,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(
                      Icons.copy_rounded,
                      size: 18,
                      color: Colors.white,
                    ),
                    label: const Text(
                      'Copier le lien',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                      ),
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
    final userModel = ref.watch(userModelProvider).value;
    final firebaseUser = FirebaseAuth.instance.currentUser;
    final activeSalon = ref.watch(activeSalonProvider);

    final currentUid = (userModel != null && userModel.id.isNotEmpty)
        ? userModel.id
        : (firebaseUser?.uid ?? '');
    final activeSalonId =
        (userModel?.activeSalonId?.trim().isNotEmpty == true)
            ? userModel!.activeSalonId!.trim()
            : (activeSalon?.id.trim() ?? '');

    final salonInviteCode = activeSalon?.inviteCode?.trim();
    final isSalonOwnerWithInviteCode = activeSalon != null &&
        activeSalon.type == 'salon' &&
        salonInviteCode != null &&
        salonInviteCode.isNotEmpty &&
        currentUid.isNotEmpty &&
        activeSalon.ownerId == currentUid;

    // Nom dynamique résolu via l'espace actif, le modèle ou Firebase Auth
    final String displayName =
        (activeSalon != null && activeSalon.name.trim().isNotEmpty)
            ? activeSalon.name.trim()
            : (userModel?.displayName.trim().isNotEmpty == true)
                ? userModel!.displayName.trim()
                : (userModel?.firstName != null &&
                        userModel!.firstName!.trim().isNotEmpty)
                    ? '${userModel.firstName} ${userModel.lastName ?? ''}'.trim()
                    : (firebaseUser?.displayName?.trim().isNotEmpty == true)
                        ? firebaseUser!.displayName!.trim()
                        : 'Coiffeur';

    final String email = userModel?.email.isNotEmpty == true
        ? userModel!.email
        : (firebaseUser?.email ?? '');

    final String? photoUrl = firebaseUser?.photoURL;
    final String? photoBase64 =
        (activeSalon?.photoBase64 != null &&
                activeSalon!.photoBase64!.trim().isNotEmpty)
            ? activeSalon.photoBase64
            : userModel?.photoBase64;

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

                // En-tête dynamique : Avatar circulaire cliquable avec icône caméra & Nom
                Center(
                  child: Column(
                    children: [
                      GestureDetector(
                        onTap: () => _pickAndSavePhoto(
                          currentUid: currentUid,
                          activeSalonId: activeSalonId,
                        ),
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            AvatarWidget(
                              photoBase64: photoBase64,
                              fallbackImageUrl: photoUrl,
                              initial: displayName,
                              size: 96,
                              isCircle: true,
                              backgroundColor: const Color(0xFFF2F2F4),
                            ),
                            Positioned(
                              bottom: 0,
                              right: 0,
                              child: Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: Colors.black,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.white,
                                    width: 2,
                                  ),
                                ),
                                child: _isUploadingPhoto
                                    ? const Padding(
                                        padding: EdgeInsets.all(7),
                                        child: CircularProgressIndicator(
                                          color: Colors.white,
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(
                                        Icons.camera_alt_outlined,
                                        size: 15,
                                        color: Colors.white,
                                      ),
                              ),
                            ),
                          ],
                        ),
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
                    ],
                  ),
                ),

                const SizedBox(height: 36),

                // CODE D'INVITATION DU SALON (uniquement si type == 'salon', inviteCode != null et propriétaire)
                if (isSalonOwnerWithInviteCode) ...[
                  _buildSectionHeader('CODE D\'INVITATION ÉQUIPE'),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 16,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Colors.black,
                        width: 1.0,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: Colors.grey.shade100,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.vpn_key_outlined,
                            color: Colors.black,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                activeSalon.name.isNotEmpty
                                    ? 'Inviter un coiffeur · ${activeSalon.name}'
                                    : 'Inviter un coiffeur',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.grey.shade600,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                salonInviteCode,
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.black,
                                  letterSpacing: 3.0,
                                ),
                              ),
                            ],
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: () async {
                            await Clipboard.setData(
                              ClipboardData(text: salonInviteCode),
                            );
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  backgroundColor: Colors.black,
                                  behavior: SnackBarBehavior.floating,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  content: Text(
                                    'Code $salonInviteCode copié dans le presse-papiers.',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              );
                            }
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.black,
                            side: const BorderSide(
                              color: Colors.black,
                              width: 1,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          icon: const Icon(
                            Icons.copy_rounded,
                            size: 16,
                            color: Colors.black,
                          ),
                          label: const Text(
                            'Copier',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: Colors.black,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 28),
                ],

                // SECTION 1 : GESTION DU SALON
                _buildSectionHeader('GESTION DU SALON'),
                const SizedBox(height: 8),
                _buildMenuContainer(
                  children: [
                    ListTile(
                      leading: const Icon(
                        Icons.bar_chart_rounded,
                        color: Colors.black,
                        size: 22,
                      ),
                      title: const Text(
                        'Statistiques',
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
                            builder: (context) => const ProStatsScreen(),
                          ),
                        );
                      },
                    ),
                    Divider(height: 1, thickness: 0.5, color: Colors.grey[200]),
                    ListTile(
                      leading: const Icon(
                        Icons.schedule,
                        color: Colors.black,
                        size: 22,
                      ),
                      title: const Text(
                        'Gérer mes horaires',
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
                            builder: (context) =>
                                const ScheduleSettingsScreen(),
                          ),
                        );
                      },
                    ),
                    Divider(height: 1, thickness: 0.5, color: Colors.grey[200]),
                    ListTile(
                      leading: const Icon(
                        Icons.cut,
                        color: Colors.black,
                        size: 22,
                      ),
                      title: const Text(
                        'Gérer mes prestations',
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
                            builder: (context) => const ManageServicesScreen(),
                          ),
                        );
                      },
                    ),
                    Divider(height: 1, thickness: 0.5, color: Colors.grey[200]),
                    ListTile(
                      leading: const Icon(
                        Icons.photo_library_outlined,
                        color: Colors.black,
                        size: 22,
                      ),
                      title: const Text(
                        'Mon portfolio',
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
                            builder: (context) => const ProPortfolioScreen(),
                          ),
                        );
                      },
                    ),
                    Divider(height: 1, thickness: 0.5, color: Colors.grey[200]),
                    ListTile(
                      leading: const Icon(
                        Icons.qr_code_2,
                        color: Colors.black,
                        size: 22,
                      ),
                      title: const Text(
                        'Partager mon lien de réservation',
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
                      onTap: () => _showShareSalonBottomSheet(
                        context,
                        activeSalon: activeSalon,
                        fallbackName: displayName,
                        fallbackCity: userModel?.city ?? '',
                        fallbackId: userModel?.activeSalonId ?? currentUid,
                      ),
                    ),
                    Divider(height: 1, thickness: 0.5, color: Colors.grey[200]),
                    ListTile(
                      leading: const Icon(
                        Icons.alternate_email,
                        color: Colors.black,
                        size: 22,
                      ),
                      title: const Text(
                        'Mes réseaux sociaux',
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
                            builder: (context) => const ProSocialLinksScreen(),
                          ),
                        );
                      },
                    ),
                    Divider(height: 1, thickness: 0.5, color: Colors.grey[200]),
                    ListTile(
                      leading: const Icon(
                        Icons.star_border_rounded,
                        color: Colors.black,
                        size: 22,
                      ),
                      title: const Text(
                        'Mes avis clients',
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
                            builder: (context) => const ProReviewsScreen(),
                          ),
                        );
                      },
                    ),
                  ],
                ),

                const SizedBox(height: 28),

                // SECTION 2 : COMPTE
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
                      onTap: () => _handleLogout(context),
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
