import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../models/appointment_model.dart';
import '../models/prestation_model.dart';
import '../models/review_model.dart';
import '../providers/barber_provider.dart';
import '../providers/booking_provider.dart';
import '../providers/review_provider.dart';
import '../repositories/auth_repository.dart';
import '../utils/time_utils.dart';
import 'schedule_settings_screen.dart';
import 'slot_selection_screen.dart';

bool _isAppointmentCancelled(AppointmentModel appointment) {
  final normalized = appointment.status.toLowerCase().trim();
  return normalized == 'cancelled' || normalized == 'annulé';
}

bool _isAppointmentBlocked(AppointmentModel appointment) {
  return appointment.status.toLowerCase().trim() == 'blocked';
}

String _statusLabel(String status) {
  switch (status.toLowerCase().trim()) {
    case 'blocked':
      return 'Pause';
    case 'cancelled':
    case 'annulé':
      return 'Annulé';
    case 'confirmed':
    case 'confirmé':
      return 'Confirmé';
    case 'pending':
    case 'en attente':
    default:
      return 'En attente';
  }
}

String _formatAppointmentPrice(double price) {
  if (price == price.roundToDouble()) {
    return '${price.toInt()} €';
  }
  return '${price.toStringAsFixed(2)} €';
}

String _capitalize(String value) {
  if (value.isEmpty) return value;
  return value[0].toUpperCase() + value.substring(1);
}

/// Fonction stricte de comparaison de deux dates (ignore l'heure, la minute et la seconde)
bool isSameDay(DateTime a, DateTime b) {
  final localA = a.toLocal();
  final localB = b.toLocal();
  return (localA.year == localB.year &&
          localA.month == localB.month &&
          localA.day == localB.day) ||
      (a.year == b.year && a.month == b.month && a.day == b.day);
}

/// Notifier conservant la date sélectionnée dans l'agenda
class AgendaSelectedDateNotifier extends Notifier<DateTime> {
  @override
  DateTime build() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  @override
  set state(DateTime value) {
    super.state = DateTime(value.year, value.month, value.day);
  }

  void setDate(DateTime date) {
    state = DateTime(date.year, date.month, date.day);
  }
}

final agendaSelectedDateProvider =
    NotifierProvider<AgendaSelectedDateNotifier, DateTime>(() {
  return AgendaSelectedDateNotifier();
});

/// StreamProvider qui écoute la collection `appointments`
/// et filtre STRICTEMENT selon le jour sélectionné (`agendaSelectedDateProvider`)
/// et le rôle de l'utilisateur (`clientId`, `coiffeurId`, ou tout pour `admin`).
final agendaAppointmentsProvider = StreamProvider<List<AppointmentModel>>((ref) {
  final selectedDate = ref.watch(agendaSelectedDateProvider);
  final userModel = ref.watch(userModelProvider).value;
  final authUid = FirebaseAuth.instance.currentUser?.uid ??
      ref.watch(authStateChangesProvider).value?.uid ??
      '';
  if (userModel == null && authUid.isEmpty) {
    return Stream.value([]);
  }

  final userId =
      (userModel != null && userModel.id.isNotEmpty) ? userModel.id : authUid;
  if (userId.isEmpty) {
    return Stream.value([]);
  }

  final role = (userModel?.role ?? 'client').toLowerCase().trim();
  final activeSalon = ref.watch(activeSalonProvider);
  final activeSalonId =
      (userModel?.activeSalonId?.trim().isNotEmpty == true)
          ? userModel!.activeSalonId!.trim()
          : (activeSalon?.id.trim() ?? '');

  final Query<Map<String, dynamic>> query;
  if (role == 'admin') {
    query = FirebaseFirestore.instance.collection('appointments');
  } else if (role == 'coiffeur' || role == 'pro') {
    query = activeSalonId.isNotEmpty
        ? FirebaseFirestore.instance
            .collection('appointments')
            .where('coiffeurId', isEqualTo: userId)
            .where('salonId', isEqualTo: activeSalonId)
        : FirebaseFirestore.instance
            .collection('appointments')
            .where('coiffeurId', isEqualTo: userId);
  } else {
    query = FirebaseFirestore.instance
        .collection('appointments')
        .where('clientId', isEqualTo: userId);
  }

  return query.snapshots().map((snapshot) {
    final allAppointments = snapshot.docs.map((doc) {
      return AppointmentModel.fromMap({
        ...doc.data(),
        'id': doc.id,
      });
    }).toList();

    for (final appt in allAppointments) {
      print(
        '[AGENDA DEBUG] RDV date: ${appt.date} | selectedDate: $selectedDate | Match: ${appt.date.year == selectedDate.year && appt.date.month == selectedDate.month && appt.date.day == selectedDate.day}',
      );
    }

    final appointments = allAppointments
        .where((appt) =>
            appt.date.year == selectedDate.year &&
            appt.date.month == selectedDate.month &&
            appt.date.day == selectedDate.day)
        .toList();

    appointments.sort((a, b) {
      final dateCmp = a.date.compareTo(b.date);
      if (dateCmp != 0) return dateCmp;
      return a.timeSlot.compareTo(b.timeSlot);
    });

    return appointments;
  });
});

/// Écoute les `time_blocks` du coiffeur si présents dans Firestore,
/// avec repli sur les créneaux standards du MVP.
final coiffeurTimeBlocksProvider =
    StreamProvider.family<List<String>, String>((ref, coiffeurId) {
  if (coiffeurId.isEmpty) {
    return Stream.value(_defaultTimeBlocks);
  }

  return FirebaseFirestore.instance
      .collection('time_blocks')
      .where('coiffeurId', isEqualTo: coiffeurId)
      .snapshots()
      .map((snapshot) {
    if (snapshot.docs.isEmpty) {
      return _defaultTimeBlocks;
    }

    final blocks = snapshot.docs
        .map((doc) {
          final data = doc.data();
          return (data['startTime'] ?? data['timeSlot'] ?? data['time'] ?? '')
              .toString()
              .trim();
        })
        .where((slot) => slot.isNotEmpty)
        .toSet()
        .toList()
      ..sort();

    return blocks.isEmpty ? _defaultTimeBlocks : blocks;
  });
});

const List<String> _defaultTimeBlocks = [
  '09:00',
  '09:30',
  '10:00',
  '10:30',
  '11:00',
  '11:30',
  '12:00',
  '14:00',
  '14:30',
  '15:00',
  '15:30',
  '16:00',
  '16:30',
  '17:00',
  '17:30',
  '18:00',
];

final _clientNameProvider =
    FutureProvider.family<String, String>((ref, clientId) async {
  if (clientId.isEmpty) return 'Client';
  try {
    final doc = await FirebaseFirestore.instance
        .collection('users')
        .doc(clientId)
        .get();
    if (doc.exists && doc.data() != null) {
      final data = doc.data()!;
      final displayName = (data['displayName'] ?? '').toString().trim();
      if (displayName.isNotEmpty) return displayName;

      final fullName = [
        (data['firstName'] ?? '').toString().trim(),
        (data['lastName'] ?? '').toString().trim(),
      ].where((s) => s.isNotEmpty).join(' ');
      if (fullName.isNotEmpty) return fullName;

      final email = (data['email'] ?? '').toString().trim();
      if (email.isNotEmpty) return email;
    }
  } catch (_) {}
  final shortId = clientId.length > 5 ? clientId.substring(0, 5) : clientId;
  return 'Client #$shortId';
});

final _serviceNameProvider =
    FutureProvider.family<String, String>((ref, serviceId) async {
  if (serviceId.isEmpty) return 'Prestation';
  try {
    final doc = await FirebaseFirestore.instance
        .collection('prestations')
        .doc(serviceId)
        .get();
    if (doc.exists && doc.data() != null) {
      final data = doc.data()!;
      final name = (data['name'] ?? data['nom'] ?? data['title'] ?? '')
          .toString()
          .trim();
      if (name.isNotEmpty) return name;
    }
  } catch (_) {}
  return 'Prestation';
});

void _showAppointmentDetailsBottomSheet(
  BuildContext context,
  AppointmentModel appointment,
) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) => Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(sheetContext).viewInsets.bottom,
      ),
      child: _AppointmentDetailsBottomSheet(appointment: appointment),
    ),
  );
}

class AgendaScreen extends ConsumerWidget {
  const AgendaScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userModelAsync = ref.watch(userModelProvider);

    return Scaffold(
      backgroundColor: Colors.white,
      body: userModelAsync.when(
        loading: () => const Center(
          child: CircularProgressIndicator(
            color: Colors.black,
            strokeWidth: 2,
          ),
        ),
        error: (error, _) => Center(
          child: Text(
            'Erreur de chargement du profil.',
            style: TextStyle(color: Colors.grey.shade600),
          ),
        ),
        data: (userModel) {
          final authUid = FirebaseAuth.instance.currentUser?.uid ??
              ref.watch(authStateChangesProvider).value?.uid ??
              '';
          if (userModel == null) {
            if (authUid.isNotEmpty) {
              return const Center(
                child: CircularProgressIndicator(
                  color: Colors.black,
                  strokeWidth: 2,
                ),
              );
            }
            return Center(
              child: Text(
                'Utilisateur non connecté.',
                style: TextStyle(color: Colors.grey.shade600),
              ),
            );
          }

          final role = userModel.role.toLowerCase().trim();
          if (role == 'coiffeur' || role == 'pro' || role == 'admin') {
            final coiffeurId =
                userModel.id.isNotEmpty ? userModel.id : authUid;
            return _CoiffeurAgendaView(
              coiffeurId: role == 'admin' ? '' : coiffeurId,
            );
          }
          return const _ClientAgendaView();
        },
      ),
    );
  }
}

class _ClientAgendaView extends ConsumerStatefulWidget {
  const _ClientAgendaView();

  @override
  ConsumerState<_ClientAgendaView> createState() => _ClientAgendaViewState();
}

class _ClientAgendaViewState extends ConsumerState<_ClientAgendaView> {
  late final List<DateTime> _daysStrip;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    _daysStrip = List.generate(
      14,
      (index) => today.add(Duration(days: index)),
    );
  }

  Future<void> _pickDate(DateTime currentDate) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: currentDate,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 1),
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
      ref.read(agendaSelectedDateProvider.notifier).state =
          DateTime(picked.year, picked.month, picked.day);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedDate = ref.watch(agendaSelectedDateProvider);
    final appointmentsAsync = ref.watch(agendaAppointmentsProvider);

    final formattedSelectedDay = _capitalize(
      DateFormat('EEEE d MMMM', 'fr_FR').format(selectedDate),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // En-tête : Titre & Sélecteur DatePicker
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 16, 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Mes rendez-vous',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: Colors.black,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    formattedSelectedDay,
                    style: TextStyle(
                      fontSize: 14,
                      color: Colors.grey.shade600,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Jour précédent',
                    onPressed: () {
                      ref.read(agendaSelectedDateProvider.notifier).state =
                          selectedDate.subtract(const Duration(days: 1));
                    },
                    icon: const Icon(
                      Icons.chevron_left,
                      color: Colors.black,
                      size: 22,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Choisir une date',
                    icon: const Icon(
                      Icons.calendar_today_outlined,
                      color: Colors.black,
                      size: 20,
                    ),
                    onPressed: () => _pickDate(selectedDate),
                  ),
                  IconButton(
                    tooltip: 'Jour suivant',
                    onPressed: () {
                      ref.read(agendaSelectedDateProvider.notifier).state =
                          selectedDate.add(const Duration(days: 1));
                    },
                    icon: const Icon(
                      Icons.chevron_right,
                      color: Colors.black,
                      size: 22,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        // Calendrier horizontal des 14 prochains jours
        SizedBox(
          height: 76,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            scrollDirection: Axis.horizontal,
            itemCount: _daysStrip.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final day = _daysStrip[index];
              final isSelected = isSameDay(day, selectedDate);
              final dayShort = DateFormat('EEE', 'fr_FR')
                  .format(day)
                  .replaceAll('.', '')
                  .toUpperCase();

              return GestureDetector(
                onTap: () {
                  ref.read(agendaSelectedDateProvider.notifier).state = day;
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  width: 56,
                  decoration: BoxDecoration(
                    color: isSelected ? Colors.black : Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isSelected ? Colors.black : Colors.grey.shade200,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        dayShort,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: isSelected
                              ? Colors.grey.shade400
                              : Colors.grey.shade500,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${day.day}',
                        style: TextStyle(
                          fontSize: 17,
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
        const SizedBox(height: 16),
        Divider(height: 1, thickness: 0.5, color: Colors.grey.shade200),

        // Liste filtrée STRICTEMENT sur le jour sélectionné écoutée via Riverpod
        Expanded(
          child: appointmentsAsync.when(
            loading: () => const Center(
              child: CircularProgressIndicator(
                color: Colors.black,
                strokeWidth: 2,
              ),
            ),
            error: (error, _) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24.0),
                child: Text(
                  'Impossible de charger les rendez-vous.\n$error',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey.shade600),
                ),
              ),
            ),
            data: (dayAppointments) {
              if (dayAppointments.isEmpty) {
                return Center(
                  child: Text(
                    'Aucun rendez-vous pour ce jour.',
                    style: TextStyle(
                      fontSize: 15,
                      color: Colors.grey.shade500,
                    ),
                  ),
                );
              }

              return ListView.separated(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 20,
                ),
                itemCount: dayAppointments.length,
                separatorBuilder: (_, _) => const SizedBox(height: 14),
                itemBuilder: (context, index) {
                  final appointment = dayAppointments[index];
                  final isCancelled = _isAppointmentCancelled(appointment);
                  final formattedDate = _capitalize(
                    DateFormat('EEEE d MMMM yyyy', 'fr_FR')
                        .format(appointment.date),
                  );
                  final salonName = appointment.coiffeurName.trim().isNotEmpty
                      ? appointment.coiffeurName.trim()
                      : 'Salon Sniplink';

                  return GestureDetector(
                    onTap: () => _showAppointmentDetailsBottomSheet(
                      context,
                      appointment,
                    ),
                    child: Opacity(
                      opacity: isCancelled ? 0.5 : 1.0,
                      child: Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: isCancelled
                              ? Colors.grey.shade50
                              : Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isCancelled
                                ? Colors.grey.shade300
                                : Colors.grey.shade200,
                            width: 1,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment:
                                  MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    formattedDate,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.grey.shade600,
                                      decoration: isCancelled
                                          ? TextDecoration.lineThrough
                                          : null,
                                    ),
                                  ),
                                ),
                                if (isCancelled) ...[
                                  const _CancelledBadge(),
                                  const SizedBox(width: 8),
                                ],
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isCancelled
                                        ? Colors.grey.shade300
                                        : Colors.black,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    appointment.timeSlot,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: isCancelled
                                          ? Colors.grey.shade700
                                          : Colors.white,
                                      decoration: isCancelled
                                          ? TextDecoration.lineThrough
                                          : null,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            Text(
                              salonName,
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: isCancelled
                                    ? Colors.grey.shade600
                                    : Colors.black,
                                letterSpacing: -0.4,
                                decoration: isCancelled
                                    ? TextDecoration.lineThrough
                                    : null,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              mainAxisAlignment:
                                  MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: _PrestationLabel(
                                    appointment: appointment,
                                    style: TextStyle(
                                      fontSize: 15,
                                      color: Colors.grey.shade700,
                                      fontWeight: FontWeight.w500,
                                      decoration: isCancelled
                                          ? TextDecoration.lineThrough
                                          : null,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Text(
                                  _formatAppointmentPrice(appointment.price),
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: isCancelled
                                        ? Colors.grey.shade600
                                        : Colors.black,
                                    decoration: isCancelled
                                        ? TextDecoration.lineThrough
                                        : null,
                                  ),
                                ),
                              ],
                            ),
                            if (!isCancelled &&
                                !_isAppointmentBlocked(appointment) &&
                                (appointment.status.toLowerCase().trim() ==
                                        'completed' ||
                                    appointment.status.toLowerCase().trim() ==
                                        'terminé' ||
                                    appointment.date
                                        .isBefore(DateTime.now()))) ...[
                              const SizedBox(height: 14),
                              Divider(
                                height: 1,
                                thickness: 0.5,
                                color: Colors.grey.shade200,
                              ),
                              const SizedBox(height: 12),
                              _AppointmentReviewSection(
                                appointment: appointment,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _CoiffeurAgendaView extends ConsumerStatefulWidget {
  final String coiffeurId;

  const _CoiffeurAgendaView({
    required this.coiffeurId,
  });

  @override
  ConsumerState<_CoiffeurAgendaView> createState() =>
      _CoiffeurAgendaViewState();
}

class _CoiffeurAgendaViewState extends ConsumerState<_CoiffeurAgendaView> {
  late final List<DateTime> _daysStrip;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    _daysStrip = List.generate(
      14,
      (index) => today.add(Duration(days: index)),
    );
  }

  Future<void> _pickDate(DateTime currentDate) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: currentDate,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 1),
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
      ref.read(agendaSelectedDateProvider.notifier).state =
          DateTime(picked.year, picked.month, picked.day);
    }
  }

  String _capitalizeLocal(String value) {
    if (value.isEmpty) return value;
    return value[0].toUpperCase() + value.substring(1);
  }

  void _showBlockSlotBottomSheet(
    DateTime selectedDate,
    List<String> timelineSlots,
    List<AppointmentModel> dayAppointments,
  ) {
    final userModel = ref.read(userModelProvider).value;
    final authUid = ref.read(authStateChangesProvider).value?.uid ?? '';
    final targetCoiffeurId = widget.coiffeurId.isNotEmpty
        ? widget.coiffeurId
        : (userModel?.id.isNotEmpty == true ? userModel!.id : authUid);

    final occupiedSlots = dayAppointments
        .where((app) => !_isAppointmentCancelled(app))
        .map((app) => app.timeSlot.trim())
        .toSet();

    final formattedDate = _capitalizeLocal(
      DateFormat('EEEE d MMMM', 'fr_FR').format(selectedDate),
    );

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(sheetContext).size.height * 0.75,
          ),
          child: Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
            ),
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 20),
                        decoration: BoxDecoration(
                          color: Colors.grey.shade300,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const Text(
                      'Bloquer une pause',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: Colors.black,
                        letterSpacing: -0.4,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      formattedDate,
                      style: TextStyle(
                        fontSize: 14,
                        color: Colors.grey.shade600,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: timelineSlots.map((slot) {
                        final isOccupied = occupiedSlots.contains(slot);
                        final itemWidth =
                            (MediaQuery.of(sheetContext).size.width - 48 - 30) /
                                4;

                        return GestureDetector(
                          onTap: isOccupied
                              ? null
                              : () async {
                                  Navigator.of(sheetContext).pop();
                                  final userModel =
                                      ref.read(userModelProvider).value;
                                  final activeSalon =
                                      ref.read(activeSalonProvider);
                                  final activeSalonId = (userModel
                                              ?.activeSalonId
                                              ?.trim()
                                              .isNotEmpty ==
                                          true)
                                      ? userModel!.activeSalonId!.trim()
                                      : (activeSalon?.id.trim() ?? '');
                                  await ref
                                      .read(bookingProvider.notifier)
                                      .blockTimeSlot(
                                        selectedDate,
                                        slot,
                                        targetCoiffeurId,
                                        salonId: activeSalonId,
                                      );
                                  if (!mounted) return;
                                  final state = ref.read(bookingProvider);
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        state.hasError
                                            ? 'Erreur : ${state.error}'
                                            : 'Pause bloquée à $slot.',
                                        style: const TextStyle(
                                            color: Colors.white),
                                      ),
                                      backgroundColor: state.hasError
                                          ? Colors.red.shade800
                                          : Colors.black,
                                      behavior: SnackBarBehavior.floating,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      margin: const EdgeInsets.all(16),
                                    ),
                                  );
                                },
                          child: Container(
                            width: itemWidth,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: isOccupied
                                  ? Colors.grey.shade200
                                  : Colors.white,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: isOccupied
                                    ? Colors.grey.shade200
                                    : Colors.black,
                                width: 1,
                              ),
                            ),
                            child: Text(
                              slot,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: isOccupied
                                    ? Colors.grey.shade500
                                    : Colors.black,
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
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final selectedDate = ref.watch(agendaSelectedDateProvider);
    final userModel = ref.watch(userModelProvider).value;
    final activeSalon = ref.watch(activeSalonProvider);
    final activeSalonId =
        (userModel?.activeSalonId?.trim().isNotEmpty == true)
            ? userModel!.activeSalonId!.trim()
            : (activeSalon?.id.trim() ?? '');
    final appointmentsAsync = ref.watch(agendaAppointmentsProvider);

    final formattedSelectedDay = _capitalize(
      DateFormat('EEEE d MMMM', 'fr_FR').format(selectedDate),
    );

    return Scaffold(
      backgroundColor: Colors.white,
      floatingActionButton: FloatingActionButton(
        onPressed: () {
          final dayAppointments = appointmentsAsync.value ?? [];
          final baseBlocks = userModel != null && userModel.isPro
              ? generateTimeSlotsForDay(
                  date: selectedDate,
                  duration: userModel.slotDuration,
                  weeklySchedule: userModel.scheduleForSalon(activeSalonId),
                  defaultOpenTime: userModel.openTime,
                  defaultCloseTime: userModel.closeTime,
                  defaultClosedDays: userModel.closedDays,
                )
              : (ref.read(coiffeurTimeBlocksProvider(widget.coiffeurId)).value ??
                  _defaultTimeBlocks);
          final timelineSlots = <String>{
            ...baseBlocks,
            ...dayAppointments
                .map((app) => app.timeSlot.trim())
                .where((slot) => slot.isNotEmpty),
          }.toList()
            ..sort();
          _showBlockSlotBottomSheet(selectedDate, timelineSlots, dayAppointments);
        },
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 2,
        tooltip: 'Bloquer une pause',
        child: const Icon(Icons.pause_rounded),
      ),
      body: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // En haut : sélecteur pour changer de jour
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 16, 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Planning du jour',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        color: Colors.black,
                        letterSpacing: -0.6,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      formattedSelectedDay,
                      style: TextStyle(
                        fontSize: 14,
                        color: Colors.grey.shade600,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Jour précédent',
                    onPressed: () {
                      ref.read(agendaSelectedDateProvider.notifier).state =
                          selectedDate.subtract(const Duration(days: 1));
                    },
                    icon: const Icon(
                      Icons.chevron_left,
                      color: Colors.black,
                      size: 22,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Choisir une date',
                    onPressed: () => _pickDate(selectedDate),
                    icon: const Icon(
                      Icons.calendar_today_outlined,
                      color: Colors.black,
                      size: 19,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Jour suivant',
                    onPressed: () {
                      ref.read(agendaSelectedDateProvider.notifier).state =
                          selectedDate.add(const Duration(days: 1));
                    },
                    icon: const Icon(
                      Icons.chevron_right,
                      color: Colors.black,
                      size: 22,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Horaires du salon',
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const ScheduleSettingsScreen(),
                        ),
                      );
                    },
                    icon: const Icon(
                      Icons.settings_outlined,
                      color: Colors.black,
                      size: 20,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        SizedBox(
          height: 76,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            scrollDirection: Axis.horizontal,
            itemCount: _daysStrip.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final day = _daysStrip[index];
              final isSelected = isSameDay(day, selectedDate);
              final dayShort = DateFormat('EEE', 'fr_FR')
                  .format(day)
                  .replaceAll('.', '')
                  .toUpperCase();

              return GestureDetector(
                onTap: () {
                  ref.read(agendaSelectedDateProvider.notifier).state = day;
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  width: 56,
                  decoration: BoxDecoration(
                    color: isSelected ? Colors.black : Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isSelected ? Colors.black : Colors.grey.shade200,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        dayShort,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: isSelected
                              ? Colors.grey.shade400
                              : Colors.grey.shade500,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${day.day}',
                        style: TextStyle(
                          fontSize: 17,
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
        const SizedBox(height: 16),
        Divider(height: 1, thickness: 0.5, color: Colors.grey.shade200),

        // En dessous : timeline chronologique basée sur les time_blocks écoutée via Riverpod
        Expanded(
          child: appointmentsAsync.when(
            loading: () => const Center(
              child: CircularProgressIndicator(
                color: Colors.black,
                strokeWidth: 2,
              ),
            ),
            error: (error, _) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24.0),
                child: Text(
                  'Impossible de charger l\'agenda.\n$error',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey.shade600),
                ),
              ),
            ),
            data: (dayAppointments) {
              final baseBlocks = userModel != null && userModel.isPro
                  ? generateTimeSlotsForDay(
                      date: selectedDate,
                      duration: userModel.slotDuration,
                      weeklySchedule:
                          userModel.scheduleForSalon(activeSalonId),
                      defaultOpenTime: userModel.openTime,
                      defaultCloseTime: userModel.closeTime,
                      defaultClosedDays: userModel.closedDays,
                    )
                  : (ref.watch(coiffeurTimeBlocksProvider(widget.coiffeurId)).value ??
                      _defaultTimeBlocks);
              final timelineSlots = <String>{
                ...baseBlocks,
                ...dayAppointments
                    .map((app) => app.timeSlot.trim())
                    .where((slot) => slot.isNotEmpty),
              }.toList()
                ..sort();

              if (timelineSlots.isEmpty) {
                return Center(
                  child: Text(
                    'Salon fermé ce jour',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: Colors.grey.shade500,
                    ),
                  ),
                );
              }

              return ListView.builder(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
                itemCount: timelineSlots.length,
                itemBuilder: (context, index) {
                  final slot = timelineSlots[index];
                  final slotAppointments = dayAppointments
                      .where((app) => app.timeSlot.trim() == slot)
                      .toList();
                  final isLast = index == timelineSlots.length - 1;
                  final hasAnyAppointment = slotAppointments.isNotEmpty;
                  final hasActiveAppointment = slotAppointments
                      .any((app) => !_isAppointmentCancelled(app));

                  return IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Heure du créneau
                        SizedBox(
                          width: 52,
                          child: Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              slot,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: hasActiveAppointment
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: hasActiveAppointment
                                    ? Colors.black
                                    : Colors.grey.shade400,
                              ),
                            ),
                          ),
                        ),
                        // Ligne de timeline
                        SizedBox(
                          width: 24,
                          child: Column(
                            children: [
                              Container(
                                margin: const EdgeInsets.only(top: 5),
                                width: hasActiveAppointment ? 10 : 8,
                                height: hasActiveAppointment ? 10 : 8,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: hasActiveAppointment
                                      ? Colors.black
                                      : Colors.white,
                                  border: Border.all(
                                    color: hasActiveAppointment
                                        ? Colors.black
                                        : Colors.grey.shade300,
                                    width: 1.5,
                                  ),
                                ),
                              ),
                              if (!isLast)
                                Expanded(
                                  child: Container(
                                    width: 1,
                                    margin: const EdgeInsets.symmetric(vertical: 4),
                                    color: Colors.grey.shade200,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        // Contenu du créneau
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: hasAnyAppointment
                                ? Column(
                                    children: [
                                      ...slotAppointments.map(
                                        (appointment) => _BookedTimelineCard(
                                          appointment: appointment,
                                        ),
                                      ),
                                      if (!hasActiveAppointment)
                                        Container(
                                          width: double.infinity,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 14,
                                            vertical: 8,
                                          ),
                                          decoration: BoxDecoration(
                                            borderRadius: BorderRadius.circular(8),
                                            border: Border.all(
                                              color: Colors.grey.shade100,
                                            ),
                                          ),
                                          child: Text(
                                            'Créneau libéré · Disponible',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: Colors.grey.shade400,
                                            ),
                                          ),
                                        ),
                                    ],
                                  )
                                : Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 10,
                                    ),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: Colors.grey.shade100,
                                      ),
                                    ),
                                    child: Text(
                                      'Disponible',
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: Colors.grey.shade400,
                                        fontWeight: FontWeight.w400,
                                      ),
                                    ),
                                  ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    ),
    );
  }
}

class _BookedTimelineCard extends ConsumerWidget {
  final AppointmentModel appointment;

  const _BookedTimelineCard({required this.appointment});

  Future<void> _confirmUnblock(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text(
          'Débloquer ce créneau ?',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: Colors.black,
          ),
        ),
        content: Text(
          'Le créneau de ${appointment.timeSlot} redeviendra disponible à la réservation.',
          style: TextStyle(color: Colors.grey.shade700, fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(
              'Annuler',
              style: TextStyle(
                color: Colors.grey.shade700,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text(
              'Débloquer',
              style: TextStyle(
                color: Colors.black,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    await ref.read(bookingProvider.notifier).unblockTimeSlot(appointment.id);
    if (!context.mounted) return;

    final state = ref.read(bookingProvider);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          state.hasError
              ? 'Erreur : ${state.error}'
              : 'Créneau ${appointment.timeSlot} débloqué.',
          style: const TextStyle(color: Colors.white),
        ),
        backgroundColor: state.hasError ? Colors.red.shade800 : Colors.black,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        margin: const EdgeInsets.all(16),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isBlocked = _isAppointmentBlocked(appointment);
    if (isBlocked) {
      return GestureDetector(
        onTap: () => _confirmUnblock(context, ref),
        child: Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            color: Colors.grey.shade200,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: Colors.grey.shade300,
              width: 1,
            ),
          ),
          child: Row(
            children: [
              Icon(
                Icons.pause_circle_outline,
                size: 18,
                color: Colors.grey.shade700,
              ),
              const SizedBox(width: 8),
              Text(
                'Pause indisponible',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: Colors.grey.shade700,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final isCancelled = _isAppointmentCancelled(appointment);

    return GestureDetector(
      onTap: () => _showAppointmentDetailsBottomSheet(context, appointment),
      child: Opacity(
        opacity: isCancelled ? 0.5 : 1.0,
        child: Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: isCancelled ? Colors.grey.shade50 : Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isCancelled ? Colors.grey.shade300 : Colors.black,
              width: 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: _ClientNameLabel(
                      appointment: appointment,
                      isCancelled: isCancelled,
                    ),
                  ),
                  if (isCancelled) const _CancelledBadge(),
                ],
              ),
              const SizedBox(height: 4),
              _PrestationLabel(
                appointment: appointment,
                style: TextStyle(
                  fontSize: 14,
                  color: Colors.grey.shade600,
                  fontWeight: FontWeight.w500,
                  decoration: isCancelled ? TextDecoration.lineThrough : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AppointmentDetailsBottomSheet extends ConsumerStatefulWidget {
  final AppointmentModel appointment;

  const _AppointmentDetailsBottomSheet({required this.appointment});

  @override
  ConsumerState<_AppointmentDetailsBottomSheet> createState() =>
      _AppointmentDetailsBottomSheetState();
}

class _AppointmentDetailsBottomSheetState
    extends ConsumerState<_AppointmentDetailsBottomSheet> {
  late final TextEditingController _noteController;
  bool _isProcessing = false;
  bool _isSavingNote = false;

  @override
  void initState() {
    super.initState();
    _noteController = TextEditingController(
      text: widget.appointment.note ?? widget.appointment.description ?? '',
    );
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _handleSaveNote() async {
    if (_isSavingNote) return;
    setState(() => _isSavingNote = true);

    await ref.read(bookingProvider.notifier).updateAppointmentNote(
          widget.appointment.id,
          _noteController.text.trim(),
        );

    if (!mounted) return;
    setState(() => _isSavingNote = false);

    final bookingState = ref.read(bookingProvider);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          bookingState.hasError
              ? 'Erreur lors de l\'enregistrement : ${bookingState.error}'
              : 'Note enregistrée.',
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w500,
          ),
        ),
        backgroundColor:
            bookingState.hasError ? Colors.red.shade800 : Colors.black,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        margin: const EdgeInsets.all(16),
      ),
    );
  }

  Future<void> _handleCancel() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text(
          'Êtes-vous sûr ?',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: Colors.black,
          ),
        ),
        content: Text(
          'Ce rendez-vous sera annulé et le créneau de ${widget.appointment.timeSlot} sera immédiatement libéré.',
          style: TextStyle(color: Colors.grey.shade700, fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(
              'Retour',
              style: TextStyle(
                color: Colors.grey.shade700,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              'Oui, annuler',
              style: TextStyle(
                color: Colors.red.shade700,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _isProcessing = true);
    await ref
        .read(bookingProvider.notifier)
        .cancelAppointment(widget.appointment.id);

    if (!mounted) return;
    final bookingState = ref.read(bookingProvider);

    if (bookingState.hasError) {
      setState(() => _isProcessing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erreur lors de l\'annulation : ${bookingState.error}'),
          backgroundColor: Colors.red.shade800,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text(
          'Rendez-vous annulé.',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w500),
        ),
        backgroundColor: Colors.black,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        margin: const EdgeInsets.all(16),
      ),
    );
  }

  void _handleReschedule(String resolvedServiceName) {
    final app = widget.appointment;
    final prestation = PrestationModel(
      id: app.serviceId ?? '',
      name: resolvedServiceName,
      duration: '30 min',
      price: app.price,
      coiffeurId: app.coiffeurId,
    );

    final navigator = Navigator.of(context);
    navigator.pop();
    navigator.push(
      MaterialPageRoute(
        builder: (_) => SlotSelectionScreen(
          prestation: prestation,
          coiffeurId: app.coiffeurId,
          coiffeurName: app.coiffeurName,
          appointmentToReschedule: app,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.appointment;
    final isCancelled = _isAppointmentCancelled(app);
    final userModel = ref.watch(userModelProvider).value;
    final authUid = ref.watch(authStateChangesProvider).value?.uid ?? '';
    final currentUserId =
        (userModel?.id.isNotEmpty == true) ? userModel!.id : authUid;
    final role = userModel?.role.toLowerCase().trim() ?? 'client';

    // RBAC : le client ne peut modifier/annuler que SES propres RDV ;
    // le coiffeur gère son agenda et l'admin a tous les droits.
    final isAdmin = role == 'admin';
    final isOwnerCoiffeur =
        role == 'coiffeur' && app.coiffeurId == currentUserId;
    final isOwnerClient =
        currentUserId.isNotEmpty && app.clientId == currentUserId;
    final canManage =
        !isCancelled && (isAdmin || isOwnerCoiffeur || isOwnerClient);

    final directServiceName = app.serviceName?.trim();
    final serviceId = app.serviceId?.trim() ?? '';
    final resolvedServiceName =
        (directServiceName != null && directServiceName.isNotEmpty)
            ? directServiceName
            : (serviceId.isNotEmpty
                ? (ref.watch(_serviceNameProvider(serviceId)).value ??
                    'Prestation')
                : 'Prestation');

    final formattedDate = _capitalize(
      DateFormat('EEEE d MMMM yyyy', 'fr_FR').format(app.date),
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 20),
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Détails du rendez-vous',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Colors.grey.shade500,
                    letterSpacing: 1.0,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: isCancelled
                        ? Colors.grey.shade200
                        : Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    _statusLabel(app.status),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: isCancelled ? Colors.grey.shade600 : Colors.black,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (isAdmin || isOwnerCoiffeur)
              _ClientNameLabel(
                appointment: app,
                isCancelled: isCancelled,
                fontSize: 22,
              )
            else
              Text(
                app.coiffeurName.trim().isNotEmpty
                    ? app.coiffeurName.trim()
                    : 'Salon Sniplink',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: isCancelled ? Colors.grey.shade600 : Colors.black,
                  letterSpacing: -0.5,
                  decoration: isCancelled ? TextDecoration.lineThrough : null,
                ),
              ),
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(
                  Icons.calendar_today_outlined,
                  size: 16,
                  color: Colors.grey.shade600,
                ),
                const SizedBox(width: 8),
                Text(
                  '$formattedDate · ${app.timeSlot}',
                  style: TextStyle(
                    fontSize: 15,
                    color: Colors.grey.shade700,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Divider(height: 1, thickness: 0.5, color: Colors.grey.shade200),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    resolvedServiceName,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: Colors.black,
                    ),
                  ),
                ),
                Text(
                  _formatAppointmentPrice(app.price),
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: Colors.black,
                  ),
                ),
              ],
            ),
            if (isAdmin || isOwnerCoiffeur) ...[
              const SizedBox(height: 24),
              TextField(
                controller: _noteController,
                minLines: 2,
                maxLines: 4,
                style: const TextStyle(
                  fontSize: 14,
                  color: Colors.black,
                ),
                decoration: InputDecoration(
                  labelText: 'Notes & Détails techniques',
                  hintText: 'Ex : Dégradé à blanc, allergie...',
                  labelStyle: TextStyle(
                    color: Colors.grey.shade700,
                    fontWeight: FontWeight.w600,
                  ),
                  hintStyle: TextStyle(color: Colors.grey.shade400),
                  filled: true,
                  fillColor: Colors.grey.shade50,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: Colors.grey.shade300),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: Colors.grey.shade300),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide:
                        const BorderSide(color: Colors.black, width: 1.2),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  onPressed: _isSavingNote ? null : _handleSaveNote,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.black,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: _isSavingNote
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text(
                          'Enregistrer la note',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
              ),
            ],
            if (canManage) ...[
              const SizedBox(height: 28),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: OutlinedButton(
                  onPressed: _isProcessing
                      ? null
                      : () => _handleReschedule(resolvedServiceName),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.black,
                    side: const BorderSide(color: Colors.black, width: 1.2),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: const Text(
                    'Modifier l\'horaire',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: TextButton(
                  onPressed: _isProcessing ? null : _handleCancel,
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.red.shade700,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: _isProcessing
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.red.shade700,
                          ),
                        )
                      : Text(
                          'Annuler ce rendez-vous',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: Colors.red.shade700,
                          ),
                        ),
                ),
              ),
            ],
          ],
        ),
        ),
      ),
    );
  }
}

class _CancelledBadge extends StatelessWidget {
  const _CancelledBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.grey.shade200,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        'Annulé',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: Colors.grey.shade700,
        ),
      ),
    );
  }
}

class _ClientNameLabel extends ConsumerWidget {
  final AppointmentModel appointment;
  final bool isCancelled;
  final double fontSize;

  const _ClientNameLabel({
    required this.appointment,
    this.isCancelled = false,
    this.fontSize = 15,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final directName = appointment.clientName?.trim();
    final style = TextStyle(
      fontSize: fontSize,
      fontWeight: FontWeight.w700,
      color: isCancelled ? Colors.grey.shade600 : Colors.black,
      decoration: isCancelled ? TextDecoration.lineThrough : null,
    );

    if (directName != null && directName.isNotEmpty) {
      return Text(directName, style: style);
    }

    final resolved = ref.watch(_clientNameProvider(appointment.clientId));
    final fallback = appointment.clientId.length > 5
        ? 'Client #${appointment.clientId.substring(0, 5)}'
        : 'Client #${appointment.clientId}';

    return Text(resolved.value ?? fallback, style: style);
  }
}

class _PrestationLabel extends ConsumerWidget {
  final AppointmentModel appointment;
  final TextStyle style;

  const _PrestationLabel({
    required this.appointment,
    required this.style,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final directName = appointment.serviceName?.trim();
    if (directName != null && directName.isNotEmpty) {
      return Text(directName, style: style);
    }

    final serviceId = appointment.serviceId?.trim() ?? '';
    if (serviceId.isEmpty) {
      return Text('Prestation', style: style);
    }

    final resolved = ref.watch(_serviceNameProvider(serviceId));
    return Text(resolved.value ?? 'Prestation', style: style);
  }
}

/// Section d'action sur une carte de rendez-vous passé / terminé côté Client :
/// affiche soit le bouton "Laisser un avis", soit le badge "Avis publié · ★ X".
class _AppointmentReviewSection extends ConsumerWidget {
  final AppointmentModel appointment;

  const _AppointmentReviewSection({
    required this.appointment,
  });

  void _openLeaveReviewBottomSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(sheetContext).viewInsets.bottom,
        ),
        child: _LeaveReviewBottomSheet(appointment: appointment),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reviewAsync = ref.watch(appointmentReviewProvider(appointment.id));

    return reviewAsync.when(
      loading: () => const SizedBox(
        height: 28,
        child: Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              color: Colors.black,
              strokeWidth: 1.5,
            ),
          ),
        ),
      ),
      error: (_, _) => const SizedBox.shrink(),
      data: (existingReview) {
        if (existingReview != null) {
          return Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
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
                    const Icon(
                      Icons.check_circle_outline,
                      size: 14,
                      color: Colors.black,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Avis publié · ★ ${existingReview.rating}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Colors.black,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        }

        return SizedBox(
          width: double.infinity,
          height: 40,
          child: OutlinedButton.icon(
            onPressed: () => _openLeaveReviewBottomSheet(context),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.black,
              side: const BorderSide(color: Colors.black, width: 1.1),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: const Icon(
              Icons.star_border_rounded,
              size: 18,
              color: Colors.black,
            ),
            label: const Text(
              'Laisser un avis',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: Colors.black,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// BottomSheet minimaliste permettant au Client de noter (1 à 5 étoiles) et commenter son RDV.
class _LeaveReviewBottomSheet extends ConsumerStatefulWidget {
  final AppointmentModel appointment;

  const _LeaveReviewBottomSheet({
    required this.appointment,
  });

  @override
  ConsumerState<_LeaveReviewBottomSheet> createState() =>
      _LeaveReviewBottomSheetState();
}

class _LeaveReviewBottomSheetState
    extends ConsumerState<_LeaveReviewBottomSheet> {
  final TextEditingController _commentController = TextEditingController();
  int _selectedRating = 5;
  bool _isSubmitting = false;

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  Future<void> _submitReview() async {
    if (_isSubmitting) return;
    FocusScope.of(context).unfocus();

    setState(() => _isSubmitting = true);

    try {
      final firestore = FirebaseFirestore.instance;
      final userModel = ref.read(userModelProvider).value;
      final currentUser = FirebaseAuth.instance.currentUser;

      final clientId = widget.appointment.clientId.trim().isNotEmpty
          ? widget.appointment.clientId.trim()
          : (userModel?.id ?? currentUser?.uid ?? '');

      final fullName =
          '${userModel?.firstName ?? ''} ${userModel?.lastName ?? ''}'.trim();
      final clientName =
          (widget.appointment.clientName?.trim().isNotEmpty == true)
              ? widget.appointment.clientName!.trim()
              : (userModel != null && userModel.displayName.trim().isNotEmpty
                  ? userModel.displayName.trim()
                  : (fullName.isNotEmpty
                      ? fullName
                      : (currentUser?.displayName?.trim().isNotEmpty == true
                          ? currentUser!.displayName!.trim()
                          : 'Client vérifié')));

      String resolvedSalonId = widget.appointment.salonId.trim();
      if (resolvedSalonId.isEmpty &&
          widget.appointment.coiffeurId.trim().isNotEmpty) {
        // Fallback pour les anciens RDV sans salonId : recherche du salon du coiffeur
        final salonSnap = await firestore
            .collection('salons')
            .where('ownerId', isEqualTo: widget.appointment.coiffeurId.trim())
            .limit(1)
            .get();
        if (salonSnap.docs.isNotEmpty) {
          resolvedSalonId = salonSnap.docs.first.id;
        }
      }

      final reviewId = widget.appointment.id;
      final review = ReviewModel(
        id: reviewId,
        salonId: resolvedSalonId,
        coiffeurId: widget.appointment.coiffeurId,
        clientId: clientId,
        clientName: clientName,
        appointmentId: reviewId,
        rating: _selectedRating,
        comment: _commentController.text.trim(),
        createdAt: DateTime.now(),
      );

      // Enregistre dans `reviews` avec l'ID égal à `appointment.id` pour empêcher tout doublon
      await firestore.collection('reviews').doc(reviewId).set(review.toMap());

      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Merci ! Votre avis a été publié.',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w600,
            ),
          ),
          backgroundColor: Colors.black,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erreur lors de la publication de l\'avis : $e'),
          backgroundColor: Colors.red.shade800,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final salonName = widget.appointment.coiffeurName.trim().isNotEmpty
        ? widget.appointment.coiffeurName.trim()
        : 'Votre rendez-vous';

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 22),
            const Text(
              'Laisser un avis',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: Colors.black,
                letterSpacing: -0.5,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              salonName,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                color: Colors.grey.shade600,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 24),

            // 5 étoiles interactives (noir mat quand sélectionnées, gris clair sinon)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(5, (index) {
                final starNumber = index + 1;
                final isSelected = starNumber <= _selectedRating;
                return GestureDetector(
                  onTap: () => setState(() => _selectedRating = starNumber),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Icon(
                      isSelected
                          ? Icons.star_rounded
                          : Icons.star_border_rounded,
                      size: 38,
                      color: isSelected ? Colors.black : Colors.grey.shade300,
                    ),
                  ),
                );
              }),
            ),
            const SizedBox(height: 24),

            // Champ texte multiligne optionnel (limité à 500 caractères)
            TextField(
              controller: _commentController,
              cursorColor: Colors.black,
              maxLength: 500,
              maxLines: 4,
              minLines: 3,
              textCapitalization: TextCapitalization.sentences,
              style: const TextStyle(
                fontSize: 14,
                color: Colors.black,
                fontWeight: FontWeight.w500,
              ),
              decoration: InputDecoration(
                hintText: 'Partagez votre expérience...',
                hintStyle: TextStyle(
                  color: Colors.grey.shade400,
                  fontSize: 14,
                  fontWeight: FontWeight.w400,
                ),
                filled: true,
                fillColor: const Color(0xFFF7F7F8),
                contentPadding: const EdgeInsets.all(16),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: Colors.grey.shade200, width: 1),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Colors.black, width: 1.4),
                ),
              ),
            ),
            const SizedBox(height: 20),

            // Bouton noir "Publier l'avis"
            SizedBox(
              height: 52,
              child: ElevatedButton(
                onPressed: _isSubmitting ? null : _submitReview,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.black,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: _isSubmitting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      )
                    : const Text(
                        'Publier l\'avis',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
