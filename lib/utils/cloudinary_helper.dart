/// Helper centralisé pour alléger et optimiser automatiquement les URLs Cloudinary
/// en injectant les transformations adaptées juste après `/image/upload/` (ou `/video/upload/`).
class CloudinaryHelper {
  const CloudinaryHelper._();

  static const String _imageMarker = '/image/upload/';
  static const String _videoMarker = '/video/upload/';

  /// Injecte [transformation] après `/image/upload/` (ou `/video/upload/`) si absente.
  static String transform(
    String rawUrl, {
    required String transformation,
  }) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return trimmed;

    if (trimmed.contains(_imageMarker)) {
      final afterMarker = trimmed.split(_imageMarker).last;
      if (afterMarker.startsWith('f_auto,q_auto')) {
        return trimmed;
      }
      return trimmed.replaceFirst(
        _imageMarker,
        '$_imageMarker$transformation/',
      );
    }

    if (trimmed.contains(_videoMarker)) {
      final afterMarker = trimmed.split(_videoMarker).last;
      if (afterMarker.startsWith('f_auto,q_auto')) {
        return trimmed;
      }
      return trimmed.replaceFirst(
        _videoMarker,
        '$_videoMarker$transformation/',
      );
    }

    return trimmed;
  }

  /// Avatars ronds sur l'accueil et les listes : `f_auto,q_auto,w_160,h_160,c_fill`
  static String avatarUrl(String rawUrl) {
    return transform(
      rawUrl,
      transformation: 'f_auto,q_auto,w_160,h_160,c_fill',
    );
  }

  /// Miniatures de la grille Portfolio : `f_auto,q_auto,w_500`
  static String portfolioThumbUrl(String rawUrl) {
    return transform(
      rawUrl,
      transformation: 'f_auto,q_auto,w_500',
    );
  }

  /// Bandeau de couverture fiche détail salon : `f_auto,q_auto,w_1000`
  static String salonCoverUrl(String rawUrl) {
    return transform(
      rawUrl,
      transformation: 'f_auto,q_auto,w_1000',
    );
  }
}
