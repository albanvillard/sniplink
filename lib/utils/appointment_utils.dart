import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../models/appointment_model.dart';
import '../models/prestation_model.dart';

/// Palette minimaliste de 8 couleurs sobres (style Apple Calendar / Planity Pro).
class ServiceColorPalette {
  const ServiceColorPalette._();

  static const List<({String name, String hex, Color color})> entries = [
    (name: 'Ardoise', hex: '#475569', color: Color(0xFF475569)),
    (name: 'Bleu', hex: '#2563EB', color: Color(0xFF2563EB)),
    (name: 'Émeraude', hex: '#059669', color: Color(0xFF059669)),
    (name: 'Ambre', hex: '#D97706', color: Color(0xFFD97706)),
    (name: 'Terracotta', hex: '#EA580C', color: Color(0xFFEA580C)),
    (name: 'Prune', hex: '#7C3AED', color: Color(0xFF7C3AED)),
    (name: 'Rose', hex: '#DB2777', color: Color(0xFFDB2777)),
    (name: 'Sarcelle', hex: '#0D9488', color: Color(0xFF0D9488)),
  ];

  static const String defaultHex = '#475569';

  static Color? parseHex(String? rawHex) {
    if (rawHex == null) return null;
    final cleaned = rawHex.trim().replaceFirst('#', '');
    if (cleaned.length != 6 && cleaned.length != 8) return null;
    final value = int.tryParse(
      cleaned.length == 6 ? 'FF$cleaned' : cleaned,
      radix: 16,
    );
    if (value == null) return null;
    return Color(value);
  }

  /// Dérive de manière déterministe une couleur de la palette à partir du nom normalisé.
  static Color deterministicFromName(String? serviceName) {
    final normalized = (serviceName ?? '').toLowerCase().trim();
    if (normalized.isEmpty) return entries.first.color;
    final index = normalized.hashCode.abs() % entries.length;
    return entries[index].color;
  }

  /// Résout la couleur d'un RDV :
  /// 1) couleur explicite si présente,
  /// 2) `color` de la prestation trouvée par `serviceId`,
  /// 3) `color` de la prestation trouvée par `serviceName` normalisé,
  /// 4) couleur déterministe stable dérivée de `serviceName`.
  static Color resolveForAppointment({
    String? serviceId,
    String? serviceName,
    String? explicitHex,
    Map<String, PrestationModel>? servicesById,
    Map<String, PrestationModel>? servicesByName,
  }) {
    final explicitColor = parseHex(explicitHex);
    if (explicitColor != null) return explicitColor;

    final cleanId = serviceId?.trim() ?? '';
    if (cleanId.isNotEmpty && servicesById != null) {
      final matched = servicesById[cleanId];
      final matchedColor = parseHex(matched?.color);
      if (matchedColor != null) return matchedColor;
    }

    final normalizedName = (serviceName ?? '').toLowerCase().trim();
    if (normalizedName.isNotEmpty && servicesByName != null) {
      final matched = servicesByName[normalizedName];
      final matchedColor = parseHex(matched?.color);
      if (matchedColor != null) return matchedColor;
    }

    return deterministicFromName(serviceName);
  }
}

/// Parse une valeur de durée brute (int `60`, num `45.0`, ou texte `"1h"`, `"1h30"`, `"45 min"`).
int parseDurationMinutesValue(dynamic raw, {int fallback = 30}) {
  if (raw == null) return fallback;
  if (raw is num) {
    final val = raw.toInt();
    return val > 0 ? val : fallback;
  }
  final str = raw.toString().toLowerCase().trim();
  if (str.isEmpty) return fallback;

  // Format "1h", "1h30", "2 h 15"
  final hourMinMatch = RegExp(r'^(\d+)\s*h\s*(\d*)$').firstMatch(str);
  if (hourMinMatch != null) {
    final hours = int.tryParse(hourMinMatch.group(1) ?? '') ?? 0;
    final minsStr = hourMinMatch.group(2) ?? '';
    final mins = minsStr.isNotEmpty ? (int.tryParse(minsStr) ?? 0) : 0;
    final total = hours * 60 + mins;
    return total > 0 ? total : fallback;
  }

  // Format "45 min", "60", "90m"
  final digitsMatch = RegExp(r'(\d+)').firstMatch(str);
  if (digitsMatch != null) {
    final parsed = int.tryParse(digitsMatch.group(1) ?? '');
    if (parsed != null && parsed > 0) return parsed;
  }

  return fallback;
}

/// Source de vérité unique pour la durée en minutes d'un RDV, d'une prestation ou d'une Map Firestore.
/// Lit prioritairement le champ numérique `duree` (puis `durationMinutes`), puis parse le texte `duration`.
/// Par défaut : 30 minutes.
int getDurationMinutes(Object? source) {
  if (source == null) return 30;

  if (source is AppointmentModel) {
    return source.durationMinutes > 0 ? source.durationMinutes : 30;
  }
  if (source is PrestationModel) {
    if (source.durationMinutes > 0) return source.durationMinutes;
    return parseDurationMinutesValue(source.duration, fallback: 30);
  }
  if (source is Map) {
    final rawDuree = source['duree'];
    if (rawDuree is num && rawDuree.toInt() > 0) {
      return rawDuree.toInt();
    }
    if (rawDuree is String && rawDuree.trim().isNotEmpty) {
      final parsed = parseDurationMinutesValue(rawDuree, fallback: 0);
      if (parsed > 0) return parsed;
    }

    final rawDurationMinutes = source['durationMinutes'];
    if (rawDurationMinutes is num && rawDurationMinutes.toInt() > 0) {
      return rawDurationMinutes.toInt();
    }

    final rawDurationText = source['duration'];
    if (rawDurationText != null) {
      final parsed = parseDurationMinutesValue(rawDurationText, fallback: 0);
      if (parsed > 0) return parsed;
    }
    return 30;
  }

  return parseDurationMinutesValue(source, fallback: 30);
}

DateTime _parseTimestampOrDate(dynamic raw) {
  if (raw is Timestamp) return raw.toDate();
  if (raw is DateTime) return raw;
  if (raw is String) {
    return DateTime.tryParse(raw) ?? DateTime(1970, 1, 1);
  }
  if (raw is int) {
    return DateTime.fromMillisecondsSinceEpoch(raw);
  }
  if (raw is Map) {
    final seconds = raw['seconds'] ?? raw['_seconds'];
    if (seconds is int) {
      return DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
    }
  }
  try {
    final dynamic dyn = raw;
    return dyn.toDate() as DateTime;
  } catch (_) {
    return DateTime(1970, 1, 1);
  }
}

/// Résout l'heure exacte de début d'un RDV (`AppointmentModel` ou `Map`).
DateTime getStartTime(Object? source) {
  if (source is AppointmentModel) {
    return source.date;
  }
  if (source is Map) {
    final rawStart = source['startTime'] ?? source['date'];
    DateTime parsed = _parseTimestampOrDate(rawStart);
    final slot = source['timeSlot']?.toString().trim() ?? '';
    if (slot.contains(':')) {
      final parts = slot.split(':');
      final hour = int.tryParse(parts[0]) ?? parsed.hour;
      final minute = parts.length > 1
          ? (int.tryParse(parts[1]) ?? parsed.minute)
          : parsed.minute;
      parsed = DateTime(parsed.year, parsed.month, parsed.day, hour, minute);
    }
    return parsed;
  }
  return DateTime.now();
}

/// Source de vérité unique pour l'heure de fin d'un RDV :
/// calcule TOUJOURS `startTime.add(Duration(minutes: getDurationMinutes(source)))`
/// afin de ne jamais se fier à un `endTime` potentiellement désynchronisé.
DateTime getEndTime(Object? source) {
  final start = getStartTime(source);
  final durationMins = getDurationMinutes(source);
  return start.add(Duration(minutes: durationMins));
}

/// Formate une durée en minutes en texte lisible (ex: `30` -> `"30 min"`, `60` -> `"1h"`, `90` -> `"1h30"`).
String formatDurationText(int minutes) {
  final safe = minutes > 0 ? minutes : 30;
  if (safe >= 60) {
    final h = safe ~/ 60;
    final m = safe % 60;
    return m == 0 ? '${h}h' : '${h}h${m.toString().padLeft(2, '0')}';
  }
  return '$safe min';
}

/// Formate une heure en `"HH:mm"`.
String formatHourMinute(DateTime dt) {
  final h = dt.hour.toString().padLeft(2, '0');
  final m = dt.minute.toString().padLeft(2, '0');
  return '$h:$m';
}

/// Formate une plage horaire explicite (ex: `"16:00 - 17:00"`).
String formatTimeRange(DateTime start, DateTime end) {
  return '${formatHourMinute(start)} - ${formatHourMinute(end)}';
}

/// Vérifie si un statut correspond à un RDV annulé.
bool isCancelledStatus(String status) {
  final s = status.toLowerCase().trim();
  return s == 'cancelled' || s == 'annulé' || s == 'annule';
}

/// Vérifie si un statut correspond à un RDV terminé.
bool isCompletedStatus(String status) {
  final s = status.toLowerCase().trim();
  return s == 'completed' || s == 'terminé' || s == 'termine';
}

/// Contrôle anti-chevauchement strict entre `[newStart, newEnd[` et `[existingStart, existingEnd[`.
bool hasTimeOverlap({
  required DateTime newStart,
  required DateTime newEnd,
  required DateTime existingStart,
  required DateTime existingEnd,
}) {
  return newStart.isBefore(existingEnd) && newEnd.isAfter(existingStart);
}

/// Combine une date (année/mois/jour) et un créneau `"HH:mm"` en `DateTime` exact.
DateTime combineDateAndSlot(DateTime date, String slot) {
  final parts = slot.trim().split(':');
  final hour = parts.isNotEmpty ? int.tryParse(parts[0]) ?? 0 : 0;
  final minute = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
  return DateTime(date.year, date.month, date.day, hour, minute);
}
