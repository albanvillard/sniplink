import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/salon_model.dart';
import '../providers/barber_provider.dart';
import '../repositories/auth_repository.dart';

class ProSocialLinksScreen extends ConsumerStatefulWidget {
  const ProSocialLinksScreen({super.key});

  @override
  ConsumerState<ProSocialLinksScreen> createState() =>
      _ProSocialLinksScreenState();
}

class _ProSocialLinksScreenState extends ConsumerState<ProSocialLinksScreen> {
  final TextEditingController _instagramController = TextEditingController();
  final TextEditingController _tiktokController = TextEditingController();
  final TextEditingController _snapchatController = TextEditingController();

  String? _loadedSalonId;
  bool _isSaving = false;

  @override
  void dispose() {
    _instagramController.dispose();
    _tiktokController.dispose();
    _snapchatController.dispose();
    super.dispose();
  }

  void _syncControllers(SalonModel? activeSalon) {
    final salonId = activeSalon?.id ?? '';
    if (_loadedSalonId == salonId) return;
    _loadedSalonId = salonId;
    final links = activeSalon?.socialLinks ?? const <String, String>{};
    _instagramController.text = links['instagram'] ?? '';
    _tiktokController.text = links['tiktok'] ?? '';
    _snapchatController.text = links['snapchat'] ?? '';
  }

  Future<void> _saveSocialLinks(String activeSalonId) async {
    final salonId = activeSalonId.trim();
    if (_isSaving || salonId.isEmpty) return;

    FocusScope.of(context).unfocus();
    setState(() => _isSaving = true);

    try {
      final Map<String, String> socialLinks = {};
      final ig = _instagramController.text.trim();
      final tt = _tiktokController.text.trim();
      final sc = _snapchatController.text.trim();

      if (ig.isNotEmpty) socialLinks['instagram'] = ig;
      if (tt.isNotEmpty) socialLinks['tiktok'] = tt;
      if (sc.isNotEmpty) socialLinks['snapchat'] = sc;

      await FirebaseFirestore.instance
          .collection('salons')
          .doc(salonId)
          .update({'socialLinks': socialLinks});

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Réseaux sociaux enregistrés',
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
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erreur lors de la sauvegarde : $e'),
          backgroundColor: Colors.red.shade800,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final userModel = ref.watch(userModelProvider).value;
    final activeSalon = ref.watch(activeSalonProvider);
    _syncControllers(activeSalon);

    final activeSalonId =
        (userModel?.activeSalonId?.trim().isNotEmpty == true)
            ? userModel!.activeSalonId!.trim()
            : (activeSalon?.id.trim() ?? '');

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.black, size: 22),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text(
          'Mes réseaux sociaux',
          style: TextStyle(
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
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Ajoutez vos pseudos pour permettre à vos clients de découvrir vos réalisations directement sur votre page de réservation.',
                  style: TextStyle(
                    fontSize: 14,
                    color: Colors.grey.shade600,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 28),

                _buildSocialField(
                  controller: _instagramController,
                  label: 'Instagram',
                  hint: 'banban.cuts',
                  icon: Icons.camera_alt_outlined,
                ),
                const SizedBox(height: 16),

                _buildSocialField(
                  controller: _tiktokController,
                  label: 'TikTok',
                  hint: 'banban.cuts',
                  icon: Icons.music_note_outlined,
                ),
                const SizedBox(height: 16),

                _buildSocialField(
                  controller: _snapchatController,
                  label: 'Snapchat',
                  hint: 'banban.cuts',
                  icon: Icons.chat_bubble_outline_rounded,
                ),
                const SizedBox(height: 32),

                SizedBox(
                  height: 54,
                  child: ElevatedButton(
                    onPressed: (_isSaving || activeSalonId.isEmpty)
                        ? null
                        : () => _saveSocialLinks(activeSalonId),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.black,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: _isSaving
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2,
                            ),
                          )
                        : const Text(
                            'Enregistrer',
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
        ),
      ),
    );
  }

  Widget _buildSocialField({
    required TextEditingController controller,
    required String label,
    required String hint,
    required IconData icon,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label.toUpperCase(),
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: Colors.grey.shade600,
            letterSpacing: 1.1,
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          cursorColor: Colors.black,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: Colors.black,
          ),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(
              color: Colors.grey.shade400,
              fontSize: 14,
              fontWeight: FontWeight.w400,
            ),
            prefixIcon: Icon(icon, size: 19, color: Colors.black),
            prefixText: '@ ',
            prefixStyle: const TextStyle(
              color: Colors.black,
              fontWeight: FontWeight.w700,
              fontSize: 15,
            ),
            filled: true,
            fillColor: const Color(0xFFF7F7F8),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 16,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: Colors.grey.shade200, width: 1),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: Colors.black, width: 1.4),
            ),
          ),
        ),
      ],
    );
  }
}
