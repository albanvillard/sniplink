import 'dart:async';
import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../repositories/realisation_repository.dart';

// On utilise AsyncNotifier de Riverpod 2 pour gérer nativement 
// les états de chargement (isLoading), d'erreur (hasError) et de succès (hasValue)
class UploadRealisationNotifier extends AsyncNotifier<void> {
  late RealisationRepository _repository;

  @override
  FutureOr<void> build() {
    _repository = ref.watch(realisationRepositoryProvider);
  }

  Future<void> upload({
    required Uint8List imageBytes,
    required String price,
    required String coiffeurId,
    required String coiffeurName,
  }) async {
    // On passe l'état en "loading"
    state = const AsyncValue.loading();
    
    // AsyncValue.guard exécute la fonction et met à jour l'état automatiquement
    // en .data (succès) ou en .error (erreur)
    state = await AsyncValue.guard(() async {
      await _repository.uploadRealisation(
        imageBytes: imageBytes,
        price: price,
        coiffeurId: coiffeurId,
        coiffeurName: coiffeurName,
      );
    });
  }
}

final uploadProvider = AsyncNotifierProvider<UploadRealisationNotifier, void>(() {
  return UploadRealisationNotifier();
});
