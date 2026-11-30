import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;

class CloudinaryService {
  static const String cloudName = 'q6oj6csj';
  static const String uploadPreset = 'sniplink_portfolio';

  /// Envoie une image ou une vidéo vers Cloudinary en Unsigned Upload via HTTP MultipartRequest.
  /// Retourne `secure_url` en cas de succès, ou `null` en cas d'erreur.
  static Future<String?> uploadMedia(
    Uint8List bytes,
    String filename, {
    bool isVideo = false,
  }) async {
    try {
      final resourceType = isVideo ? 'video' : 'image';
      final uri = Uri.parse(
        'https://api.cloudinary.com/v1_1/$cloudName/$resourceType/upload',
      );

      final request = http.MultipartRequest('POST', uri);
      request.fields['upload_preset'] = uploadPreset;
      request.files.add(
        http.MultipartFile.fromBytes(
          'file',
          bytes,
          filename: filename.trim().isNotEmpty
              ? filename.trim()
              : (isVideo ? 'video.mp4' : 'photo.jpg'),
        ),
      );

      final streamedResponse = await request.send();
      final responseBody = await streamedResponse.stream.bytesToString();

      if (streamedResponse.statusCode >= 200 &&
          streamedResponse.statusCode < 300) {
        final decoded = jsonDecode(responseBody);
        if (decoded is Map<String, dynamic>) {
          final secureUrl = decoded['secure_url']?.toString().trim();
          if (secureUrl != null && secureUrl.isNotEmpty) {
            return secureUrl;
          }
        }
      }
      return null;
    } catch (_) {
      return null;
    }
  }
}
