import 'package:flutter/material.dart';
import '../models/user_model.dart';

TimeOfDay? _parseTimeOfDay(String raw) {
  final parts = raw.trim().split(':');
  if (parts.length != 2) return null;
  final hour = int.tryParse(parts[0]);
  final minute = int.tryParse(parts[1]);
  if (hour == null || minute == null) return null;
  if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return null;
  return TimeOfDay(hour: hour, minute: minute);
}

/// Génère dynamiquement les créneaux horaires pour une date donnée
/// en fonction de [openTime], [closeTime], [duration] (en minutes) et [closedDays].
List<String> generateTimeSlots(
  DateTime date,
  String openTime,
  String closeTime,
  int duration,
  List<int> closedDays,
) {
  if (closedDays.contains(date.weekday) || duration <= 0) {
    return [];
  }

  final open = _parseTimeOfDay(openTime);
  final close = _parseTimeOfDay(closeTime);
  if (open == null || close == null) {
    return [];
  }

  final openMinutes = open.hour * 60 + open.minute;
  final closeMinutes = close.hour * 60 + close.minute;
  if (openMinutes >= closeMinutes) {
    return [];
  }

  final slots = <String>[];
  for (int current = openMinutes;
      current + duration <= closeMinutes;
      current += duration) {
    final hour = (current ~/ 60).toString().padLeft(2, '0');
    final minute = (current % 60).toString().padLeft(2, '0');
    slots.add('$hour:$minute');
  }

  return slots;
}

/// Génère les créneaux pour un jour donné en tenant compte de la planification jour par jour [weeklySchedule],
/// avec repli sur les horaires par défaut [defaultOpenTime], [defaultCloseTime] et [defaultClosedDays].
List<String> generateTimeSlotsForDay({
  required DateTime date,
  required int duration,
  Map<int, DaySchedule>? weeklySchedule,
  String defaultOpenTime = '09:00',
  String defaultCloseTime = '19:00',
  List<int> defaultClosedDays = const [],
}) {
  if (weeklySchedule != null && weeklySchedule.containsKey(date.weekday)) {
    final daySchedule = weeklySchedule[date.weekday]!;
    if (!daySchedule.isOpen) {
      return [];
    }
    return generateTimeSlots(
      date,
      daySchedule.openTime,
      daySchedule.closeTime,
      duration,
      const [],
    );
  }

  return generateTimeSlots(
    date,
    defaultOpenTime,
    defaultCloseTime,
    duration,
    defaultClosedDays,
  );
}

