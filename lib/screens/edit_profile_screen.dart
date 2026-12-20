import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../repositories/auth_repository.dart';

class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key});

  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _nameController;
  late final TextEditingController _phoneController;
  late final TextEditingController _descriptionController;

  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    final userModel = ref.read(userModelProvider).value;
    final firebaseUser = FirebaseAuth.instance.currentUser;

    // Nom actuel
    final currentName = (userModel?.displayName.trim().isNotEmpty == true)
        ? userModel!.displayName.trim()
        : (userModel?.firstName != null && userModel!.firstName!.trim().isNotEmpty)
            ? '${userModel.firstName} ${userModel.lastName ?? ''}'.trim()
            : (firebaseUser?.displayName?.trim().isNotEmpty == true)
                ? firebaseUser!.displayName!.trim()
                : '';

    // Téléphone actuel
    final currentPhone = userModel?.phoneNumber ??
        firebaseUser?.phoneNumber ??
        '';

    // Description actuelle
    final currentDescription = userModel?.description ??
        userModel?.specialty ??
        '';

    _nameController = TextEditingController(text: currentName);
    _phoneController = TextEditingController(text: currentPhone);
    _descriptionController = TextEditingController(text: currentDescription);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _saveProfile() async {
    if (!_formKey.currentState!.validate()) return;

    final userModel = ref.read(userModelProvider).value;
    final firebaseUser = FirebaseAuth.instance.currentUser;
    final userId = userModel?.id ?? firebaseUser?.uid;

    if (userId == null || userId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Erreur : Utilisateur introuvable'),
          behavior: SnackBarBehavior.floating,
          backgroundColor: Colors.red.shade700,
        ),
      );
      return;
    }

    setState(() => _isLoading = true);

    final name = _nameController.text.trim();
    final phone = _phoneController.text.trim();
    final description = _descriptionController.text.trim();

    if (name.isEmpty) {
      setState(() => _isLoading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Le nom ne peut pas être vide.'),
          behavior: SnackBarBehavior.floating,
          backgroundColor: Colors.red.shade700,
        ),
      );
      return;
    }

    try {
      // 1. Mise à jour dans Firestore
      await FirebaseFirestore.instance.collection('users').doc(userId).update({
        'displayName': name,
        'phoneNumber': phone,
        'phone': phone,
        'description': description,
      });

      final activeSalonId = userModel?.activeSalonId?.trim() ?? '';
      if (userModel?.isPro == true && activeSalonId.isNotEmpty) {
        try {
          final salonDoc = await FirebaseFirestore.instance
              .collection('salons')
              .doc(activeSalonId)
              .get();
          if (salonDoc.exists && salonDoc.data()?['ownerId'] == userId) {
            await FirebaseFirestore.instance
                .collection('salons')
                .doc(activeSalonId)
                .update({'name': name});
          }
        } catch (_) {}
      }

      // 2. Mise à jour dans Firebase Auth (si connecté)
      try {
        await firebaseUser?.updateDisplayName(name);
      } catch (_) {
        // Ignorer si échec local sur Firebase Auth
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Profil mis à jour avec succès'),
            behavior: SnackBarBehavior.floating,
            backgroundColor: Colors.black87,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
            duration: const Duration(seconds: 2),
          ),
        );
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Erreur lors de la mise à jour : $e'),
            behavior: SnackBarBehavior.floating,
            backgroundColor: Colors.red.shade700,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final userModel = ref.watch(userModelProvider).value;
    final isPro = userModel?.isPro == true;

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
          'Modifier mon profil',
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
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Champ 1 : Nom complet (ou Nom du salon côté Pro)
                  _buildLabel(isPro ? 'NOM COMPLET / NOM DU SALON' : 'NOM COMPLET'),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _nameController,
                    textCapitalization: TextCapitalization.words,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: Colors.black,
                    ),
                    decoration: _inputDecoration(
                      hintText: isPro
                          ? 'Ex: Studio Barber, Thomas Dupont'
                          : 'Ex: Thomas Dupont',
                      prefixIcon: Icons.person_outline,
                    ),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Veuillez saisir votre nom';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 24),

                  // Champ 2 : Numéro de téléphone (optionnel)
                  _buildLabel('TÉLÉPHONE (OPTIONNEL)'),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _phoneController,
                    keyboardType: TextInputType.phone,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: Colors.black,
                    ),
                    decoration: _inputDecoration(
                      hintText: 'Ex: 06 12 34 56 78',
                      prefixIcon: Icons.phone_outlined,
                    ),
                  ),
                  if (isPro) ...[
                    const SizedBox(height: 24),

                    // Champ 3 : Description (Pro uniquement)
                    _buildLabel('DESCRIPTION / SPÉCIALITÉ'),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: _descriptionController,
                      maxLines: 4,
                      textCapitalization: TextCapitalization.sentences,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: Colors.black,
                        height: 1.4,
                      ),
                      decoration: _inputDecoration(
                        hintText:
                            'Ex: Spécialiste du dégradé à blanc, taille de barbe au coupe-chou et soins capillaires.',
                        prefixIcon: Icons.edit_note_outlined,
                      ),
                    ),
                  ],
                  const SizedBox(height: 40),

                  // Bouton Sauvegarder
                  ElevatedButton(
                    onPressed: _isLoading ? null : _saveProfile,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.black,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: Colors.black54,
                      minimumSize: const Size(double.infinity, 52),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      elevation: 0,
                    ),
                    child: _isLoading
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Text(
                            'Sauvegarder les modifications',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                  ),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLabel(String text) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        color: Colors.grey.shade600,
        letterSpacing: 1.1,
      ),
    );
  }

  InputDecoration _inputDecoration({
    required String hintText,
    IconData? prefixIcon,
  }) {
    return InputDecoration(
      hintText: hintText,
      hintStyle: TextStyle(
        fontSize: 14,
        color: Colors.grey.shade400,
        fontWeight: FontWeight.w400,
      ),
      prefixIcon: prefixIcon != null
          ? Icon(prefixIcon, color: Colors.grey.shade600, size: 20)
          : null,
      filled: true,
      fillColor: const Color(0xFFF7F7F8),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: Colors.grey.shade200),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: Colors.grey.shade200),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Colors.black, width: 1.5),
      ),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 16,
        vertical: 14,
      ),
    );
  }
}

