import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../models/appointment_model.dart';
import '../models/prestation_model.dart';
import '../providers/barber_provider.dart';
import '../providers/booking_provider.dart';
import '../repositories/auth_repository.dart';
import '../utils/appointment_utils.dart';
import '../utils/time_utils.dart';

class SlotSelectionScreen extends ConsumerStatefulWidget {
  final PrestationModel prestation;
  final String? salonId;
  final String? coiffeurId;
  final String? coiffeurName;
  final AppointmentModel? appointmentToReschedule;

  const SlotSelectionScreen({
    super.key,
    required this.prestation,
    this.salonId,
    this.coiffeurId,
    this.coiffeurName,
    this.appointmentToReschedule,
  });

  @override
  ConsumerState<SlotSelectionScreen> createState() =>
      _SlotSelectionScreenState();
}

class _SlotSelectionScreenState extends ConsumerState<SlotSelectionScreen> {
  String? _selectedTimeSlot;
  bool _isSubmitting = false;

  // Génère les 14 prochains jours pour la semaine glissante horizontale
  late final List<DateTime> _upcomingDays;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final rescheduleApp = widget.appointmentToReschedule;
    final initialDate = (rescheduleApp != null)
        ? DateTime(
            rescheduleApp.date.year,
            rescheduleApp.date.month,
            rescheduleApp.date.day,
          )
        : today;

    // Initialise le selectedDateProvider dans Riverpod
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(selectedDateProvider.notifier).setDate(
            initialDate.isBefore(today) ? today : initialDate,
          );
    });

    _upcomingDays = List.generate(
      14,
      (index) => today.add(Duration(days: index)),
    );
  }

  bool _isSameDay(DateTime a, DateTime b) {
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  Future<void> _openNativeDatePicker() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final currentDate = ref.read(selectedDateProvider);
    final picked = await showDatePicker(
      context: context,
      initialDate: currentDate,
      firstDate: today,
      lastDate: today.add(const Duration(days: 90)),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: Colors.black,
              onPrimary: Colors.white,
              onSurface: Colors.black,
            ),
          ),
          child: child!,
        );
      },
    );

    if (picked != null) {
      final pickedDate = DateTime(picked.year, picked.month, picked.day);
      if (!_isSameDay(pickedDate, currentDate)) {
        ref.read(selectedDateProvider.notifier).setDate(pickedDate);
        setState(() {
          _selectedTimeSlot = null;
        });
      }
    }
  }

  Future<void> _confirmAppointment() async {
    if (_selectedTimeSlot == null || _isSubmitting) return;

    // Récupération de la date depuis Riverpod (JAMAIS DateTime.now())
    final selectedDate = ref.read(selectedDateProvider);

    // Fusion propre de la date sélectionnée et de l'heure du créneau
    final parts = _selectedTimeSlot!.split(':');
    final hour = parts.isNotEmpty ? int.tryParse(parts[0]) ?? 0 : 0;
    final minute = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
    final exactDateTime = DateTime(
      selectedDate.year,
      selectedDate.month,
      selectedDate.day,
      hour,
      minute,
    );

    // Double sécurité : vérifie une dernière fois que le créneau n'est pas déjà passé
    if (!exactDateTime.isAfter(DateTime.now())) {
      setState(() {
        _selectedTimeSlot = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Ce créneau n\'est plus disponible',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w600,
            ),
          ),
          backgroundColor: Colors.red.shade800,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
          margin: const EdgeInsets.all(16),
        ),
      );
      return;
    }

    setState(() {
      _isSubmitting = true;
    });

    try {
      final rescheduleApp = widget.appointmentToReschedule;
      if (rescheduleApp != null) {
        await ref.read(bookingProvider.notifier).rescheduleAppointment(
              rescheduleApp.id,
              exactDateTime,
              _selectedTimeSlot!,
              coiffeurId: rescheduleApp.coiffeurId,
              durationMinutes: getDurationMinutes(widget.prestation),
            );

        if (!mounted) return;

        final bookingState = ref.read(bookingProvider);
        if (bookingState.hasError) {
          throw Exception(bookingState.error.toString());
        }

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Horaire modifié pour le ${DateFormat('d MMMM', 'fr_FR').format(selectedDate)} à $_selectedTimeSlot',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w500,
              ),
            ),
            backgroundColor: Colors.black,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
            margin: const EdgeInsets.all(16),
          ),
        );

        Navigator.of(context).pop();
        return;
      }

      final currentUser = FirebaseAuth.instance.currentUser;
      final clientId = currentUser?.uid ?? 'anonymous_client';
      final userModel = ref.read(userModelProvider).value;
      final fullName = [
        userModel?.firstName?.trim() ?? '',
        userModel?.lastName?.trim() ?? '',
      ].where((part) => part.isNotEmpty).join(' ');
      final clientName = (userModel?.displayName.trim().isNotEmpty == true)
          ? userModel!.displayName.trim()
          : (fullName.isNotEmpty
              ? fullName
              : (currentUser?.displayName?.trim().isNotEmpty == true
                  ? currentUser!.displayName!.trim()
                  : null));

      final effectiveSalonId = (widget.salonId?.trim().isNotEmpty == true)
          ? widget.salonId!.trim()
          : (widget.appointmentToReschedule?.salonId.trim().isNotEmpty == true
              ? widget.appointmentToReschedule!.salonId.trim()
              : widget.prestation.salonId.trim());

      final newAppointment = AppointmentModel(
        id: '',
        clientId: clientId,
        clientName: clientName,
        clientPhone: userModel?.phoneNumber,
        serviceId: widget.prestation.id,
        serviceName: widget.prestation.name,
        coiffeurId:
            widget.coiffeurId ?? widget.prestation.coiffeurId ?? '',
        coiffeurName: widget.coiffeurName ?? 'Sniplink Studio',
        salonId: effectiveSalonId,
        price: widget.prestation.price,
        durationMinutes: getDurationMinutes(widget.prestation),
        date: exactDateTime,
        timeSlot: _selectedTimeSlot!,
        status: 'pending',
      );

      await ref.read(bookingProvider.notifier).bookAppointment(newAppointment);

      if (!mounted) return;

      final bookingState = ref.read(bookingProvider);
      if (bookingState.hasError) {
        throw Exception(bookingState.error.toString());
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Rendez-vous confirmé le ${DateFormat('d MMMM', 'fr_FR').format(selectedDate)} à $_selectedTimeSlot',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w500,
            ),
          ),
          backgroundColor: Colors.black,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
          margin: const EdgeInsets.all(16),
        ),
      );

      // Redirige vers l'accueil
      Navigator.of(context).popUntil((route) => route.isFirst);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erreur lors de la réservation : $e'),
          backgroundColor: Colors.red.shade800,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final effectiveCoiffeurId =
        widget.coiffeurId ?? widget.prestation.coiffeurId ?? '';
    final effectiveSalonId = (widget.salonId?.trim().isNotEmpty == true)
        ? widget.salonId!.trim()
        : (widget.appointmentToReschedule?.salonId.trim().isNotEmpty == true
            ? widget.appointmentToReschedule!.salonId.trim()
            : widget.prestation.salonId.trim());
    final selectedDate = ref.watch(selectedDateProvider);
    final normalizedDate = DateTime(
      selectedDate.year,
      selectedDate.month,
      selectedDate.day,
    );
    final barberAsync = ref.watch(barberProvider(effectiveCoiffeurId));
    final barber = barberAsync.value;
    final rawSlots = generateTimeSlotsForDay(
      date: normalizedDate,
      duration: barber?.slotDuration ?? 30,
      weeklySchedule: barber?.scheduleForSalon(effectiveSalonId),
      defaultOpenTime: barber?.openTime ?? '09:00',
      defaultCloseTime: barber?.closeTime ?? '19:00',
      defaultClosedDays: barber?.closedDays ?? const [],
    );

    final now = DateTime.now();
    final isToday = _isSameDay(normalizedDate, now);
    final cutoffTime = now.add(const Duration(minutes: 15));

    final availableSlots = isToday
        ? rawSlots.where((slot) {
            final parts = slot.split(':');
            final hour = parts.isNotEmpty ? int.tryParse(parts[0]) ?? 0 : 0;
            final minute =
                parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
            final slotDateTime = DateTime(
              normalizedDate.year,
              normalizedDate.month,
              normalizedDate.day,
              hour,
              minute,
            );
            return slotDateTime.isAfter(cutoffTime);
          }).toList()
        : rawSlots;

    final blockingAppointmentsAsync = ref.watch(
      coiffeurDayBlockingAppointmentsProvider(
        (date: normalizedDate, coiffeurId: effectiveCoiffeurId),
      ),
    );
    final blockingAppointments =
        blockingAppointmentsAsync.value ?? const <AppointmentModel>[];
    final serviceDurationMins = getDurationMinutes(widget.prestation);
    final excludeId = widget.appointmentToReschedule?.id;

    bool isSlotBlocked(String slot) {
      final slotStart = combineDateAndSlot(normalizedDate, slot);
      final slotEnd = slotStart.add(Duration(minutes: serviceDurationMins));
      for (final other in blockingAppointments) {
        if (excludeId != null && other.id == excludeId) continue;
        final existingStart = getStartTime(other);
        final existingEnd = getEndTime(other);
        if (hasTimeOverlap(
          newStart: slotStart,
          newEnd: slotEnd,
          existingStart: existingStart,
          existingEnd: existingEnd,
        )) {
          return true;
        }
      }
      return false;
    }

    final hasValidSelection = _selectedTimeSlot != null &&
        availableSlots.contains(_selectedTimeSlot) &&
        !isSlotBlocked(_selectedTimeSlot!);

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
        title: Text(
          widget.appointmentToReschedule != null
              ? 'Modifier l\'horaire'
              : 'Choisir un créneau',
          style: const TextStyle(
            color: Colors.black,
            fontSize: 18,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Calendrier',
            icon: const Icon(
              Icons.calendar_today_outlined,
              color: Colors.black,
              size: 20,
            ),
            onPressed: _openNativeDatePicker,
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Récapitulatif minimaliste de la prestation sélectionnée
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.prestation.name,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: Colors.black,
                          letterSpacing: -0.5,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        widget.prestation.duration,
                        style: TextStyle(
                          fontSize: 14,
                          color: Colors.grey.shade500,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  widget.prestation.formattedPrice,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: Colors.black,
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, thickness: 0.5, color: Colors.grey.shade200),

          // EN HAUT : Sélecteur de date (Semaine glissante horizontale)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'DATE',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Colors.grey,
                    letterSpacing: 1.1,
                  ),
                ),
                Text(
                  DateFormat('MMMM yyyy', 'fr_FR')
                      .format(selectedDate)
                      .toUpperCase(),
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Colors.black,
                    letterSpacing: 0.8,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 82,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              scrollDirection: Axis.horizontal,
              itemCount: _upcomingDays.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, index) {
                final day = _upcomingDays[index];
                final isSelected = _isSameDay(day, selectedDate);
                final dayLabel = DateFormat('EEE', 'fr_FR')
                    .format(day)
                    .replaceAll('.', '')
                    .toUpperCase();

                return GestureDetector(
                  onTap: () {
                    ref.read(selectedDateProvider.notifier).setDate(day);
                    setState(() {
                      _selectedTimeSlot = null;
                    });
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    width: 60,
                    decoration: BoxDecoration(
                      color: isSelected ? Colors.black : Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color:
                            isSelected ? Colors.black : Colors.grey.shade200,
                        width: 1,
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          dayLabel,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: isSelected
                                ? Colors.grey.shade400
                                : Colors.grey.shade500,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${day.day}',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: isSelected ? Colors.white : Colors.black,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),

          const SizedBox(height: 28),
          Divider(height: 1, thickness: 0.5, color: Colors.grey.shade200),

          // AU CENTRE : Grille Wrap des créneaux horaires disponibles
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'CRÉNEAUX DISPONIBLES',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Colors.grey,
                          letterSpacing: 1.1,
                        ),
                      ),
                      if (blockingAppointmentsAsync.isLoading ||
                          barberAsync.isLoading)
                        const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.5,
                            color: Colors.black,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (availableSlots.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 48),
                      child: Center(
                        child: Text(
                          (isToday && rawSlots.isNotEmpty)
                              ? 'Plus aucun créneau disponible aujourd\'hui'
                              : 'Salon fermé ce jour',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                            color: Colors.grey.shade500,
                          ),
                        ),
                      ),
                    )
                  else
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: availableSlots.asMap().entries.map((entry) {
                        final index = entry.key;
                        final slot = entry.value;
                        final isBooked = isSlotBlocked(slot);
                        final isSelected =
                            !isBooked && _selectedTimeSlot == slot;
                        final effectiveWidth =
                            MediaQuery.of(context).size.width.clamp(0.0, 600.0);
                        final itemWidth = (effectiveWidth - 48 - 24) / 3;

                        return TweenAnimationBuilder<double>(
                          key: ValueKey(
                            '${selectedDate.millisecondsSinceEpoch}_$slot',
                          ),
                          tween: Tween<double>(begin: 0.0, end: 1.0),
                          duration: Duration(
                            milliseconds: 350 + (index * 25).clamp(0, 300),
                          ),
                          curve: Curves.easeOutCubic,
                          builder: (context, value, child) {
                            return Opacity(
                              opacity: value,
                              child: Transform.translate(
                                offset: Offset(0, (1.0 - value) * 14.0),
                                child: child,
                              ),
                            );
                          },
                          child: GestureDetector(
                            onTap: isBooked
                                ? null
                                : () {
                                    setState(() {
                                      _selectedTimeSlot =
                                          isSelected ? null : slot;
                                    });
                                  },
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 150),
                              width: itemWidth,
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: isBooked
                                    ? Colors.grey.shade200
                                    : (isSelected ? Colors.black : Colors.white),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: isBooked
                                      ? Colors.grey.shade200
                                      : (isSelected
                                          ? Colors.black
                                          : Colors.grey.shade300),
                                  width: 1,
                                ),
                              ),
                              child: Text(
                                slot,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: isBooked
                                      ? FontWeight.w500
                                      : (isSelected
                                          ? FontWeight.w700
                                          : FontWeight.w500),
                                  color: isBooked
                                      ? Colors.grey.shade700
                                      : (isSelected
                                          ? Colors.white
                                          : Colors.black),
                                  letterSpacing: -0.2,
                                ),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),

      // ÉTAPE 3 : Grand bouton noir "Confirmer le rendez-vous" épinglé en bas au clic sur un créneau
      bottomNavigationBar: !hasValidSelection
          ? null
          : SafeArea(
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
                    onPressed: _isSubmitting ? null : _confirmAppointment,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.black,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: Colors.grey.shade300,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: _isSubmitting
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Text(
                            widget.appointmentToReschedule != null
                                ? 'Confirmer le nouvel horaire'
                                : 'Confirmer le rendez-vous',
                            style: const TextStyle(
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
