import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/user_model.dart';
import '../providers/barber_provider.dart';
import '../repositories/auth_repository.dart';

class ScheduleSettingsScreen extends ConsumerStatefulWidget {
  const ScheduleSettingsScreen({super.key});

  @override
  ConsumerState<ScheduleSettingsScreen> createState() =>
      _ScheduleSettingsScreenState();
}

class _DayConfig {
  bool isOpen;
  TimeOfDay openTime;
  TimeOfDay closeTime;

  _DayConfig({
    required this.isOpen,
    required this.openTime,
    required this.closeTime,
  });
}

class _ScheduleSettingsScreenState
    extends ConsumerState<ScheduleSettingsScreen> {
  final Map<int, _DayConfig> _schedule = {};
  bool _initialized = false;
  String? _initializedSalonId;
  bool _isSaving = false;

  static const List<MapEntry<int, String>> _weekDays = [
    MapEntry(DateTime.monday, 'Lundi'),
    MapEntry(DateTime.tuesday, 'Mardi'),
    MapEntry(DateTime.wednesday, 'Mercredi'),
    MapEntry(DateTime.thursday, 'Jeudi'),
    MapEntry(DateTime.friday, 'Vendredi'),
    MapEntry(DateTime.saturday, 'Samedi'),
    MapEntry(DateTime.sunday, 'Dimanche'),
  ];

  TimeOfDay _parseTime(String raw, TimeOfDay fallback) {
    final parts = raw.trim().split(':');
    if (parts.length != 2) return fallback;
    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);
    if (hour == null || minute == null) return fallback;
    if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return fallback;
    return TimeOfDay(hour: hour, minute: minute);
  }

  String _formatTime(TimeOfDay time) {
    final h = time.hour.toString().padLeft(2, '0');
    final m = time.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  void _initSchedule(UserModel? user, String activeSalonId) {
    if (_initialized && _initializedSalonId == activeSalonId) return;

    final defaultOpen = _parseTime(
      user?.openTime ?? '09:00',
      const TimeOfDay(hour: 9, minute: 0),
    );
    final defaultClose = _parseTime(
      user?.closeTime ?? '19:00',
      const TimeOfDay(hour: 19, minute: 0),
    );
    final closedDays = user?.closedDays ?? const <int>[];
    final weekly =
        user?.scheduleForSalon(activeSalonId) ?? const <int, DaySchedule>{};

    for (final entry in _weekDays) {
      final dayKey = entry.key;
      if (weekly.containsKey(dayKey)) {
        final day = weekly[dayKey]!;
        _schedule[dayKey] = _DayConfig(
          isOpen: day.isOpen,
          openTime: _parseTime(day.openTime, defaultOpen),
          closeTime: _parseTime(day.closeTime, defaultClose),
        );
      } else {
        _schedule[dayKey] = _DayConfig(
          isOpen: !closedDays.contains(dayKey),
          openTime: defaultOpen,
          closeTime: defaultClose,
        );
      }
    }

    _initialized = true;
    _initializedSalonId = activeSalonId;
  }

  Future<void> _pickTimeForDay(int dayKey, {required bool isOpening}) async {
    final config = _schedule[dayKey];
    if (config == null) return;

    final initial = isOpening ? config.openTime : config.closeTime;
    final picked = await showTimePicker(
      context: context,
      initialTime: initial,
      builder: (context, child) {
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
          child: Theme(
            data: Theme.of(context).copyWith(
              colorScheme: const ColorScheme.light(
                primary: Colors.black,
                onPrimary: Colors.white,
                onSurface: Colors.black,
              ),
            ),
            child: child!,
          ),
        );
      },
    );

    if (picked != null) {
      setState(() {
        if (isOpening) {
          config.openTime = picked;
        } else {
          config.closeTime = picked;
        }
      });
    }
  }

  void _applyMondayToAllOpenDays() {
    final monday = _schedule[DateTime.monday];
    if (monday == null) return;

    setState(() {
      for (final entry in _weekDays) {
        if (entry.key != DateTime.monday) {
          final day = _schedule[entry.key];
          if (day != null && day.isOpen) {
            day.openTime = monday.openTime;
            day.closeTime = monday.closeTime;
          }
        }
      }
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text(
          'Horaires du lundi appliqués à tous les jours ouverts.',
          style: TextStyle(color: Colors.white),
        ),
        backgroundColor: Colors.black,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        margin: const EdgeInsets.all(16),
      ),
    );
  }

  Future<void> _saveSchedule() async {
    if (_isSaving) return;

    // Validation jour par jour
    for (final entry in _weekDays) {
      final config = _schedule[entry.key];
      if (config != null && config.isOpen) {
        final openMinutes = config.openTime.hour * 60 + config.openTime.minute;
        final closeMinutes =
            config.closeTime.hour * 60 + config.closeTime.minute;
        if (openMinutes >= closeMinutes) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                '${entry.value} : L\'heure d\'ouverture doit précéder l\'heure de fermeture.',
                style: const TextStyle(color: Colors.white),
              ),
              backgroundColor: Colors.red.shade800,
              behavior: SnackBarBehavior.floating,
            ),
          );
          return;
        }
      }
    }

    final userModel = ref.read(userModelProvider).value;
    final authUid = FirebaseAuth.instance.currentUser?.uid ?? '';
    final coiffeurId =
        (userModel?.id.isNotEmpty == true) ? userModel!.id : authUid;

    if (coiffeurId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Utilisateur introuvable.'),
          backgroundColor: Colors.red.shade800,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    setState(() => _isSaving = true);

    try {
      final Map<String, dynamic> serializedWeekly = {};
      final List<int> closedDays = [];

      String? fallbackOpen;
      String? fallbackClose;

      for (final entry in _weekDays) {
        final config = _schedule[entry.key]!;
        final openStr = _formatTime(config.openTime);
        final closeStr = _formatTime(config.closeTime);

        serializedWeekly[entry.key.toString()] = {
          'isOpen': config.isOpen,
          'openTime': openStr,
          'closeTime': closeStr,
        };

        if (!config.isOpen) {
          closedDays.add(entry.key);
        } else {
          fallbackOpen ??= openStr;
          fallbackClose ??= closeStr;
        }
      }

      closedDays.sort();

      final activeSalon = ref.read(activeSalonProvider);
      final activeSalonId =
          (userModel?.activeSalonId?.trim().isNotEmpty == true)
              ? userModel!.activeSalonId!.trim()
              : (activeSalon?.id.trim() ?? '');

      final Map<String, dynamic> updatePayload = {
        'weeklySchedule': serializedWeekly,
        'closedDays': closedDays,
        'openTime': fallbackOpen ?? '09:00',
        'closeTime': fallbackClose ?? '19:00',
      };

      if (activeSalonId.isNotEmpty) {
        updatePayload['schedulesBySalon'] = {
          activeSalonId: serializedWeekly,
        };
      }

      await FirebaseFirestore.instance
          .collection('users')
          .doc(coiffeurId)
          .set(updatePayload, SetOptions(merge: true));

      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Horaires personnalisés enregistrés.',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w500),
          ),
          backgroundColor: Colors.black,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          margin: const EdgeInsets.all(16),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erreur lors de la sauvegarde : $e'),
          backgroundColor: Colors.red.shade800,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final userModel = ref.watch(userModelProvider).value;
    final activeSalon = ref.watch(activeSalonProvider);
    final activeSalonId =
        (userModel?.activeSalonId?.trim().isNotEmpty == true)
            ? userModel!.activeSalonId!.trim()
            : (activeSalon?.id.trim() ?? '');
    _initSchedule(userModel, activeSalonId);

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.black, size: 22),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text(
          'Horaires du salon',
          style: TextStyle(
            color: Colors.black,
            fontSize: 18,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
          ),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(0.5),
          child: Divider(
            height: 0.5,
            thickness: 0.5,
            color: Colors.grey.shade200,
          ),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'HORAIRES PAR JOUR',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Colors.grey,
                      letterSpacing: 1.1,
                    ),
                  ),
                  InkWell(
                    onTap: _isSaving ? null : _applyMondayToAllOpenDays,
                    borderRadius: BorderRadius.circular(6),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      child: Text(
                        'Dupliquer le lundi',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Colors.grey.shade800,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            ..._weekDays.map((entry) {
              final config = _schedule[entry.key] ??
                  _DayConfig(
                    isOpen: true,
                    openTime: const TimeOfDay(hour: 9, minute: 0),
                    closeTime: const TimeOfDay(hour: 19, minute: 0),
                  );

              return Container(
                margin: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 6,
                ),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: config.isOpen
                        ? Colors.grey.shade300
                        : Colors.grey.shade200,
                    width: config.isOpen ? 1 : 0.8,
                  ),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          entry.value,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: config.isOpen
                                ? Colors.black
                                : Colors.grey.shade400,
                            letterSpacing: -0.2,
                          ),
                        ),
                        Row(
                          children: [
                            Text(
                              config.isOpen ? 'Ouvert' : 'Fermé',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: config.isOpen
                                    ? Colors.black
                                    : Colors.grey.shade400,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Switch(
                              value: config.isOpen,
                              onChanged: _isSaving
                                  ? null
                                  : (val) {
                                      setState(() {
                                        config.isOpen = val;
                                      });
                                    },
                              activeColor: Colors.black,
                              activeTrackColor: Colors.grey.shade300,
                              inactiveThumbColor: Colors.grey.shade400,
                              inactiveTrackColor: Colors.grey.shade100,
                            ),
                          ],
                        ),
                      ],
                    ),
                    if (config.isOpen) ...[
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: InkWell(
                              onTap: _isSaving
                                  ? null
                                  : () => _pickTimeForDay(
                                        entry.key,
                                        isOpening: true,
                                      ),
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 10,
                                  horizontal: 12,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.grey.shade50,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: Colors.grey.shade300,
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Ouverture',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: Colors.grey.shade600,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(
                                          _formatTime(config.openTime),
                                          style: const TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.w700,
                                            color: Colors.black,
                                          ),
                                        ),
                                        const Icon(
                                          Icons.access_time,
                                          size: 16,
                                          color: Colors.black,
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 10),
                            child: Text(
                              '➜',
                              style: TextStyle(
                                color: Colors.grey,
                                fontSize: 16,
                              ),
                            ),
                          ),
                          Expanded(
                            child: InkWell(
                              onTap: _isSaving
                                  ? null
                                  : () => _pickTimeForDay(
                                        entry.key,
                                        isOpening: false,
                                      ),
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 10,
                                  horizontal: 12,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.grey.shade50,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: Colors.grey.shade300,
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Fermeture',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: Colors.grey.shade600,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(
                                          _formatTime(config.closeTime),
                                          style: const TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.w700,
                                            color: Colors.black,
                                          ),
                                        ),
                                        const Icon(
                                          Icons.access_time,
                                          size: 16,
                                          color: Colors.black,
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              );
            }),
            const SizedBox(height: 16),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border(
              top: BorderSide(
                color: Colors.grey.shade200,
                width: 0.5,
              ),
            ),
          ),
          child: SizedBox(
            width: double.infinity,
            height: 56,
            child: ElevatedButton(
              onPressed: _isSaving ? null : _saveSchedule,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.black,
                foregroundColor: Colors.white,
                disabledBackgroundColor: Colors.grey.shade300,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: _isSaving
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text(
                      'Enregistrer les horaires',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
