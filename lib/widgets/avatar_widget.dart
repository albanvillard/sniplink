import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Widget réutilisable qui affiche une photo encodée en Base64 (`Image.memory(base64Decode(photoBase64), fit: BoxFit.cover)`)
/// si elle est présente et valide, ou l'initiale sur fond gris clair en fallback.
class AvatarWidget extends StatelessWidget {
  final String? photoBase64;
  final String? fallbackImageUrl;
  final String initial;
  final double size;
  final bool isCircle;
  final double borderRadius;
  final Color backgroundColor;
  final Color textColor;

  const AvatarWidget({
    super.key,
    this.photoBase64,
    this.fallbackImageUrl,
    this.initial = 'S',
    this.size = 48,
    this.isCircle = false,
    this.borderRadius = 12,
    this.backgroundColor = const Color(0xFFF7F7F8),
    this.textColor = Colors.black,
  });

  Uint8List? _decodeBase64Safely(String? rawBase64) {
    if (rawBase64 == null || rawBase64.trim().isEmpty) return null;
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
    final decodedBytes = _decodeBase64Safely(photoBase64);
    final displayInitial =
        initial.trim().isNotEmpty ? initial.trim()[0].toUpperCase() : 'S';

    Widget content;
    if (decodedBytes != null) {
      content = Image.memory(
        decodedBytes,
        width: size,
        height: size,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => _buildInitialFallback(displayInitial),
      );
    } else if (fallbackImageUrl != null &&
        fallbackImageUrl!.trim().isNotEmpty) {
      content = Image.network(
        fallbackImageUrl!.trim(),
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _buildInitialFallback(displayInitial),
      );
    } else {
      content = _buildInitialFallback(displayInitial);
    }

    if (isCircle) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: backgroundColor,
          shape: BoxShape.circle,
          border: Border.all(
            color: Colors.grey.shade200,
            width: 1.0,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: content,
      );
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: Colors.grey.shade200,
          width: 0.8,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: content,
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

    final handle = cleaned.startsWith('@') ? cleaned.substring(1).trim() : cleaned;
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
        final handleDisplay = item.value.startsWith('@')
            ? item.value
            : '@${item.value}';

        return InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => _openSocialLink(item.key, item.value),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFFF7F7F8),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: Colors.grey.shade300,
                width: 0.9,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  item.icon,
                  size: 14,
                  color: Colors.black,
                ),
                const SizedBox(width: 6),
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
