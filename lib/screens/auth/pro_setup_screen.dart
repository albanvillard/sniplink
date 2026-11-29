import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../models/salon_model.dart';
import '../../repositories/auth_repository.dart';
import '../main_screen.dart';

class ProSetupScreen extends ConsumerStatefulWidget {
  const ProSetupScreen({super.key});

  @override
  ConsumerState<ProSetupScreen> createState() => _ProSetupScreenState();
}

class _ProSetupScreenState extends ConsumerState<ProSetupScreen> {
  final _createFormKey = GlobalKey<FormState>();
  final _joinFormKey = GlobalKey<FormState>();

  final _nameController = TextEditingController();
  final _cityController = TextEditingController();
  final _inviteCodeController = TextEditingController();

  // Mode sélectionné en haut : 'create' ("Créer un espace") ou 'join' ("Rejoindre un salon")
  String _selectedMode = 'create';
  String _selectedType = 'independent'; // 'independent' ou 'salon'
  bool _isSubmitting = false;

  @override
  void dispose() {
    _nameController.dispose();
    _cityController.dispose();
    _inviteCodeController.dispose();
    super.dispose();
  }

  Future<void> _createProSpace() async {
    if (!_createFormKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();

    final currentUser = FirebaseAuth.instance.currentUser ??
        ref.read(authRepositoryProvider).currentUser;
    if (currentUser == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Session expirée. Veuillez vous reconnecter.'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    setState(() => _isSubmitting = true);

    try {
      final uid = currentUser.uid;
      final firestore = FirebaseFirestore.instance;
      final salonDocRef = firestore.collection('salons').doc();
      final newSalonId = salonDocRef.id;
      final inviteCode =
          _selectedType == 'salon' ? SalonModel.generateInviteCode() : null;
      final name = _nameController.text.trim();
      final city = _cityController.text.trim();

      final newSalon = SalonModel(
        id: newSalonId,
        name: name,
        city: city,
        type: _selectedType,
        ownerId: uid,
        staffIds: [uid],
        inviteCode: inviteCode,
      );

      // 1. Création du document dans la collection 'salons'
      await salonDocRef.set(newSalon.toMap());

      // 2. Sauvegarde sécurisée du document utilisateur dans 'users' avec SetOptions(merge: true)
      final existingUser = ref.read(userModelProvider).value;
      final updateMap = <String, dynamic>{
        'id': uid,
        'email': currentUser.email ?? '',
        'role': 'pro',
        'salonIds': FieldValue.arrayUnion([newSalonId]),
        'activeSalonId': newSalonId,
        'city': city,
        'isProfileComplete': true,
      };
      if (existingUser == null || existingUser.displayName.trim().isEmpty) {
        updateMap['displayName'] = name;
      }

      await firestore
          .collection('users')
          .doc(uid)
          .set(updateMap, SetOptions(merge: true));

      // 3. Rafraîchissement du provider utilisateur avant la redirection
      ref.invalidate(userModelProvider);
      try {
        await ref.read(userModelProvider.future);
      } catch (_) {}

      if (mounted) {
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).popUntil((route) => route.isFirst);
        } else {
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(
              builder: (_) => const MainScreen(isProView: true),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSubmitting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Erreur lors de la création de l\'espace : $e'),
            backgroundColor: Colors.redAccent,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _joinSalonByCode() async {
    if (!_joinFormKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();

    final currentUser = FirebaseAuth.instance.currentUser ??
        ref.read(authRepositoryProvider).currentUser;
    if (currentUser == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Session expirée. Veuillez vous reconnecter.'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    final enteredCode = _inviteCodeController.text.trim().toUpperCase();
    setState(() => _isSubmitting = true);

    try {
      final uid = currentUser.uid;
      final firestore = FirebaseFirestore.instance;

      // Recherche dans Firestore (salons) où inviteCode == codeSaisi ET type == 'salon'
      final querySnapshot = await firestore
          .collection('salons')
          .where('inviteCode', isEqualTo: enteredCode)
          .where('type', isEqualTo: 'salon')
          .limit(1)
          .get();

      if (querySnapshot.docs.isEmpty) {
        if (mounted) {
          setState(() => _isSubmitting = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Code d\'invitation invalide'),
              backgroundColor: Colors.redAccent,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        return;
      }

      final salonDoc = querySnapshot.docs.first;
      final salonId = salonDoc.id;

      // 1. Ajoute l'UID de l'utilisateur dans staffIds du salon
      await firestore.collection('salons').doc(salonId).update({
        'staffIds': FieldValue.arrayUnion([uid]),
      });

      // 2. Ajoute l'ID du salon dans salonIds de l'utilisateur et définit activeSalonId
      await firestore.collection('users').doc(uid).set(
        {
          'id': uid,
          'email': currentUser.email ?? '',
          'role': 'pro',
          'salonIds': FieldValue.arrayUnion([salonId]),
          'activeSalonId': salonId,
          'isProfileComplete': true,
        },
        SetOptions(merge: true),
      );

      // 3. Rafraîchissement du provider utilisateur avant la redirection
      ref.invalidate(userModelProvider);
      try {
        await ref.read(userModelProvider.future);
      } catch (_) {}

      if (mounted) {
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).popUntil((route) => route.isFirst);
        } else {
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(
              builder: (_) => const MainScreen(isProView: true),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSubmitting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Erreur lors de la connexion au salon : $e'),
            backgroundColor: Colors.redAccent,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isCreateMode = _selectedMode == 'create';

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        iconTheme: const IconThemeData(color: Colors.black),
        title: const Text(
          'ESPACE PRO',
          style: TextStyle(
            color: Colors.black,
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 2.5,
          ),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    isCreateMode
                        ? 'Configurer votre espace'
                        : 'Rejoindre un salon',
                    style: const TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                      color: Colors.black,
                      letterSpacing: -0.8,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    isCreateMode
                        ? 'Renseignez les informations de votre activité pour commencer à recevoir des réservations.'
                        : 'Saisissez le code d\'invitation à 6 caractères fourni par le responsable du salon.',
                    style: TextStyle(
                      fontSize: 15,
                      color: Colors.grey.shade600,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 28),

                  // SÉLECTEUR EN HAUT (2 ONGLETS / BOUTONS) : "Créer un espace" vs "Rejoindre un salon"
                  Row(
                    children: [
                      Expanded(
                        child: _buildModeTabButton(
                          mode: 'create',
                          label: 'Créer un espace',
                          icon: Icons.add_business_outlined,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _buildModeTabButton(
                          mode: 'join',
                          label: 'Rejoindre un salon',
                          icon: Icons.vpn_key_outlined,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 32),

                  if (isCreateMode)
                    Form(
                      key: _createFormKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Sélecteur de type : "Indépendant" ou "Salon"
                          const Text(
                            'Structure',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: Colors.black,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: _buildTypeCard(
                                  value: 'independent',
                                  label: 'Indépendant',
                                  icon: Icons.person_outline,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _buildTypeCard(
                                  value: 'salon',
                                  label: 'Salon',
                                  icon: Icons.storefront_outlined,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 28),

                          // Nom de l'activité ou du salon
                          const Text(
                            'Nom de l\'activité ou du salon',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: Colors.black,
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextFormField(
                            controller: _nameController,
                            cursorColor: Colors.black,
                            decoration: _inputDecoration('Ex: BanbanBarber'),
                            validator: (value) =>
                                (value == null || value.trim().isEmpty)
                                    ? 'Veuillez renseigner un nom'
                                    : null,
                          ),
                          const SizedBox(height: 20),

                          // Ville / Quartier
                          const Text(
                            'Ville / Quartier',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: Colors.black,
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextFormField(
                            controller: _cityController,
                            cursorColor: Colors.black,
                            decoration: _inputDecoration('Ex: Dijon Centre'),
                            validator: (value) =>
                                (value == null || value.trim().isEmpty)
                                    ? 'Veuillez renseigner une ville ou un quartier'
                                    : null,
                          ),
                          const SizedBox(height: 36),

                          // Bouton "Créer mon espace"
                          SizedBox(
                            height: 56,
                            child: ElevatedButton(
                              onPressed:
                                  _isSubmitting ? null : _createProSpace,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.black,
                                foregroundColor: Colors.white,
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: _isSubmitting
                                  ? const SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(
                                        color: Colors.white,
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Text(
                                      'Créer mon espace',
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: -0.2,
                                      ),
                                    ),
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    Form(
                      key: _joinFormKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text(
                            'Code d\'invitation',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: Colors.black,
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextFormField(
                            controller: _inviteCodeController,
                            cursorColor: Colors.black,
                            textCapitalization: TextCapitalization.characters,
                            maxLength: 6,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 4.0,
                              color: Colors.black,
                            ),
                            decoration: _inputDecoration('Ex: SNIP42').copyWith(
                              counterText: '',
                            ),
                            validator: (value) {
                              final cleaned = value?.trim() ?? '';
                              if (cleaned.isEmpty) {
                                return 'Veuillez saisir un code d\'invitation';
                              }
                              if (cleaned.length != 6) {
                                return 'Le code doit contenir 6 caractères';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 32),

                          // Bouton noir "Rejoindre"
                          SizedBox(
                            height: 56,
                            child: ElevatedButton(
                              onPressed:
                                  _isSubmitting ? null : _joinSalonByCode,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.black,
                                foregroundColor: Colors.white,
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: _isSubmitting
                                  ? const SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(
                                        color: Colors.white,
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Text(
                                      'Rejoindre',
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: -0.2,
                                      ),
                                    ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildModeTabButton({
    required String mode,
    required String label,
    required IconData icon,
  }) {
    final isSelected = _selectedMode == mode;
    return GestureDetector(
      onTap: () => setState(() => _selectedMode = mode),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
        decoration: BoxDecoration(
          color: isSelected ? Colors.black : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? Colors.black : Colors.grey.shade300,
            width: 1.2,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 17,
              color: isSelected ? Colors.white : Colors.black,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: isSelected ? Colors.white : Colors.black,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTypeCard({
    required String value,
    required String label,
    required IconData icon,
  }) {
    final isSelected = _selectedType == value;
    return GestureDetector(
      onTap: () => setState(() => _selectedType = value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
        decoration: BoxDecoration(
          color: isSelected ? Colors.black : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? Colors.black : Colors.grey.shade300,
            width: 1.2,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 18,
              color: isSelected ? Colors.white : Colors.black,
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: isSelected ? Colors.white : Colors.black,
              ),
            ),
          ],
        ),
      ),
    );
  }

  InputDecoration _inputDecoration(String hintText) {
    return InputDecoration(
      hintText: hintText,
      hintStyle: TextStyle(
        color: Colors.grey.shade400,
        fontSize: 14,
        letterSpacing: 0,
        fontWeight: FontWeight.w400,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      filled: true,
      fillColor: Colors.white,
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: Colors.grey.shade300, width: 1),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Colors.black, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Colors.redAccent),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Colors.redAccent, width: 1.5),
      ),
    );
  }
}
