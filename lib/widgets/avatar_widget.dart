import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Widget réutilisable qui affiche un avatar strictement ROND (`BoxShape.circle` / `ClipOval`) :
/// - Si `photoBase64` (ou `fallbackImageUrl`) est présent et valide : image en `BoxFit.cover` avec fine bordure grise (`Colors.grey.shade200`).
/// - Sinon : cercle gris très clair (`Colors.grey.shade100`) avec l'initiale centrée en noir gras.
class AvatarWidget extends StatelessWidget {
  final String? photoBase64;
  final String? fallbackImageUrl;
  final String initial;
  final double size;
  final bool isCircle;
  final double borderRadius;
  final Color? backgroundColor;
  final Color textColor;

  const AvatarWidget({
    super.key,
    this.photoBase64,
    this.fallbackImageUrl,
    this.initial = 'S',
    this.size = 56,
    this.isCircle = true,
    this.borderRadius = 28,
    this.backgroundColor,
    this.textColor = Colors.black,
  });

  static bool isHttpUrl(String? value) {
    if (value == null) return false;
    final trimmed = value.trim();
    return trimmed.startsWith('http://') || trimmed.startsWith('https://');
  }

  /// Si l'URL est une URL Cloudinary (`/image/upload/`), injecte `f_auto,q_auto,w_$width` après `/upload/`
  /// pour garantir une image nette et rapide à charger.
  static String optimizeCloudinaryUrl(String rawUrl, {int width = 1200}) {
    final trimmed = rawUrl.trim();
    const marker = '/image/upload/';
    if (trimmed.contains(marker) && !trimmed.contains('f_auto,q_auto')) {
      return trimmed.replaceFirst(
        marker,
        '/image/upload/f_auto,q_auto,w_$width/',
      );
    }
    return trimmed;
  }

  static Uint8List? decodeBase64Safely(String? rawBase64) {
    if (rawBase64 == null || rawBase64.trim().isEmpty) return null;
    if (isHttpUrl(rawBase64)) return null;
    try {
      String cleaned = rawBase64.trim();
      if (cleaned.contains(',')) {
        cleaned = cleaned.split(',').last.trim();
      }
      final bytes = base64Decode(cleaned);
      if (bytes.isEmpty) return null;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final displayInitial =
        initial.trim().isNotEmpty ? initial.trim()[0].toUpperCase() : 'S';
    final effectiveBgColor = backgroundColor ?? Colors.grey.shade100;

    final String? networkUrl = isHttpUrl(photoBase64)
        ? optimizeCloudinaryUrl(photoBase64!, width: 400)
        : (isHttpUrl(fallbackImageUrl)
            ? optimizeCloudinaryUrl(fallbackImageUrl!, width: 400)
            : null);
    final decodedBytes =
        networkUrl == null ? decodeBase64Safely(photoBase64) : null;

    Widget content;
    if (networkUrl != null) {
      content = Image.network(
        networkUrl,
        width: size,
        height: size,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.high,
        errorBuilder: (_, _, _) => _buildInitialFallback(displayInitial),
      );
    } else if (decodedBytes != null) {
      content = Image.memory(
        decodedBytes,
        width: size,
        height: size,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.high,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => _buildInitialFallback(displayInitial),
      );
    } else {
      content = _buildInitialFallback(displayInitial);
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: effectiveBgColor,
        shape: BoxShape.circle,
        border: Border.all(
          color: Colors.grey.shade200,
          width: 1.0,
        ),
      ),
      child: ClipOval(
        child: content,
      ),
    );
  }

  Widget _buildInitialFallback(String displayInitial) {
    return Center(
      child: Text(
        displayInitial,
        style: TextStyle(
          fontSize: size * 0.38,
          fontWeight: FontWeight.w800,
          color: textColor,
          letterSpacing: -0.3,
        ),
      ),
    );
  }
}

/// Affiche des petites puces minimalistes cliquables pour les réseaux sociaux d'un salon
/// (Instagram, TikTok, Snapchat) et construit automatiquement l'URL à partir du pseudo.
class SalonSocialChips extends StatelessWidget {
  final Map<String, String> socialLinks;

  const SalonSocialChips({
    super.key,
    required this.socialLinks,
  });

  static Uri? buildSocialUri(String platform, String rawValue) {
    final cleaned = rawValue.trim();
    if (cleaned.isEmpty) return null;

    if (cleaned.startsWith('http://') || cleaned.startsWith('https://')) {
      return Uri.tryParse(cleaned);
    }

    final handle =
        cleaned.startsWith('@') ? cleaned.substring(1).trim() : cleaned;
    if (handle.isEmpty) return null;

    switch (platform.toLowerCase().trim()) {
      case 'instagram':
        return Uri.parse('https://instagram.com/$handle');
      case 'tiktok':
        return Uri.parse('https://www.tiktok.com/@$handle');
      case 'snapchat':
        return Uri.parse('https://www.snapchat.com/add/$handle');
      default:
        return Uri.tryParse('https://$handle');
    }
  }

  Future<void> _openSocialLink(String platform, String rawValue) async {
    final uri = buildSocialUri(platform, rawValue);
    if (uri == null) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final entries = <({String key, String label, IconData icon, String value})>[];

    final ig = socialLinks['instagram']?.trim() ?? '';
    if (ig.isNotEmpty) {
      entries.add((
        key: 'instagram',
        label: 'Instagram',
        icon: Icons.camera_alt_outlined,
        value: ig,
      ));
    }

    final tt = socialLinks['tiktok']?.trim() ?? '';
    if (tt.isNotEmpty) {
      entries.add((
        key: 'tiktok',
        label: 'TikTok',
        icon: Icons.music_note_outlined,
        value: tt,
      ));
    }

    final sc = socialLinks['snapchat']?.trim() ?? '';
    if (sc.isNotEmpty) {
      entries.add((
        key: 'snapchat',
        label: 'Snapchat',
        icon: Icons.chat_bubble_outline_rounded,
        value: sc,
      ));
    }

    if (entries.isEmpty) {
      return const SizedBox.shrink();
    }

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: entries.map((item) {
        final handleDisplay =
            item.value.startsWith('@') ? item.value : '@${item.value}';

        return InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => _openSocialLink(item.key, item.value),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: const Color(0xFFF4F4F6),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: Colors.grey.shade300,
                width: 0.8,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  item.icon,
                  size: 13,
                  color: Colors.black,
                ),
                const SizedBox(width: 5),
                Text(
                  '${item.label} · $handleDisplay',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Colors.black,
                    letterSpacing: -0.1,
                  ),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }
}
