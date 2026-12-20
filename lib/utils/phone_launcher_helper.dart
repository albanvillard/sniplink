import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

/// Helper réutilisable pour normaliser les numéros de téléphone et ouvrir
/// Appel (`tel:`), SMS (`sms:`) et WhatsApp (`https://wa.me/...`) avec fallback presse-papiers.
class PhoneLauncherHelper {
  const PhoneLauncherHelper._();

  /// Normalise un numéro pour WhatsApp (`wa.me/<digits>`):
  /// - Retire espaces, tirets, points, parenthèses et slashs.
  /// - Si commence par `+`, garde uniquement les chiffres après le `+`.
  /// - Si commence par `00`, garde uniquement les chiffres après `00`.
  /// - Si numéro français à 10 chiffres commençant par `0` (ex: `06 12 34 56 78`),
  ///   convertit en `33612345678`.
  static String normalizeForWhatsApp(String rawPhone) {
    final cleaned = rawPhone.trim().replaceAll(RegExp(r'[\s\-\.\(\)\/]'), '');
    if (cleaned.isEmpty) return '';

    if (cleaned.startsWith('+')) {
      return cleaned.substring(1).replaceAll(RegExp(r'\D'), '');
    }
    if (cleaned.startsWith('00')) {
      return cleaned.substring(2).replaceAll(RegExp(r'\D'), '');
    }

    final digits = cleaned.replaceAll(RegExp(r'\D'), '');
    if (digits.length == 10 && digits.startsWith('0')) {
      return '33${digits.substring(1)}';
    }
    return digits;
  }

  /// Normalise un numéro pour `tel:` et `sms:` (conserve un éventuel `+` initial).
  static String normalizeForTelOrSms(String rawPhone) {
    final trimmed = rawPhone.trim();
    if (trimmed.isEmpty) return '';
    final hasPlus = trimmed.startsWith('+');
    final digits = trimmed.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return '';
    return hasPlus ? '+$digits' : digits;
  }

  static void _showSnack(
    BuildContext context,
    String message, {
    bool isWarning = false,
  }) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w600,
          ),
        ),
        backgroundColor: isWarning ? const Color(0xFF374151) : const Color(0xFF111111),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        margin: const EdgeInsets.all(16),
      ),
    );
  }

  static Future<void> copyToClipboard(
    BuildContext context,
    String text, {
    String successMessage = 'Copié dans le presse-papiers.',
  }) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (context.mounted) {
      _showSnack(context, successMessage);
    }
  }

  /// Lance un appel téléphonique (`tel:`). En cas d'échec, copie le numéro dans le presse-papiers.
  static Future<void> launchCall(BuildContext context, String rawPhone) async {
    final normalized = normalizeForTelOrSms(rawPhone);
    if (normalized.isEmpty) return;

    final uri = Uri.parse('tel:$normalized');
    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && context.mounted) {
        await Clipboard.setData(ClipboardData(text: rawPhone.trim()));
        if (context.mounted) {
          _showSnack(
            context,
            'Appel indisponible sur cet appareil · Numéro copié.',
            isWarning: true,
          );
        }
      }
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: rawPhone.trim()));
      if (context.mounted) {
        _showSnack(
          context,
          'Impossible d\'ouvrir l\'application Téléphone · Numéro copié.',
          isWarning: true,
        );
      }
    }
  }

  /// Ouvre l'application SMS (`sms:`) avec un message pré-rempli optionnel.
  /// En cas d'échec, copie le message (ou le numéro) dans le presse-papiers.
  static Future<void> launchSms(
    BuildContext context,
    String rawPhone, {
    String? body,
  }) async {
    final normalized = normalizeForTelOrSms(rawPhone);
    if (normalized.isEmpty) return;

    final encodedBody = (body != null && body.trim().isNotEmpty)
        ? Uri.encodeComponent(body.trim())
        : null;
    final uriString = encodedBody != null
        ? 'sms:$normalized?body=$encodedBody'
        : 'sms:$normalized';
    final uri = Uri.parse(uriString);

    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && context.mounted) {
        final fallback =
            (body != null && body.trim().isNotEmpty) ? body.trim() : rawPhone.trim();
        await Clipboard.setData(ClipboardData(text: fallback));
        if (context.mounted) {
          _showSnack(
            context,
            'SMS indisponible ici · ${body != null && body.trim().isNotEmpty ? 'Message copié' : 'Numéro copié'}.',
            isWarning: true,
          );
        }
      }
    } catch (_) {
      final fallback =
          (body != null && body.trim().isNotEmpty) ? body.trim() : rawPhone.trim();
      await Clipboard.setData(ClipboardData(text: fallback));
      if (context.mounted) {
        _showSnack(
          context,
          'Impossible d\'ouvrir les SMS · ${body != null && body.trim().isNotEmpty ? 'Message copié' : 'Numéro copié'}.',
          isWarning: true,
        );
      }
    }
  }

  /// Ouvre WhatsApp (`https://wa.me/...`) avec un message pré-rempli optionnel.
  /// En cas d'échec, copie le message (ou le numéro) dans le presse-papiers.
  static Future<void> launchWhatsApp(
    BuildContext context,
    String rawPhone, {
    String? message,
  }) async {
    final waNumber = normalizeForWhatsApp(rawPhone);
    if (waNumber.isEmpty) return;

    final encodedMsg = (message != null && message.trim().isNotEmpty)
        ? Uri.encodeComponent(message.trim())
        : null;
    final uriString = encodedMsg != null
        ? 'https://wa.me/$waNumber?text=$encodedMsg'
        : 'https://wa.me/$waNumber';
    final uri = Uri.parse(uriString);

    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && context.mounted) {
        final fallback = (message != null && message.trim().isNotEmpty)
            ? message.trim()
            : rawPhone.trim();
        await Clipboard.setData(ClipboardData(text: fallback));
        if (context.mounted) {
          _showSnack(
            context,
            'Impossible d\'ouvrir WhatsApp · Contenu copié.',
            isWarning: true,
          );
        }
      }
    } catch (_) {
      final fallback = (message != null && message.trim().isNotEmpty)
          ? message.trim()
          : rawPhone.trim();
      await Clipboard.setData(ClipboardData(text: fallback));
      if (context.mounted) {
        _showSnack(
          context,
          'Impossible d\'ouvrir WhatsApp · Contenu copié.',
          isWarning: true,
        );
      }
    }
  }
}
