import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/user_model.dart';
import '../providers/barber_provider.dart';
import '../repositories/auth_repository.dart';

enum _CopyTarget { openDays, monToFri, monToSat, fullWeek }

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

  int get openMinutes => openTime.hour * 60 + openTime.minute;
  int get closeMinutes => closeTime.hour * 60 + closeTime.minute;
  int get durationMinutes => isOpen ? (closeMinutes - openMinutes) : 0;
  bool get isInvalid => isOpen && closeMinutes <= openMinutes;
}

class _ScheduleSettingsScreenState
    extends ConsumerState<ScheduleSettingsScreen> {
  static const Color _matteBlack = Color(0xFF111111);
  static const Color _softGrey = Color(0xFFF3F4F6);
  static const Color _thinBorder = Color(0xFFE5E7EB);
  static const Color _closedTextGrey = Color(0xFF9CA3AF);
  static const Color _errorRed = Color(0xFFDC2626);

  // Jauge visuelle couvrant 08:00 (480 min) -> 22:00 (1320 min)
  static const int _gaugeStartMin = 8 * 60;
  static const int _gaugeEndMin = 22 * 60;

  final Map<int, _DayConfig> _schedule = {};
  String _savedSignature = '';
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

  // Liste des horaires sélectionnables par pas de 15 min (06:00 -> 23:45)
  static final List<TimeOfDay> _timeOptions = List.generate(
    (24 - 6) * 4,
    (idx) => TimeOfDay(hour: 6 + (idx ~/ 4), minute: (idx % 4) * 15),
  );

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

  String _formatDurationCompact(int minutes) {
    if (minutes <= 0) return '0h';
    final h = minutes ~/ 60;
    final m = minutes % 60;
    if (h == 0) return '${m}m';
    if (m == 0) return '${h}h';
    return '${h}h${m.toString().padLeft(2, '0')}';
  }

  String _computeSignature() {
    final buffer = StringBuffer();
    for (final entry in _weekDays) {
      final cfg = _schedule[entry.key];
      if (cfg == null) continue;
      buffer.write(
        '${entry.key}:${cfg.isOpen ? 1 : 0}:${_formatTime(cfg.openTime)}-${_formatTime(cfg.closeTime)}|',
      );
    }
    return buffer.toString();
  }

  bool get _hasChanges => _computeSignature() != _savedSignature;

  bool get _hasValidationErrors =>
      _weekDays.any((e) => _schedule[e.key]?.isInvalid == true);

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

    _savedSignature = _computeSignature();
    _initialized = true;
    _initializedSalonId = activeSalonId;
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w600,
          ),
        ),
        backgroundColor: isError ? _errorRed : _matteBlack,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        margin: const EdgeInsets.all(16),
      ),
    );
  }

  /// Sélecteur d'heure fluide par pas de 15 min (bottom sheet compact sur mobile, dialogue propre sur desktop).
  Future<void> _pickTimeForDay(int dayKey, {required bool isOpening}) async {
    final config = _schedule[dayKey];
    if (config == null || _isSaving) return;

    final current = isOpening ? config.openTime : config.closeTime;
    final dayLabel = _weekDays.firstWhere((e) => e.key == dayKey).value;
    final title = isOpening ? '$dayLabel · Ouverture' : '$dayLabel · Fermeture';

    final options = List<TimeOfDay>.from(_timeOptions);
    final alreadyExists = options.any(
      (t) => t.hour == current.hour && t.minute == current.minute,
    );
    if (!alreadyExists) {
      options.add(current);
      options.sort(
        (a, b) => (a.hour * 60 + a.minute).compareTo(b.hour * 60 + b.minute),
      );
    }

    final initialIndex = options.indexWhere(
      (t) => t.hour == current.hour && t.minute == current.minute,
    );
    final scrollController = ScrollController(
      initialScrollOffset: (initialIndex > 2 ? (initialIndex - 2) * 46.0 : 0.0),
    );

    final picked = await showModalBottomSheet<TimeOfDay>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        return Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 420,
              maxHeight: MediaQuery.of(sheetContext).size.height * 0.58,
            ),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 14, 12),
                    child: Column(
                      children: [
                        Container(
                          width: 36,
                          height: 4,
                          margin: const EdgeInsets.only(bottom: 14),
                          decoration: BoxDecoration(
                            color: Colors.grey.shade300,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              title,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: _matteBlack,
                                letterSpacing: -0.3,
                              ),
                            ),
                            IconButton(
                              onPressed: () => Navigator.of(sheetContext).pop(),
                              icon: const Icon(
                                Icons.close_rounded,
                                size: 20,
                                color: _matteBlack,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, thickness: 0.7, color: _thinBorder),
                  Expanded(
                    child: ListView.builder(
                      controller: scrollController,
                      itemExtent: 46,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      itemCount: options.length,
                      itemBuilder: (_, idx) {
                        final opt = options[idx];
                        final isSelected = opt.hour == current.hour &&
                            opt.minute == current.minute;
                        final isInvalidChoice = !isOpening &&
                            (opt.hour * 60 + opt.minute) <= config.openMinutes;

                        return InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => Navigator.of(sheetContext).pop(opt),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? _matteBlack
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  _formatTime(opt),
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: isSelected
                                        ? FontWeight.w800
                                        : FontWeight.w600,
                                    color: isSelected
                                        ? Colors.white
                                        : (isInvalidChoice
                                            ? Colors.grey.shade400
                                            : _matteBlack),
                                  ),
                                ),
                                if (isSelected)
                                  const Icon(
                                    Icons.check_rounded,
                                    size: 18,
                                    color: Colors.white,
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );

    scrollController.dispose();

    if (picked != null && mounted) {
      setState(() {
        if (isOpening) {
          config.openTime = picked;
        } else {
          config.closeTime = picked;
        }
      });
    }
  }

  void _copyDaySchedule(int sourceDayKey, _CopyTarget target) {
    final source = _schedule[sourceDayKey];
    if (source == null) return;
    final sourceName =
        _weekDays.firstWhere((e) => e.key == sourceDayKey).value.toLowerCase();

    setState(() {
      for (final entry in _weekDays) {
        final key = entry.key;
        if (key == sourceDayKey) continue;
        final dest = _schedule[key];
        if (dest == null) continue;

        switch (target) {
          case _CopyTarget.openDays:
            if (dest.isOpen) {
              dest.openTime = source.openTime;
              dest.closeTime = source.closeTime;
            }
            break;
          case _CopyTarget.monToFri:
            if (key >= DateTime.monday && key <= DateTime.friday) {
              dest.isOpen = source.isOpen;
              dest.openTime = source.openTime;
              dest.closeTime = source.closeTime;
            }
            break;
          case _CopyTarget.monToSat:
            if (key >= DateTime.monday && key <= DateTime.saturday) {
              dest.isOpen = source.isOpen;
              dest.openTime = source.openTime;
              dest.closeTime = source.closeTime;
            }
            break;
          case _CopyTarget.fullWeek:
            dest.isOpen = source.isOpen;
            dest.openTime = source.openTime;
            dest.closeTime = source.closeTime;
            break;
        }
      }
    });

    final targetLabel = switch (target) {
      _CopyTarget.openDays => 'tous les jours ouverts',
      _CopyTarget.monToFri => 'Lun–Ven',
      _CopyTarget.monToSat => 'Lun–Sam',
      _CopyTarget.fullWeek => 'toute la semaine',
    };
    _showSnack('Horaires du $sourceName appliqués à $targetLabel.');
  }

  Future<void> _saveSchedule() async {
    if (_isSaving || !_hasChanges || _hasValidationErrors) return;

    final userModel = ref.read(userModelProvider).value;
    final authUid = FirebaseAuth.instance.currentUser?.uid ?? '';
    final coiffeurId =
        (userModel?.id.isNotEmpty == true) ? userModel!.id : authUid;

    if (coiffeurId.isEmpty) {
      _showSnack('Utilisateur introuvable.', isError: true);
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

      // Conservation stricte du schéma Firestore existant dans `users/{coiffeurId}`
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
      setState(() {
        _isSaving = false;
        _savedSignature = _computeSignature();
      });
      _showSnack('Horaires enregistrés');
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      _showSnack('Erreur lors de la sauvegarde : $e', isError: true);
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

    // Résumé dynamique
    int openDaysCount = 0;
    int totalWeeklyMinutes = 0;
    for (final entry in _weekDays) {
      final cfg = _schedule[entry.key];
      if (cfg != null && cfg.isOpen) {
        openDaysCount++;
        if (!cfg.isInvalid) {
          totalWeeklyMinutes += cfg.durationMinutes;
        }
      }
    }
    final summaryText = openDaysCount == 0
        ? 'Fermé toute la semaine'
        : '$openDaysCount jour${openDaysCount > 1 ? 's' : ''} ouvert${openDaysCount > 1 ? 's' : ''} · ${_formatDurationCompact(totalWeeklyMinutes)} / semaine';

    final hasChanges = _hasChanges;
    final hasErrors = _hasValidationErrors;
    final canSave = hasChanges && !hasErrors && !_isSaving;

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: _matteBlack, size: 22),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text(
          'Horaires du salon',
          style: TextStyle(
            color: _matteBlack,
            fontSize: 18,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
          ),
        ),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(0.8),
          child: Divider(height: 0.8, thickness: 0.8, color: _thinBorder),
        ),
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isDesktop = constraints.maxWidth >= 640;
          final horizontalPadding = isDesktop ? 24.0 : 16.0;

          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  horizontalPadding,
                  20,
                  horizontalPadding,
                  32,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 1. EN-TÊTE EXPLICATIF SOBRE + RÉSUMÉ DYNAMIQUE
                    Text(
                      'Définissez vos plages d\'ouverture : elles déterminent automatiquement les créneaux réservables par vos clients et affichés dans votre Planning du jour.',
                      style: TextStyle(
                        fontSize: 13.5,
                        color: Colors.grey.shade600,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 12,
                      runSpacing: 10,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: _softGrey,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.schedule_rounded,
                                size: 14,
                                color: _matteBlack,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                summaryText,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: _matteBlack,
                                ),
                              ),
                            ],
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: _isSaving
                              ? null
                              : () => _copyDaySchedule(
                                    DateTime.monday,
                                    _CopyTarget.openDays,
                                  ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: _matteBlack,
                            side: const BorderSide(color: _thinBorder),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          icon: const Icon(Icons.copy_all_rounded, size: 15),
                          label: const Text(
                            'Appliquer le lundi à tous',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),

                    // 2. CARTE UNIQUE ENGLOBANT LES 7 JOURS (SÉPARATEURS FINS #E5E7EB)
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: _thinBorder, width: 1),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: _weekDays.asMap().entries.map((mapEntry) {
                          final idx = mapEntry.key;
                          final dayEntry = mapEntry.value;
                          final config = _schedule[dayEntry.key] ??
                              _DayConfig(
                                isOpen: true,
                                openTime: const TimeOfDay(hour: 9, minute: 0),
                                closeTime: const TimeOfDay(hour: 19, minute: 0),
                              );

                          return Column(
                            children: [
                              if (idx > 0)
                                const Divider(
                                  height: 1,
                                  thickness: 0.8,
                                  color: _thinBorder,
                                ),
                              _buildDayRow(
                                dayKey: dayEntry.key,
                                dayName: dayEntry.value,
                                config: config,
                                isDesktop: isDesktop,
                              ),
                            ],
                          );
                        }).toList(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(
              top: BorderSide(color: _thinBorder, width: 0.8),
            ),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (hasErrors) ...[
                    const Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.error_outline_rounded,
                            size: 14,
                            color: _errorRed,
                          ),
                          SizedBox(width: 6),
                          Text(
                            'Corrigez les horaires invalides avant d\'enregistrer',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: _errorRed,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ] else if (hasChanges) ...[
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: const BoxDecoration(
                              color: Color(0xFFD97706),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Modifications non enregistrées',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Colors.grey.shade700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      onPressed: canSave ? _saveSchedule : null,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _matteBlack,
                        foregroundColor: Colors.white,
                        disabledBackgroundColor: _softGrey,
                        disabledForegroundColor: Colors.grey.shade500,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: _isSaving
                          ? const SizedBox(
                              height: 19,
                              width: 19,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (!hasChanges && !hasErrors) ...[
                                  Icon(
                                    Icons.check_rounded,
                                    size: 17,
                                    color: Colors.grey.shade500,
                                  ),
                                  const SizedBox(width: 6),
                                ],
                                Text(
                                  hasChanges
                                      ? 'Enregistrer les horaires'
                                      : 'À jour',
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDayRow({
    required int dayKey,
    required String dayName,
    required _DayConfig config,
    required bool isDesktop,
  }) {
    final isOpen = config.isOpen;
    final isInvalid = config.isInvalid;

    final daySwitch = Transform.scale(
      scale: 0.84,
      child: Switch(
        value: isOpen,
        onChanged: _isSaving
            ? null
            : (val) {
                setState(() => config.isOpen = val);
              },
        activeThumbColor: Colors.white,
        activeTrackColor: _matteBlack,
        inactiveThumbColor: Colors.white,
        inactiveTrackColor: Colors.grey.shade300,
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );

    final copyMenu = PopupMenuButton<_CopyTarget>(
      tooltip: 'Copier cet horaire',
      color: Colors.white,
      elevation: 3,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: _thinBorder),
      ),
      onSelected: (target) => _copyDaySchedule(dayKey, target),
      itemBuilder: (_) => const [
        PopupMenuItem(
          value: _CopyTarget.openDays,
          child: Text(
            'Appliquer à tous les jours ouverts',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          ),
        ),
        PopupMenuItem(
          value: _CopyTarget.monToFri,
          child: Text(
            'Appliquer à Lun–Ven',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          ),
        ),
        PopupMenuItem(
          value: _CopyTarget.monToSat,
          child: Text(
            'Appliquer à Lun–Sam',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          ),
        ),
        PopupMenuItem(
          value: _CopyTarget.fullWeek,
          child: Text(
            'Appliquer à toute la semaine',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          ),
        ),
      ],
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Icon(
          Icons.copy_rounded,
          size: 17,
          color: Colors.grey.shade500,
        ),
      ),
    );

    final durationBadge = isOpen
        ? Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: isInvalid
                  ? _errorRed.withValues(alpha: 0.10)
                  : _softGrey,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              isInvalid ? 'Invalide' : _formatDurationCompact(config.durationMinutes),
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: isInvalid ? _errorRed : Colors.grey.shade700,
              ),
            ),
          )
        : const SizedBox.shrink();

    if (isDesktop) {
      return Container(
        color: isOpen ? Colors.white : const Color(0xFFFAFAFA),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                daySwitch,
                const SizedBox(width: 6),
                SizedBox(
                  width: 96,
                  child: Text(
                    dayName,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: isOpen ? _matteBlack : _closedTextGrey,
                    ),
                  ),
                ),
                if (!isOpen)
                  const Expanded(
                    child: Text(
                      'Fermé',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        color: _closedTextGrey,
                      ),
                    ),
                  )
                else ...[
                  _buildTimePill(
                    label: _formatTime(config.openTime),
                    tooltip: 'De',
                    isInvalid: isInvalid,
                    onTap: () => _pickTimeForDay(dayKey, isOpening: true),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Text(
                      '—',
                      style: TextStyle(
                        color: Colors.grey.shade400,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  _buildTimePill(
                    label: _formatTime(config.closeTime),
                    tooltip: 'À',
                    isInvalid: isInvalid,
                    onTap: () => _pickTimeForDay(dayKey, isOpening: false),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 56,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: durationBadge,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildDayVisualBar(config),
                  ),
                  const SizedBox(width: 8),
                  copyMenu,
                ],
              ],
            ),
            if (isInvalid)
              const Padding(
                padding: EdgeInsets.only(left: 150, top: 6),
                child: Text(
                  'L\'heure de fermeture doit être après l\'ouverture',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: _errorRed,
                  ),
                ),
              ),
          ],
        ),
      );
    }

    // Mobile (< 640 px) : 2 lignes compactes
    return Container(
      color: isOpen ? Colors.white : const Color(0xFFFAFAFA),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              daySwitch,
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  dayName,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: isOpen ? _matteBlack : _closedTextGrey,
                  ),
                ),
              ),
              if (!isOpen)
                const Text(
                  'Fermé',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: _closedTextGrey,
                  ),
                )
              else ...[
                durationBadge,
                const SizedBox(width: 4),
                copyMenu,
              ],
            ],
          ),
          if (isOpen) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _buildTimePill(
                    label: _formatTime(config.openTime),
                    prefix: 'De',
                    tooltip: 'De',
                    isInvalid: isInvalid,
                    expand: true,
                    onTap: () => _pickTimeForDay(dayKey, isOpening: true),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Text(
                    '—',
                    style: TextStyle(
                      color: Colors.grey.shade400,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Expanded(
                  child: _buildTimePill(
                    label: _formatTime(config.closeTime),
                    prefix: 'À',
                    tooltip: 'À',
                    isInvalid: isInvalid,
                    expand: true,
                    onTap: () => _pickTimeForDay(dayKey, isOpening: false),
                  ),
                ),
              ],
            ),
            if (isInvalid)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text(
                  'L\'heure de fermeture doit être après l\'ouverture',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: _errorRed,
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildTimePill({
    required String label,
    String? prefix,
    required String tooltip,
    required bool isInvalid,
    bool expand = false,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(9),
        child: InkWell(
          onTap: _isSaving ? null : onTap,
          borderRadius: BorderRadius.circular(9),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
            decoration: BoxDecoration(
              color: isInvalid
                  ? _errorRed.withValues(alpha: 0.04)
                  : const Color(0xFFF9FAFB),
              borderRadius: BorderRadius.circular(9),
              border: Border.all(
                color: isInvalid ? _errorRed : _thinBorder,
                width: isInvalid ? 1.2 : 1,
              ),
            ),
            child: Row(
              mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (prefix != null) ...[
                      Text(
                        prefix,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: Colors.grey.shade500,
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: isInvalid ? _errorRed : _matteBlack,
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 16,
                  color: isInvalid ? _errorRed : Colors.grey.shade600,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Mini jauge horizontale discrète (08:00 -> 22:00, hauteur 4 px).
  Widget _buildDayVisualBar(_DayConfig config) {
    final totalSpan = (_gaugeEndMin - _gaugeStartMin).toDouble();
    final clampedStart =
        config.openMinutes.clamp(_gaugeStartMin, _gaugeEndMin).toDouble();
    final clampedEnd =
        config.closeMinutes.clamp(_gaugeStartMin, _gaugeEndMin).toDouble();
    final startRatio = (clampedStart - _gaugeStartMin) / totalSpan;
    final endRatio = (clampedEnd - _gaugeStartMin) / totalSpan;
    final widthRatio =
        (endRatio > startRatio && !config.isInvalid) ? (endRatio - startRatio) : 0.0;

    return Tooltip(
      message: 'Aperçu 08:00 – 22:00',
      child: SizedBox(
        height: 4,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final fullW = constraints.maxWidth;
            return Stack(
              children: [
                Container(
                  width: fullW,
                  height: 4,
                  decoration: BoxDecoration(
                    color: _softGrey,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                if (widthRatio > 0)
                  Positioned(
                    left: fullW * startRatio,
                    width: (fullW * widthRatio).clamp(4.0, fullW),
                    top: 0,
                    bottom: 0,
                    child: Container(
                      decoration: BoxDecoration(
                        color: _matteBlack,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
