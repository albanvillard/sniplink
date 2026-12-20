import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../repositories/auth_repository.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _formKey = GlobalKey<FormState>();
  
  // Champs Client
  final _firstNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  final _phoneController = TextEditingController();
  
  // Champs Coiffeur
  final _displayNameController = TextEditingController();
  final _specialtyController = TextEditingController();
  final _cityController = TextEditingController();

  bool _isLoading = false;

  @override
  void dispose() {
    _firstNameController.dispose();
    _lastNameController.dispose();
    _phoneController.dispose();
    _displayNameController.dispose();
    _specialtyController.dispose();
    _cityController.dispose();
    super.dispose();
  }

  Future<void> _submit(String role, String uid) async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);

    try {
      final Map<String, dynamic> data = {};
      
      if (role == 'client') {
        data['firstName'] = _firstNameController.text.trim();
        data['lastName'] = _lastNameController.text.trim();
        // On combine prénom et nom pour le displayName
        data['displayName'] =
            '${_firstNameController.text.trim()} ${_lastNameController.text.trim()}';
        final phone = _phoneController.text.trim();
        data['phone'] = phone;
        data['phoneNumber'] = phone;
      } else {
        data['displayName'] = _displayNameController.text.trim();
        data['specialty'] = _specialtyController.text.trim();
        data['city'] = _cityController.text.trim();
      }

      await ref.read(authRepositoryProvider).completeProfile(uid: uid, data: data);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erreur: $e')));
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final userModelAsync = ref.watch(userModelProvider);
    
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: userModelAsync.when(
          loading: () => const Center(child: CircularProgressIndicator(color: Colors.black)),
          error: (e, _) => Center(child: Text('Erreur: $e')),
          data: (userModel) {
            if (userModel == null) return const SizedBox();

            final isClient = userModel.role == 'client';

            return Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(32.0),
                child: Form(
                  key: _formKey,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Bienvenue !',
                        style: TextStyle(
                          fontSize: 32,
                          fontWeight: FontWeight.w800,
                          color: Colors.black,
                          letterSpacing: -1,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Faisons connaissance avant de commencer.',
                        style: TextStyle(
                          fontSize: 16,
                          color: Colors.grey.shade600,
                        ),
                      ),
                      const SizedBox(height: 48),
                      
                      if (isClient) ...[
                        TextFormField(
                          controller: _firstNameController,
                          cursorColor: Colors.black,
                          decoration: _inputDecoration('Prénom'),
                          validator: (value) => (value == null || value.trim().isEmpty) ? 'Requis' : null,
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _lastNameController,
                          cursorColor: Colors.black,
                          decoration: _inputDecoration('Nom'),
                          validator: (value) => (value == null || value.trim().isEmpty) ? 'Requis' : null,
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _phoneController,
                          cursorColor: Colors.black,
                          keyboardType: TextInputType.phone,
                          decoration: _inputDecoration('Numéro de téléphone'),
                          validator: (value) => (value == null || value.trim().isEmpty) ? 'Requis' : null,
                        ),
                      ] else ...[
                        TextFormField(
                          controller: _displayNameController,
                          cursorColor: Colors.black,
                          decoration: _inputDecoration('Nom d\'affichage (ou Salon)'),
                          validator: (value) => (value == null || value.trim().isEmpty) ? 'Requis' : null,
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _specialtyController,
                          cursorColor: Colors.black,
                          decoration: _inputDecoration('Spécialité (ex: Barber, Coloriste...)'),
                          validator: (value) => (value == null || value.trim().isEmpty) ? 'Requis' : null,
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _cityController,
                          cursorColor: Colors.black,
                          decoration: _inputDecoration('Ville d\'exercice'),
                          validator: (value) => (value == null || value.trim().isEmpty) ? 'Requis' : null,
                        ),
                      ],

                      const SizedBox(height: 48),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.black,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(double.infinity, 56),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          elevation: 0,
                        ),
                        onPressed: _isLoading ? null : () => _submit(userModel.role, userModel.id),
                        child: _isLoading
                            ? const SizedBox(
                                height: 24,
                                width: 24,
                                child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                              )
                            : const Text(
                                'Commencer l\'expérience',
                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  InputDecoration _inputDecoration(String label) {
    return InputDecoration(
      labelText: label,
      labelStyle: TextStyle(color: Colors.grey.shade500),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      filled: true,
      fillColor: Colors.grey.shade50,
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: Colors.grey.shade200),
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
