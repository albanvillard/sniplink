import 'dart:async';
import 'dart:math' as math;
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
import '../providers/prestation_provider.dart';
import '../providers/review_provider.dart';
import '../repositories/auth_repository.dart';
import '../utils/appointment_utils.dart';
import '../utils/time_utils.dart';
import 'pro_stats_screen.dart';
import 'schedule_settings_screen.dart';
import 'slot_selection_screen.dart';

bool _isAppointmentCancelled(AppointmentModel appointment) {
  final normalized = appointment.status.toLowerCase().trim();
  return normalized == 'cancelled' || normalized == 'annulé';
}

bool _isAppointmentBlocked(AppointmentModel appointment) {
  return appointment.status.toLowerCase().trim() == 'blocked';
}

String _normalizeStatusKey(String status) {
  switch (status.toLowerCase().trim()) {
    case 'confirmed':
    case 'confirmé':
      return 'confirmed';
    case 'completed':
    case 'terminé':
    case 'termine':
      return 'completed';
    case 'absent':
    case 'no_show':
    case 'noshow':
      return 'absent';
    case 'cancelled':
    case 'annulé':
    case 'annule':
      return 'cancelled';
    case 'blocked':
      return 'blocked';
    default:
      return 'pending';
  }
}

String _statusLabel(String status) {
  switch (_normalizeStatusKey(status)) {
    case 'blocked':
      return 'Pause';
    case 'cancelled':
      return 'Annulé';
    case 'confirmed':
      return 'Confirmé';
    case 'completed':
      return 'Terminé';
    case 'absent':
      return 'Absent';
    case 'pending':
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
  final cleanId = clientId.trim();
  final upperId = cleanId.toUpperCase();
  // Ne jamais interroger users/{clientId} pour un RDV manuel ('MANUAL') ou une pause ('ADMIN')
  if (cleanId.isEmpty || upperId == 'MANUAL' || upperId == 'ADMIN') {
    return 'Client de passage';
  }
  try {
    final doc = await FirebaseFirestore.instance
        .collection('users')
        .doc(cleanId)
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
  final shortId = cleanId.length > 5 ? cleanId.substring(0, 5) : cleanId;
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

/// Ouvre la modale de détail / modification / suppression d'un RDV (partagée entre Planning du jour et Fichier client).
void showAppointmentDetailsBottomSheet(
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

/// Ouvre la modale de création de RDV côté Pro :
/// - Sans `preselectedClientId` : RDV de passage (`clientId: 'MANUAL'`, `isManual: true`).
/// - Avec `preselectedClientId` : RDV pré-rempli pour un client inscrit (`isManual: false`, `source: 'en_ligne'`).
void showProCreateAppointmentBottomSheet(
  BuildContext context, {
  required DateTime initialDate,
  String? initialTimeSlot,
  required String coiffeurId,
  required String salonId,
  String? preselectedClientId,
  String? preselectedClientName,
  String? preselectedClientPhone,
}) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) => Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(sheetContext).viewInsets.bottom,
      ),
      child: _CreateManualAppointmentBottomSheet(
        initialDate: initialDate,
        initialTimeSlot: initialTimeSlot,
        coiffeurId: coiffeurId,
        salonId: salonId,
        preselectedClientId: preselectedClientId,
        preselectedClientName: preselectedClientName,
        preselectedClientPhone: preselectedClientPhone,
      ),
    ),
  );
}

void _showAppointmentDetailsBottomSheet(
  BuildContext context,
  AppointmentModel appointment,
) {
  showAppointmentDetailsBottomSheet(context, appointment);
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
  static const double _slotHeight30Min = 64.0;
  static const double _pixelsPerMinute = _slotHeight30Min / 30.0;
  static const double _timeColumnWidth = 54.0;
  static const Color _nowCoralColor = Color(0xFFE5484D);

  late final List<DateTime> _daysStrip;
  DateTime _now = DateTime.now();
  Timer? _clockTimer;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _now = now;
    final today = DateTime(now.year, now.month, now.day);
    _daysStrip = List.generate(
      14,
      (index) => today.add(Duration(days: index)),
    );
    _clockTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) {
        setState(() {
          _now = DateTime.now();
        });
      }
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    super.dispose();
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

  int _slotStringToMinutes(String slot) {
    final parts = slot.trim().split(':');
    final h = parts.isNotEmpty ? int.tryParse(parts[0]) ?? 9 : 9;
    final m = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
    return h * 60 + m;
  }

  bool _isSlotCoveredByAppointment(
    DateTime slotStart,
    DateTime slotEnd,
    List<AppointmentModel> activeAppointments,
  ) {
    for (final app in activeAppointments) {
      final appStart = getStartTime(app);
      final appEnd = getEndTime(app);
      if (hasTimeOverlap(
        newStart: slotStart,
        newEnd: slotEnd,
        existingStart: appStart,
        existingEnd: appEnd,
      )) {
        return true;
      }
    }
    return false;
  }

  Future<void> _blockSingleSlot({
    required DateTime selectedDate,
    required String slot,
    required String targetCoiffeurId,
  }) async {
    final userModel = ref.read(userModelProvider).value;
    final activeSalon = ref.read(activeSalonProvider);
    final activeSalonId =
        (userModel?.activeSalonId?.trim().isNotEmpty == true)
            ? userModel!.activeSalonId!.trim()
            : (activeSalon?.id.trim() ?? '');
    try {
      await ref.read(bookingProvider.notifier).blockTimeSlot(
            selectedDate,
            slot,
            targetCoiffeurId,
            salonId: activeSalonId,
            durationMinutes: 30,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Pause bloquée à $slot.',
            style: const TextStyle(color: Colors.white),
          ),
          backgroundColor: Colors.black,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
          margin: const EdgeInsets.all(16),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      final cleanMsg = e.toString().replaceFirst('Exception:', '').trim();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            cleanMsg.isNotEmpty ? cleanMsg : 'Impossible de bloquer ce créneau.',
            style: const TextStyle(color: Colors.white),
          ),
          backgroundColor: Colors.red.shade800,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
          margin: const EdgeInsets.all(16),
        ),
      );
    }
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

    final activeAppointments = dayAppointments
        .where((app) => !_isAppointmentCancelled(app))
        .toList();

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
                        final slotStart =
                            combineDateAndSlot(selectedDate, slot);
                        final slotEnd =
                            slotStart.add(const Duration(minutes: 30));
                        final isOccupied = _isSlotCoveredByAppointment(
                          slotStart,
                          slotEnd,
                          activeAppointments,
                        );
                        final effectiveW = MediaQuery.of(sheetContext)
                            .size
                            .width
                            .clamp(0.0, 600.0);
                        final itemWidth = (effectiveW - 48 - 30) / 4;

                        return GestureDetector(
                          onTap: isOccupied
                              ? null
                              : () async {
                                  Navigator.of(sheetContext).pop();
                                  await _blockSingleSlot(
                                    selectedDate: selectedDate,
                                    slot: slot,
                                    targetCoiffeurId: targetCoiffeurId,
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

  /// Construit la mini barre de résumé du jour (`X RDV · XhXX · XX €` + fine barre de progression).
  Widget _buildDaySummaryBar(
    List<AppointmentModel> dayAppointments,
    DateTime selectedDate,
  ) {
    final activeClientAppointments = dayAppointments
        .where(
          (app) =>
              !_isAppointmentCancelled(app) && !_isAppointmentBlocked(app),
        )
        .toList();

    final count = activeClientAppointments.length;
    final totalMinutes = activeClientAppointments.fold<int>(
      0,
      (acc, app) => acc + getDurationMinutes(app),
    );
    final totalPrice = activeClientAppointments.fold<double>(
      0.0,
      (acc, app) => acc + app.price,
    );

    final doneCount = activeClientAppointments.where((app) {
      final end = getEndTime(app);
      return isCompletedStatus(app.status) || !end.isAfter(_now);
    }).length;
    final progress = count > 0 ? (doneCount / count).clamp(0.0, 1.0) : 0.0;

    final durationLabel = totalMinutes == 0
        ? '0h'
        : (totalMinutes >= 60
            ? '${totalMinutes ~/ 60}h${(totalMinutes % 60).toString().padLeft(2, '0')}'
            : '$totalMinutes min');

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 10, 24, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '$count RDV  ·  $durationLabel  ·  ${_formatAppointmentPrice(totalPrice)}',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Colors.black87,
                  letterSpacing: -0.1,
                ),
              ),
              if (count > 0)
                Text(
                  '$doneCount/$count',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Colors.grey.shade500,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 7),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 3.5,
              backgroundColor: Colors.grey.shade200,
              valueColor: const AlwaysStoppedAnimation<Color>(Colors.black),
            ),
          ),
        ],
      ),
    );
  }

  /// Construit la légende compacte horizontale si plusieurs prestations distinctes apparaissent dans la journée.
  Widget _buildServiceLegend(
    List<AppointmentModel> dayAppointments,
    Map<String, PrestationModel> servicesById,
    Map<String, PrestationModel> servicesByName,
  ) {
    final Map<String, ({String label, Color color})> legendItems = {};

    for (final app in dayAppointments) {
      if (_isAppointmentCancelled(app) || _isAppointmentBlocked(app)) continue;
      final label = (app.serviceName?.trim().isNotEmpty == true)
          ? app.serviceName!.trim()
          : (servicesById[app.serviceId?.trim() ?? '']?.name ?? 'Prestation');
      final key = label.toLowerCase().trim();
      if (!legendItems.containsKey(key)) {
        final color = ServiceColorPalette.resolveForAppointment(
          serviceId: app.serviceId,
          serviceName: label,
          servicesById: servicesById,
          servicesByName: servicesByName,
        );
        legendItems[key] = (label: label, color: color);
      }
    }

    if (legendItems.length < 2) return const SizedBox.shrink();

    return Container(
      height: 34,
      padding: const EdgeInsets.only(bottom: 6),
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        scrollDirection: Axis.horizontal,
        itemCount: legendItems.length,
        separatorBuilder: (_, _) => const SizedBox(width: 14),
        itemBuilder: (context, index) {
          final item = legendItems.values.elementAt(index);
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: item.color,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                item.label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Colors.grey.shade700,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Bandeau discret affiché en haut de la grille si l'heure actuelle précède le premier créneau affiché.
  Widget _buildPreTimelineNowBanner({
    required List<AppointmentModel> dayAppointments,
  }) {
    final upcoming = dayAppointments
        .where(
          (app) =>
              !_isAppointmentCancelled(app) &&
              !_isAppointmentBlocked(app) &&
              getStartTime(app).isAfter(_now),
        )
        .toList()
      ..sort((a, b) => getStartTime(a).compareTo(getStartTime(b)));

    String subtitle = 'Aucun RDV à venir aujourd\'hui';
    if (upcoming.isNotEmpty) {
      final diff = getStartTime(upcoming.first).difference(_now);
      final totalMins = math.max(1, diff.inMinutes);
      if (totalMins >= 60) {
        final h = totalMins ~/ 60;
        final m = totalMins % 60;
        subtitle = m == 0
            ? 'Prochain RDV dans ${h}h'
            : 'Prochain RDV dans ${h}h${m.toString().padLeft(2, '0')}';
      } else {
        subtitle = 'Prochain RDV dans $totalMins min';
      }
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(24, 10, 24, 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: _nowCoralColor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: _nowCoralColor.withValues(alpha: 0.25),
          width: 0.9,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: const BoxDecoration(
              color: _nowCoralColor,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            formatHourMinute(_now),
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: _nowCoralColor,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              subtitle,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: Colors.grey.shade800,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  /// Calcule les colonnes visuelles uniquement si deux cartes se chevauchent (ex: RDV annulé + RDV repris).
  Map<String, ({int column, int totalColumns})> _computeVisualColumns(
    List<AppointmentModel> items,
  ) {
    final sorted = List<AppointmentModel>.from(items)
      ..sort((a, b) => getStartTime(a).compareTo(getStartTime(b)));

    final result = <String, ({int column, int totalColumns})>{};
    final List<List<AppointmentModel>> clusters = [];

    for (final app in sorted) {
      final start = getStartTime(app);
      final end = getEndTime(app);

      bool placed = false;
      for (final cluster in clusters) {
        final clusterOverlaps = cluster.any((other) {
          return hasTimeOverlap(
            newStart: start,
            newEnd: end,
            existingStart: getStartTime(other),
            existingEnd: getEndTime(other),
          );
        });
        if (clusterOverlaps) {
          cluster.add(app);
          placed = true;
          break;
        }
      }
      if (!placed) {
        clusters.add([app]);
      }
    }

    for (final cluster in clusters) {
      final List<DateTime> colEndTimes = [];
      final Map<String, int> assignedCol = {};
      for (final app in cluster) {
        final start = getStartTime(app);
        final end = getEndTime(app);
        int chosen = -1;
        for (int c = 0; c < colEndTimes.length; c++) {
          if (!colEndTimes[c].isAfter(start)) {
            chosen = c;
            colEndTimes[c] = end;
            break;
          }
        }
        if (chosen == -1) {
          chosen = colEndTimes.length;
          colEndTimes.add(end);
        }
        assignedCol[app.id] = chosen;
      }
      final totalCols = math.max(1, colEndTimes.length);
      for (final app in cluster) {
        result[app.id] = (
          column: assignedCol[app.id] ?? 0,
          totalColumns: totalCols,
        );
      }
    }

    return result;
  }

  void _openCreateManualAppointmentSheet({
    required DateTime initialDate,
    String? initialTimeSlot,
    required String coiffeurId,
    required String salonId,
  }) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(sheetContext).viewInsets.bottom,
        ),
        child: _CreateManualAppointmentBottomSheet(
          initialDate: initialDate,
          initialTimeSlot: initialTimeSlot,
          coiffeurId: coiffeurId,
          salonId: salonId,
        ),
      ),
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
    final authUid = FirebaseAuth.instance.currentUser?.uid ??
        ref.watch(authStateChangesProvider).value?.uid ??
        '';
    final effectiveCoiffeurId = widget.coiffeurId.isNotEmpty
        ? widget.coiffeurId
        : (userModel?.id.isNotEmpty == true ? userModel!.id : authUid);

    final appointmentsAsync = ref.watch(agendaAppointmentsProvider);

    // Prestations du salon pour la résolution des couleurs
    final servicesList = (activeSalonId.isNotEmpty
            ? ref.watch(salonServicesProvider(activeSalonId)).value
            : ref.watch(coiffeurServicesProvider(effectiveCoiffeurId)).value) ??
        const <PrestationModel>[];
    final servicesById = <String, PrestationModel>{
      for (final s in servicesList) s.id: s,
    };
    final servicesByName = <String, PrestationModel>{
      for (final s in servicesList) s.name.toLowerCase().trim(): s,
    };

    final formattedSelectedDay = _capitalize(
      DateFormat('EEEE d MMMM', 'fr_FR').format(selectedDate),
    );
    final isToday = isSameDay(selectedDate, _now);
    final todayStart = DateTime(_now.year, _now.month, _now.day);
    final isPastDay = selectedDate.isBefore(todayStart);

    return Scaffold(
      backgroundColor: Colors.white,
      floatingActionButton: FloatingActionButton(
        onPressed: () {
          final dayAppointments = appointmentsAsync.value ?? [];
          final baseBlocks = userModel != null && userModel.isPro
              ? generateTimeSlotsForDay(
                  date: selectedDate,
                  duration: 30,
                  weeklySchedule: userModel.scheduleForSalon(activeSalonId),
                  defaultOpenTime: userModel.openTime,
                  defaultCloseTime: userModel.closeTime,
                  defaultClosedDays: userModel.closedDays,
                )
              : (ref
                      .read(coiffeurTimeBlocksProvider(widget.coiffeurId))
                      .value ??
                  _defaultTimeBlocks);
          final timelineSlots = <String>{
            ...baseBlocks,
            ...dayAppointments
                .map((app) => app.timeSlot.trim())
                .where((slot) => slot.isNotEmpty),
          }.toList()
            ..sort();
          _showBlockSlotBottomSheet(
            selectedDate,
            timelineSlots,
            dayAppointments,
          );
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
          // En haut : titre + navigation jour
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
                      tooltip: 'Statistiques',
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const ProStatsScreen(),
                          ),
                        );
                      },
                      icon: const Icon(
                        Icons.bar_chart_rounded,
                        color: Colors.black,
                        size: 21,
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
                    const SizedBox(width: 2),
                    Tooltip(
                      message: 'Nouveau RDV de passage',
                      child: Material(
                        color: Colors.black,
                        shape: const CircleBorder(),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => _openCreateManualAppointmentSheet(
                            initialDate: selectedDate,
                            coiffeurId: effectiveCoiffeurId,
                            salonId: activeSalonId,
                          ),
                          child: const SizedBox(
                            width: 34,
                            height: 34,
                            child: Icon(
                              Icons.add_rounded,
                              color: Colors.white,
                              size: 20,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Sélecteur horizontal des 14 prochains jours
          SizedBox(
            height: 72,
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

          // Mini barre de résumé du jour + progression
          if (appointmentsAsync.value != null)
            _buildDaySummaryBar(appointmentsAsync.value!, selectedDate),

          // Légende compacte des prestations (si >= 2 types sur la journée)
          if (appointmentsAsync.value != null)
            _buildServiceLegend(
              appointmentsAsync.value!,
              servicesById,
              servicesByName,
            ),

          Divider(height: 1, thickness: 0.5, color: Colors.grey.shade200),

          // Timeline proportionnelle (64 px par tranche de 30 min) avec Stack positionné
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
                        duration: 30,
                        weeklySchedule:
                            userModel.scheduleForSalon(activeSalonId),
                        defaultOpenTime: userModel.openTime,
                        defaultCloseTime: userModel.closeTime,
                        defaultClosedDays: userModel.closedDays,
                      )
                    : (ref
                            .watch(
                                coiffeurTimeBlocksProvider(widget.coiffeurId))
                            .value ??
                        _defaultTimeBlocks);

                if (baseBlocks.isEmpty && dayAppointments.isEmpty) {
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

                // Calcul des bornes de la timeline (multiples de 30 min)
                int minMinutes = 24 * 60;
                int maxMinutes = 0;

                for (final slot in baseBlocks) {
                  final sMin = _slotStringToMinutes(slot);
                  if (sMin < minMinutes) minMinutes = sMin;
                  if (sMin + 30 > maxMinutes) maxMinutes = sMin + 30;
                }
                for (final app in dayAppointments) {
                  final start = getStartTime(app);
                  final end = getEndTime(app);
                  final sMin = start.hour * 60 + start.minute;
                  final eMin = end.hour * 60 + end.minute;
                  if (sMin < minMinutes) minMinutes = sMin;
                  if (eMin > maxMinutes) maxMinutes = eMin;
                }

                final timelineStartMin = (minMinutes ~/ 30) * 30;
                final timelineEndMin =
                    math.max(timelineStartMin + 60, ((maxMinutes + 29) ~/ 30) * 30);
                final totalSlots = (timelineEndMin - timelineStartMin) ~/ 30;
                final totalGridHeight = totalSlots * _slotHeight30Min;

                final activeAppointments = dayAppointments
                    .where((app) => !_isAppointmentCancelled(app))
                    .toList();

                // Affichage des RDV non annulés + RDV annulés qui ne gênent pas un créneau repris
                final visibleAppointments = dayAppointments.where((app) {
                  if (!_isAppointmentCancelled(app)) return true;
                  final s = getStartTime(app);
                  final e = getEndTime(app);
                  return !_isSlotCoveredByAppointment(
                    s,
                    e,
                    activeAppointments,
                  );
                }).toList();

                final visualColumns = _computeVisualColumns(visibleAppointments);

                final nowMinutes = _now.hour * 60 + _now.minute;
                final showPreTimelineBanner =
                    isToday && nowMinutes < timelineStartMin;
                final showNowLine = isToday &&
                    nowMinutes >= timelineStartMin &&
                    nowMinutes <= timelineEndMin;
                final nowTopPx =
                    (nowMinutes - timelineStartMin) * _pixelsPerMinute;

                // Détecte si la ligne "Maintenant" passe exactement sur un texte "Disponible"
                bool nowCrossesDisponibleText = false;
                if (showNowLine) {
                  for (int slotIdx = 0; slotIdx < totalSlots; slotIdx++) {
                    final slotTopPx = slotIdx * _slotHeight30Min;
                    if (nowTopPx >= slotTopPx + 14 &&
                        nowTopPx <= slotTopPx + 50) {
                      final slotMin = timelineStartMin + (slotIdx * 30);
                      final sStart = DateTime(
                        selectedDate.year,
                        selectedDate.month,
                        selectedDate.day,
                        slotMin ~/ 60,
                        slotMin % 60,
                      );
                      final sEnd = sStart.add(const Duration(minutes: 30));
                      if (!_isSlotCoveredByAppointment(
                        sStart,
                        sEnd,
                        activeAppointments,
                      )) {
                        nowCrossesDisponibleText = true;
                      }
                      break;
                    }
                  }
                }

                return Column(
                  children: [
                    if (showPreTimelineBanner)
                      _buildPreTimelineNowBanner(
                        dayAppointments: dayAppointments,
                      ),
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(16, 16, 20, 88),
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final gridRightWidth = math.max(
                              120.0,
                              constraints.maxWidth - _timeColumnWidth - 10,
                            );

                            return SizedBox(
                              height: totalGridHeight + 16,
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  // 1. GRILLE DE FOND (tranches de 30 min = 64 px)
                                  ...List.generate(totalSlots, (slotIdx) {
                                    final slotMin =
                                        timelineStartMin + (slotIdx * 30);
                                    final slotHour = slotMin ~/ 60;
                                    final slotMinute = slotMin % 60;
                                    final slotLabel =
                                        '${slotHour.toString().padLeft(2, '0')}:${slotMinute.toString().padLeft(2, '0')}';
                                    final slotStart = DateTime(
                                      selectedDate.year,
                                      selectedDate.month,
                                      selectedDate.day,
                                      slotHour,
                                      slotMinute,
                                    );
                                    final slotEnd = slotStart
                                        .add(const Duration(minutes: 30));

                                    final isCovered =
                                        _isSlotCoveredByAppointment(
                                      slotStart,
                                      slotEnd,
                                      activeAppointments,
                                    );
                                    final isPastSlot = isPastDay ||
                                        (isToday && !slotEnd.isAfter(_now));
                                    final isFullHour = slotMinute == 0;
                                    final topPx = slotIdx * _slotHeight30Min;

                                    return Positioned(
                                      top: topPx,
                                      left: 0,
                                      right: 0,
                                      height: _slotHeight30Min,
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          SizedBox(
                                            width: _timeColumnWidth,
                                            child: Transform.translate(
                                              offset: const Offset(0, -7),
                                              child: Text(
                                                slotLabel,
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: isFullHour
                                                      ? FontWeight.w700
                                                      : FontWeight.w500,
                                                  color: isFullHour
                                                      ? Colors.grey.shade700
                                                      : Colors.grey.shade400,
                                                ),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Container(
                                              decoration: BoxDecoration(
                                                border: Border(
                                                  top: BorderSide(
                                                    color: isFullHour
                                                        ? Colors.grey.shade200
                                                        : Colors.grey.shade100,
                                                    width:
                                                        isFullHour ? 0.9 : 0.7,
                                                  ),
                                                ),
                                              ),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                vertical: 5,
                                              ),
                                              child: isCovered
                                                  ? const SizedBox.shrink()
                                                  : Opacity(
                                                      opacity: isPastSlot
                                                          ? 0.35
                                                          : 1.0,
                                                      child: Material(
                                                        color:
                                                            Colors.transparent,
                                                        child: InkWell(
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(8),
                                                          onTap: isPastSlot
                                                              ? null
                                                              : () =>
                                                                  _openCreateManualAppointmentSheet(
                                                                    initialDate:
                                                                        selectedDate,
                                                                    initialTimeSlot:
                                                                        slotLabel,
                                                                    coiffeurId:
                                                                        effectiveCoiffeurId,
                                                                    salonId:
                                                                        activeSalonId,
                                                                  ),
                                                          child: Container(
                                                            alignment: Alignment
                                                                .centerLeft,
                                                            padding:
                                                                const EdgeInsets
                                                                    .symmetric(
                                                              horizontal: 12,
                                                            ),
                                                            decoration:
                                                                BoxDecoration(
                                                              color: isPastSlot
                                                                  ? Colors.grey
                                                                      .shade50
                                                                  : Colors
                                                                      .transparent,
                                                              borderRadius:
                                                                  BorderRadius
                                                                      .circular(
                                                                          8),
                                                              border:
                                                                  Border.all(
                                                                color: Colors
                                                                    .grey
                                                                    .shade100,
                                                              ),
                                                            ),
                                                            child: Container(
                                                              padding:
                                                                  const EdgeInsets
                                                                      .symmetric(
                                                                horizontal: 6,
                                                                vertical: 2,
                                                              ),
                                                              decoration:
                                                                  BoxDecoration(
                                                                color: isPastSlot
                                                                    ? Colors
                                                                        .grey
                                                                        .shade50
                                                                        .withValues(
                                                                          alpha:
                                                                              0.92,
                                                                        )
                                                                    : Colors
                                                                        .white
                                                                        .withValues(
                                                                          alpha:
                                                                              0.92,
                                                                        ),
                                                                borderRadius:
                                                                    BorderRadius
                                                                        .circular(
                                                                            4),
                                                              ),
                                                              child: Text(
                                                                'Disponible',
                                                                maxLines: 1,
                                                                overflow:
                                                                    TextOverflow
                                                                        .ellipsis,
                                                                style:
                                                                    TextStyle(
                                                                  fontSize:
                                                                      12.5,
                                                                  color: Colors
                                                                      .grey
                                                                      .shade400,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w400,
                                                                ),
                                                              ),
                                                            ),
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  }),

                                  // 2. CARTES DE RDV POSITIONNÉES PROPORTIONNELLEMENT À LEUR DURÉE RÉELLE
                                  ...visibleAppointments.map((appointment) {
                                    final start = getStartTime(appointment);
                                    final end = getEndTime(appointment);
                                    final durationMins =
                                        getDurationMinutes(appointment);
                                    final startMin =
                                        start.hour * 60 + start.minute;
                                    final topPx =
                                        (startMin - timelineStartMin) *
                                                _pixelsPerMinute +
                                            2.0;
                                    final heightPx = math.max(
                                      44.0,
                                      durationMins * _pixelsPerMinute - 4.0,
                                    );

                                    final colInfo =
                                        visualColumns[appointment.id] ??
                                            (column: 0, totalColumns: 1);
                                    final colWidth =
                                        gridRightWidth / colInfo.totalColumns;
                                    final leftPx = _timeColumnWidth +
                                        10 +
                                        (colInfo.column * colWidth);
                                    final cardWidth = colWidth -
                                        (colInfo.totalColumns > 1 ? 4.0 : 0.0);

                                    final resolvedServiceName =
                                        (appointment.serviceName
                                                    ?.trim()
                                                    .isNotEmpty ==
                                                true)
                                            ? appointment.serviceName!.trim()
                                            : (servicesById[appointment
                                                        .serviceId
                                                        ?.trim() ??
                                                    '']
                                                ?.name);
                                    final serviceColor = ServiceColorPalette
                                        .resolveForAppointment(
                                      serviceId: appointment.serviceId,
                                      serviceName: resolvedServiceName,
                                      servicesById: servicesById,
                                      servicesByName: servicesByName,
                                    );

                                    final isCancelled =
                                        _isAppointmentCancelled(appointment);
                                    final isBlocked =
                                        _isAppointmentBlocked(appointment);
                                    final isOngoing = isToday &&
                                        !isCancelled &&
                                        !isBlocked &&
                                        !_now.isBefore(start) &&
                                        _now.isBefore(end);
                                    final isPastOrDone = !isOngoing &&
                                        !isCancelled &&
                                        (isCompletedStatus(
                                                appointment.status) ||
                                            !end.isAfter(_now));

                                    return Positioned(
                                      top: topPx,
                                      left: leftPx,
                                      width: cardWidth,
                                      height: heightPx,
                                      child: _BookedTimelineCard(
                                        appointment: appointment,
                                        serviceColor: serviceColor,
                                        isOngoing: isOngoing,
                                        isPastOrDone: isPastOrDone,
                                        cardHeight: heightPx,
                                      ),
                                    );
                                  }),

                                  // 3. LIGNE ROUGE CORAIL "MAINTENANT" (#E5484D, 1.5 px)
                                  if (showNowLine)
                                    Positioned(
                                      top: nowTopPx - 9,
                                      left: 0,
                                      right: 0,
                                      child: IgnorePointer(
                                        child: Row(
                                          children: [
                                            Container(
                                              width: _timeColumnWidth,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 5,
                                                vertical: 2,
                                              ),
                                              alignment: Alignment.center,
                                              decoration: BoxDecoration(
                                                color: _nowCoralColor,
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                              ),
                                              child: Text(
                                                formatHourMinute(_now),
                                                style: const TextStyle(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w800,
                                                  color: Colors.white,
                                                  letterSpacing: -0.2,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            Container(
                                              width: 8,
                                              height: 8,
                                              decoration: const BoxDecoration(
                                                color: _nowCoralColor,
                                                shape: BoxShape.circle,
                                              ),
                                            ),
                                            Expanded(
                                              child: Container(
                                                height: 1.5,
                                                decoration: BoxDecoration(
                                                  color:
                                                      nowCrossesDisponibleText
                                                          ? null
                                                          : _nowCoralColor,
                                                  gradient:
                                                      nowCrossesDisponibleText
                                                          ? LinearGradient(
                                                              colors: [
                                                                _nowCoralColor
                                                                    .withValues(
                                                                  alpha: 0.25,
                                                                ),
                                                                _nowCoralColor
                                                                    .withValues(
                                                                  alpha: 0.25,
                                                                ),
                                                                _nowCoralColor,
                                                                _nowCoralColor,
                                                              ],
                                                              stops: const [
                                                                0.0,
                                                                0.22,
                                                                0.34,
                                                                1.0,
                                                              ],
                                                            )
                                                          : null,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ],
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
  final Color serviceColor;
  final bool isOngoing;
  final bool isPastOrDone;
  final double cardHeight;

  const _BookedTimelineCard({
    required this.appointment,
    required this.serviceColor,
    this.isOngoing = false,
    this.isPastOrDone = false,
    this.cardHeight = 60.0,
  });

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
          'Le créneau de ${appointment.timeRangeLabel} redeviendra disponible à la réservation.',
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
          decoration: BoxDecoration(
            color: const Color(0xFFF3F4F6),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: Colors.grey.shade300,
              width: 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Row(
            children: [
              Container(
                width: 4,
                color: Colors.grey.shade500,
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.pause_circle_outline,
                        size: 16,
                        color: Colors.grey.shade700,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Pause · ${appointment.timeRangeLabel}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Colors.grey.shade700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final isCancelled = _isAppointmentCancelled(appointment);
    final normalizedStatus = _normalizeStatusKey(appointment.status);
    final isCompact = cardHeight < 76;

    final effectiveOpacity = isCancelled
        ? 0.45
        : (isPastOrDone ? 0.65 : 1.0);
    final bgColor = isCancelled
        ? Colors.grey.shade100
        : serviceColor.withValues(alpha: 0.10);
    final accentBarColor = isCancelled ? Colors.grey.shade400 : serviceColor;
    final borderColor = isCancelled
        ? Colors.grey.shade300
        : (isOngoing
            ? serviceColor
            : serviceColor.withValues(alpha: 0.28));

    return GestureDetector(
      onTap: () => _showAppointmentDetailsBottomSheet(context, appointment),
      child: Opacity(
        opacity: effectiveOpacity,
        child: Container(
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: borderColor,
              width: isOngoing ? 1.5 : 0.9,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Barre verticale d'accentuation à gauche (4 px, couleur pleine)
              Container(
                width: 4,
                color: accentBarColor,
              ),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: isCompact ? 5 : 8,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      // Ligne 1 : Client + mention discrète (De passage / Instagram / Téléphone) + pilule statut alignée à droite
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: _ClientNameLabel(
                                    appointment: appointment,
                                    isCancelled: isCancelled,
                                    fontSize: isCompact ? 13.5 : 14.5,
                                  ),
                                ),
                                if (appointment.manualSourceLabel != null) ...[
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 1.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color:
                                          Colors.white.withValues(alpha: 0.82),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: Colors.black
                                            .withValues(alpha: 0.12),
                                        width: 0.7,
                                      ),
                                    ),
                                    child: Text(
                                      appointment.manualSourceLabel!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.grey.shade800,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          _StatusBadge(
                            statusKey:
                                isOngoing ? 'ongoing' : normalizedStatus,
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),

                      // Ligne 2 : Plage horaire explicite + Prestation (tronquée proprement) + Prix aligné à droite
                      if (isCompact)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Row(
                                children: [
                                  Text(
                                    appointment.timeRangeLabel,
                                    maxLines: 1,
                                    softWrap: false,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: isCancelled
                                          ? Colors.grey.shade500
                                          : serviceColor,
                                    ),
                                  ),
                                  Text(
                                    ' · ',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: Colors.grey.shade500,
                                    ),
                                  ),
                                  Expanded(
                                    child: _PrestationLabel(
                                      appointment: appointment,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Colors.grey.shade800,
                                        fontWeight: FontWeight.w500,
                                        decoration: isCancelled
                                            ? TextDecoration.lineThrough
                                            : null,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              _formatAppointmentPrice(appointment.price),
                              maxLines: 1,
                              softWrap: false,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: isCancelled
                                    ? Colors.grey.shade500
                                    : Colors.black,
                              ),
                            ),
                          ],
                        )
                      else ...[
                        Text(
                          '${appointment.timeRangeLabel}  ·  ${appointment.formattedDuration}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: isCancelled
                                ? Colors.grey.shade500
                                : serviceColor,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: _PrestationLabel(
                                appointment: appointment,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: Colors.grey.shade800,
                                  fontWeight: FontWeight.w600,
                                  decoration: isCancelled
                                      ? TextDecoration.lineThrough
                                      : null,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              _formatAppointmentPrice(appointment.price),
                              maxLines: 1,
                              softWrap: false,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                                color: isCancelled
                                    ? Colors.grey.shade500
                                    : Colors.black,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final String statusKey;

  const _StatusBadge({required this.statusKey});

  @override
  Widget build(BuildContext context) {
    if (statusKey == 'ongoing') {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
        decoration: BoxDecoration(
          color: const Color(0xFFE5484D).withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: const Color(0xFFE5484D).withValues(alpha: 0.4),
            width: 0.8,
          ),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 6,
              height: 6,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Color(0xFFE5484D),
                  shape: BoxShape.circle,
                ),
              ),
            ),
            SizedBox(width: 4),
            Text(
              'En cours',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                color: Color(0xFFE5484D),
              ),
            ),
          ],
        ),
      );
    }

    Color bgColor;
    Color textColor;

    switch (statusKey) {
      case 'confirmed':
        bgColor = Colors.black;
        textColor = Colors.white;
        break;
      case 'completed':
        bgColor = const Color(0xFFE8F5E9);
        textColor = const Color(0xFF1B5E20);
        break;
      case 'absent':
        bgColor = const Color(0xFFFFF3E0);
        textColor = const Color(0xFFE65100);
        break;
      case 'cancelled':
        bgColor = Colors.grey.shade200;
        textColor = Colors.grey.shade700;
        break;
      default:
        bgColor = const Color(0xFFF4F4F6);
        textColor = Colors.black87;
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        _statusLabel(statusKey),
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: textColor,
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
  late String _currentStatus;
  bool _isProcessing = false;
  bool _isSavingNote = false;
  bool _isUpdatingStatus = false;

  static const List<({String key, String label})> _quickStatuses = [
    (key: 'confirmed', label: 'Confirmé'),
    (key: 'completed', label: 'Terminé'),
    (key: 'absent', label: 'Absent'),
    (key: 'cancelled', label: 'Annulé'),
  ];

  @override
  void initState() {
    super.initState();
    _currentStatus = _normalizeStatusKey(widget.appointment.status);
    _noteController = TextEditingController(
      text: widget.appointment.note ?? widget.appointment.description ?? '',
    );
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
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
        backgroundColor: isError ? Colors.red.shade800 : Colors.black,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        margin: const EdgeInsets.all(16),
      ),
    );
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
    _showSnack(
      bookingState.hasError
          ? 'Erreur lors de l\'enregistrement : ${bookingState.error}'
          : 'Note enregistrée.',
      isError: bookingState.hasError,
    );
  }

  Future<void> _handleStatusChange(String newStatusKey, String label) async {
    if (_isUpdatingStatus || _currentStatus == newStatusKey) return;
    setState(() => _isUpdatingStatus = true);

    try {
      await ref
          .read(bookingProvider.notifier)
          .updateAppointmentStatus(widget.appointment.id, newStatusKey);
      if (!mounted) return;
      setState(() {
        _currentStatus = newStatusKey;
        _isUpdatingStatus = false;
      });
      _showSnack('Statut mis à jour : $label.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _isUpdatingStatus = false);
      _showSnack('Erreur lors du changement de statut.', isError: true);
    }
  }

  Future<void> _handleDelete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Supprimer définitivement ce rendez-vous ?',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            color: Colors.black,
            letterSpacing: -0.3,
          ),
        ),
        content: Text(
          'Cette action est irréversible. Le rendez-vous de ${widget.appointment.timeSlot} sera définitivement retiré de votre agenda.',
          style: TextStyle(
            color: Colors.grey.shade700,
            fontSize: 14,
            height: 1.4,
          ),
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
          ElevatedButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red.shade700,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: const Text(
              'Supprimer',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _isProcessing = true);
    try {
      await ref
          .read(bookingProvider.notifier)
          .deleteAppointment(widget.appointment.id);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(
        SnackBar(
          content: const Text(
            'Rendez-vous supprimé définitivement.',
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
          margin: const EdgeInsets.all(16),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isProcessing = false);
      _showSnack('Erreur lors de la suppression.', isError: true);
    }
  }

  void _openEditAppointmentSheet(String resolvedServiceName) {
    final rootContext = Navigator.of(context).context;
    Navigator.of(context).pop();
    showModalBottomSheet(
      context: rootContext,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(sheetContext).viewInsets.bottom,
        ),
        child: _EditAppointmentBottomSheet(
          appointment: widget.appointment,
          initialServiceName: resolvedServiceName,
        ),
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
    try {
      await ref
          .read(bookingProvider.notifier)
          .cancelAppointment(widget.appointment.id);
    } catch (_) {
      if (!mounted) return;
      setState(() => _isProcessing = false);
      _showSnack('Erreur lors de l\'annulation.', isError: true);
      return;
    }

    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    messenger.showSnackBar(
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

  void _handleClientReschedule(String resolvedServiceName) {
    final app = widget.appointment;
    final prestation = PrestationModel(
      id: app.serviceId ?? '',
      name: resolvedServiceName,
      duration: app.formattedDuration,
      price: app.price,
      coiffeurId: app.coiffeurId,
      salonId: app.salonId,
    );

    final navigator = Navigator.of(context);
    navigator.pop();
    navigator.push(
      MaterialPageRoute(
        builder: (_) => SlotSelectionScreen(
          prestation: prestation,
          salonId: app.salonId,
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
    final isCancelled = _currentStatus == 'cancelled';
    final userModel = ref.watch(userModelProvider).value;
    final authUid = FirebaseAuth.instance.currentUser?.uid ??
        ref.watch(authStateChangesProvider).value?.uid ??
        '';
    final currentUserId =
        (userModel?.id.isNotEmpty == true) ? userModel!.id : authUid;
    final role = userModel?.role.toLowerCase().trim() ?? 'client';
    final activeSalonId = userModel?.activeSalonId?.trim() ?? '';

    // RBAC : le Pro / Coiffeur gère son agenda et son salon ; le client gère ses propres RDV.
    final isAdmin = role == 'admin';
    final isOwnerCoiffeur = (role == 'coiffeur' || role == 'pro') &&
        (app.coiffeurId == currentUserId ||
            (activeSalonId.isNotEmpty && app.salonId == activeSalonId));
    final isProManager = isAdmin || isOwnerCoiffeur;
    final isOwnerClient =
        currentUserId.isNotEmpty && app.clientId == currentUserId;
    final canClientManage = !isCancelled && !isProManager && isOwnerClient;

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

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.88,
      ),
      child: Container(
        padding: const EdgeInsets.fromLTRB(24, 14, 24, 24),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 18),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),

                // En-tête + badge de statut
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'DÉTAILS DU RENDEZ-VOUS',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Colors.grey.shade500,
                        letterSpacing: 1.1,
                      ),
                    ),
                    _StatusBadge(statusKey: _currentStatus),
                  ],
                ),
                const SizedBox(height: 14),

                // Client (vue Pro) ou Salon (vue Client)
                if (isProManager)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Flexible(
                        child: _ClientNameLabel(
                          appointment: app,
                          isCancelled: isCancelled,
                          fontSize: 22,
                        ),
                      ),
                      if (app.manualSourceLabel != null) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF4F4F6),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: Colors.grey.shade300,
                              width: 0.8,
                            ),
                          ),
                          child: Text(
                            app.manualSourceLabel!,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Colors.black87,
                            ),
                          ),
                        ),
                      ],
                    ],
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
                      decoration:
                          isCancelled ? TextDecoration.lineThrough : null,
                    ),
                  ),
                const SizedBox(height: 10),

                // Date & Heure
                Row(
                  children: [
                    Icon(
                      Icons.calendar_today_outlined,
                      size: 16,
                      color: Colors.grey.shade600,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '$formattedDate · ${app.timeRangeLabel}',
                        style: TextStyle(
                          fontSize: 14.5,
                          color: Colors.grey.shade700,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
                if (isProManager &&
                    app.clientPhone != null &&
                    app.clientPhone!.trim().isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Icon(
                        Icons.phone_outlined,
                        size: 16,
                        color: Colors.grey.shade600,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        app.clientPhone!.trim(),
                        style: TextStyle(
                          fontSize: 14,
                          color: Colors.grey.shade700,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 16),

                // Bloc récapitulatif Prestation / Durée / Prix
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8F8FA),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: Colors.grey.shade200,
                      width: 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              resolvedServiceName,
                              style: const TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                                color: Colors.black,
                                letterSpacing: -0.2,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                Icon(
                                  Icons.schedule_outlined,
                                  size: 14,
                                  color: Colors.grey.shade600,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  app.formattedDuration,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: Colors.grey.shade600,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        _formatAppointmentPrice(app.price),
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: Colors.black,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ],
                  ),
                ),

                // ACTIONS CÔTÉ PRO / COIFFEUR (Style Planity)
                if (isProManager) ...[
                  const SizedBox(height: 22),
                  Text(
                    'STATUT RAPIDE',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Colors.grey.shade500,
                      letterSpacing: 1.1,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _quickStatuses.map((item) {
                      final isSelected = _currentStatus == item.key;
                      return GestureDetector(
                        onTap: _isUpdatingStatus
                            ? null
                            : () => _handleStatusChange(item.key, item.label),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 9,
                          ),
                          decoration: BoxDecoration(
                            color: isSelected ? Colors.black : Colors.white,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: isSelected
                                  ? Colors.black
                                  : Colors.grey.shade300,
                              width: 1.1,
                            ),
                          ),
                          child: Text(
                            item.label,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: isSelected ? Colors.white : Colors.black87,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),

                  const SizedBox(height: 22),
                  TextField(
                    controller: _noteController,
                    minLines: 2,
                    maxLines: 3,
                    cursorColor: Colors.black,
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
                      suffixIcon: IconButton(
                        tooltip: 'Enregistrer la note',
                        onPressed: _isSavingNote ? null : _handleSaveNote,
                        icon: _isSavingNote
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.black,
                                ),
                              )
                            : const Icon(
                                Icons.check_circle_outline_rounded,
                                color: Colors.black,
                              ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Bouton principal : Modifier le RDV (date, créneau, prestation)
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: ElevatedButton.icon(
                      onPressed: _isProcessing
                          ? null
                          : () =>
                              _openEditAppointmentSheet(resolvedServiceName),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.black,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: const Icon(Icons.edit_calendar_outlined, size: 18),
                      label: const Text(
                        'Modifier le rendez-vous',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Bouton rouge discret : Supprimer définitivement le RDV
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: TextButton.icon(
                      onPressed: _isProcessing ? null : _handleDelete,
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.red.shade700,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      icon: _isProcessing
                          ? SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.red.shade700,
                              ),
                            )
                          : Icon(
                              Icons.delete_outline_rounded,
                              size: 18,
                              color: Colors.red.shade700,
                            ),
                      label: Text(
                        'Supprimer le rendez-vous',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Colors.red.shade700,
                        ),
                      ),
                    ),
                  ),
                ],

                // ACTIONS CÔTÉ CLIENT
                if (canClientManage) ...[
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: OutlinedButton(
                      onPressed: _isProcessing
                          ? null
                          : () => _handleClientReschedule(resolvedServiceName),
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
      ),
    );
  }
}

/// BottomSheet Planity-style permettant au Coiffeur de modifier la date, le créneau
/// et/ou la prestation d'un rendez-vous (avec recalcul auto du prix/durée et contrôle des chevauchements).
class _EditAppointmentBottomSheet extends ConsumerStatefulWidget {
  final AppointmentModel appointment;
  final String initialServiceName;

  const _EditAppointmentBottomSheet({
    required this.appointment,
    required this.initialServiceName,
  });

  @override
  ConsumerState<_EditAppointmentBottomSheet> createState() =>
      _EditAppointmentBottomSheetState();
}

class _EditAppointmentBottomSheetState
    extends ConsumerState<_EditAppointmentBottomSheet> {
  late DateTime _selectedDate;
  late String _selectedTimeSlot;
  late String _selectedServiceId;
  late String _selectedServiceName;
  late double _selectedPrice;
  late int _selectedDurationMinutes;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final app = widget.appointment;
    _selectedDate = DateTime(app.date.year, app.date.month, app.date.day);
    _selectedTimeSlot = app.timeSlot.trim();
    _selectedServiceId = app.serviceId ?? '';
    _selectedServiceName = widget.initialServiceName;
    _selectedPrice = app.price;
    _selectedDurationMinutes = app.durationMinutes;
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 2),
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

    if (picked != null && mounted) {
      setState(() {
        _selectedDate = DateTime(picked.year, picked.month, picked.day);
      });
    }
  }

  Future<void> _saveChanges() async {
    if (_isSaving || _selectedTimeSlot.isEmpty) return;
    setState(() => _isSaving = true);

    try {
      await ref.read(bookingProvider.notifier).updateAppointmentDetails(
            appointment: widget.appointment,
            newDate: _selectedDate,
            newTimeSlot: _selectedTimeSlot,
            serviceId: _selectedServiceId,
            serviceName: _selectedServiceName,
            price: _selectedPrice,
            durationMinutes: _selectedDurationMinutes,
          );

      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Rendez-vous modifié (${DateFormat('d MMM', 'fr_FR').format(_selectedDate)} à $_selectedTimeSlot).',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w600,
            ),
          ),
          backgroundColor: Colors.black,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          margin: const EdgeInsets.all(16),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      final cleanMsg = e.toString().replaceFirst('Exception:', '').trim();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            cleanMsg.isNotEmpty
                ? cleanMsg
                : 'Impossible de modifier ce rendez-vous.',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w600,
            ),
          ),
          backgroundColor: Colors.red.shade800,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          margin: const EdgeInsets.all(16),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.appointment;
    final userModel = ref.watch(userModelProvider).value;
    final activeSalonId = app.salonId.trim().isNotEmpty
        ? app.salonId.trim()
        : (userModel?.activeSalonId?.trim() ?? '');

    final servicesAsync = activeSalonId.isNotEmpty
        ? ref.watch(salonServicesProvider(activeSalonId))
        : ref.watch(coiffeurServicesProvider(app.coiffeurId));
    final services = servicesAsync.value ?? const <PrestationModel>[];

    // Génération des créneaux pour la date sélectionnée
    final generatedSlots = userModel != null && userModel.isPro
        ? generateTimeSlotsForDay(
            date: _selectedDate,
            duration: userModel.slotDuration,
            weeklySchedule: userModel.scheduleForSalon(activeSalonId),
            defaultOpenTime: userModel.openTime,
            defaultCloseTime: userModel.closeTime,
            defaultClosedDays: userModel.closedDays,
          )
        : _defaultTimeBlocks;

    final allSlots = <String>{
      ...(_selectedTimeSlot.isNotEmpty ? [_selectedTimeSlot] : <String>[]),
      ...(generatedSlots.isNotEmpty ? generatedSlots : _defaultTimeBlocks),
    }.toList()
      ..sort();

    final blockingAppointmentsAsync = ref.watch(
      coiffeurDayBlockingAppointmentsProvider(
        (date: _selectedDate, coiffeurId: app.coiffeurId),
      ),
    );
    final blockingAppointments =
        blockingAppointmentsAsync.value ?? const <AppointmentModel>[];

    bool isSlotOverlapping(String slot) {
      final slotStart = combineDateAndSlot(_selectedDate, slot);
      final slotEnd =
          slotStart.add(Duration(minutes: _selectedDurationMinutes));
      for (final other in blockingAppointments) {
        if (other.id == app.id) continue;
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

    final formattedDate = _capitalize(
      DateFormat('EEEE d MMMM yyyy', 'fr_FR').format(_selectedDate),
    );

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.88,
      ),
      child: Container(
        padding: const EdgeInsets.fromLTRB(24, 14, 24, 24),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 18),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const Text(
                  'Modifier le rendez-vous',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: Colors.black,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${_formatAppointmentPrice(_selectedPrice)} · ${_selectedDurationMinutes >= 60 ? '${_selectedDurationMinutes ~/ 60}h${(_selectedDurationMinutes % 60) == 0 ? '' : (_selectedDurationMinutes % 60).toString().padLeft(2, '0')}' : '$_selectedDurationMinutes min'}',
                  style: TextStyle(
                    fontSize: 13.5,
                    color: Colors.grey.shade600,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 20),

                // 1. PRESTATION
                Text(
                  'PRESTATION',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Colors.grey.shade500,
                    letterSpacing: 1.1,
                  ),
                ),
                const SizedBox(height: 8),
                if (services.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8F8FA),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.grey.shade300),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        isExpanded: true,
                        dropdownColor: Colors.white,
                        value: services.any((s) => s.id == _selectedServiceId)
                            ? _selectedServiceId
                            : null,
                        hint: Text(
                          _selectedServiceName,
                          style: const TextStyle(
                            color: Colors.black,
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                          ),
                        ),
                        items: services.map((service) {
                          return DropdownMenuItem<String>(
                            value: service.id,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    service.name,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.black,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 14,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '${service.duration} · ${service.formattedPrice}',
                                  style: TextStyle(
                                    color: Colors.grey.shade600,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                        onChanged: (selectedId) {
                          if (selectedId == null) return;
                          final picked = services.firstWhere(
                            (s) => s.id == selectedId,
                          );
                          setState(() {
                            _selectedServiceId = picked.id;
                            _selectedServiceName = picked.name;
                            _selectedPrice = picked.price;
                            _selectedDurationMinutes =
                                getDurationMinutes(picked);
                          });
                        },
                      ),
                    ),
                  )
                else
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8F8FA),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.grey.shade200),
                    ),
                    child: Text(
                      _selectedServiceName,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: Colors.black,
                      ),
                    ),
                  ),

                const SizedBox(height: 20),

                // 2. DATE
                Text(
                  'DATE',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Colors.grey.shade500,
                    letterSpacing: 1.1,
                  ),
                ),
                const SizedBox(height: 8),
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: _pickDate,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.grey.shade300),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.calendar_today_outlined,
                          size: 18,
                          color: Colors.black,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            formattedDate,
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                              color: Colors.black,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          color: Colors.grey.shade500,
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 20),

                // 3. CRÉNEAU HORAIRE
                Text(
                  'CRÉNEAU HORAIRE',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Colors.grey.shade500,
                    letterSpacing: 1.1,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: allSlots.map((slot) {
                    final isSelected = _selectedTimeSlot == slot;
                    final isTaken = isSlotOverlapping(slot);

                    return GestureDetector(
                      onTap: isTaken
                          ? null
                          : () => setState(() => _selectedTimeSlot = slot),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 140),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? Colors.black
                              : (isTaken
                                  ? Colors.grey.shade100
                                  : Colors.white),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isSelected
                                ? Colors.black
                                : (isTaken
                                    ? Colors.grey.shade200
                                    : Colors.grey.shade300),
                          ),
                        ),
                        child: Text(
                          slot,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: isSelected
                                ? Colors.white
                                : (isTaken
                                    ? Colors.grey.shade400
                                    : Colors.black),
                            decoration:
                                isTaken ? TextDecoration.lineThrough : null,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),

                const SizedBox(height: 26),

                // BOUTON ENREGISTRER
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton(
                    onPressed: _isSaving ? null : _saveChanges,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.black,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: _isSaving
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2,
                            ),
                          )
                        : const Text(
                            'Enregistrer les modifications',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                  ),
                ),
              ],
            ),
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
      return Text(
        directName,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }

    // Ne jamais lire users/{clientId} si c'est un RDV de passage ('MANUAL') ou 'ADMIN'
    if (appointment.isManual || appointment.isSyntheticClient) {
      return Text(
        'Client de passage',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }

    final resolved = ref.watch(_clientNameProvider(appointment.clientId));
    final fallback = appointment.clientId.length > 5
        ? 'Client #${appointment.clientId.substring(0, 5)}'
        : 'Client #${appointment.clientId}';

    return Text(
      resolved.value ?? fallback,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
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
      return Text(
        directName,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }

    final serviceId = appointment.serviceId?.trim() ?? '';
    if (serviceId.isEmpty) {
      return Text(
        'Prestation',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }

    final resolved = ref.watch(_serviceNameProvider(serviceId));
    return Text(
      resolved.value ?? 'Prestation',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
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

/// BottomSheet épuré "Nouveau RDV de passage" ou "Nouveau RDV" (si pré-rempli depuis le Fichier client).
class _CreateManualAppointmentBottomSheet extends ConsumerStatefulWidget {
  final DateTime initialDate;
  final String? initialTimeSlot;
  final String coiffeurId;
  final String salonId;
  final String? preselectedClientId;
  final String? preselectedClientName;
  final String? preselectedClientPhone;

  const _CreateManualAppointmentBottomSheet({
    required this.initialDate,
    this.initialTimeSlot,
    required this.coiffeurId,
    required this.salonId,
    this.preselectedClientId,
    this.preselectedClientName,
    this.preselectedClientPhone,
  });

  @override
  ConsumerState<_CreateManualAppointmentBottomSheet> createState() =>
      _CreateManualAppointmentBottomSheetState();
}

class _CreateManualAppointmentBottomSheetState
    extends ConsumerState<_CreateManualAppointmentBottomSheet> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _notesController = TextEditingController();

  late DateTime _selectedDate;
  String? _selectedTimeSlot;
  String? _selectedServiceId;
  String _selectedSource = 'sur_place';
  bool _isSaving = false;

  bool get _isRegisteredClient =>
      widget.preselectedClientId != null &&
      widget.preselectedClientId!.trim().isNotEmpty;

  static const List<({String key, String label})> _sourceOptions = [
    (key: 'sur_place', label: 'Sur place'),
    (key: 'instagram', label: 'Instagram'),
    (key: 'telephone', label: 'Téléphone'),
    (key: 'autre', label: 'Autre'),
  ];

  @override
  void initState() {
    super.initState();
    _selectedDate = DateTime(
      widget.initialDate.year,
      widget.initialDate.month,
      widget.initialDate.day,
    );
    _selectedTimeSlot = widget.initialTimeSlot?.trim().isNotEmpty == true
        ? widget.initialTimeSlot!.trim()
        : null;
    if (widget.preselectedClientName != null &&
        widget.preselectedClientName!.trim().isNotEmpty) {
      _nameController.text = widget.preselectedClientName!.trim();
    }
    if (widget.preselectedClientPhone != null &&
        widget.preselectedClientPhone!.trim().isNotEmpty) {
      _phoneController.text = widget.preselectedClientPhone!.trim();
    }
    if (_isRegisteredClient) {
      _selectedSource = 'en_ligne';
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 2),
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

    if (picked != null && mounted) {
      setState(() {
        _selectedDate = DateTime(picked.year, picked.month, picked.day);
      });
    }
  }

  Future<void> _submit(PrestationModel? selectedService) async {
    if (_isSaving) return;
    if (!_formKey.currentState!.validate()) return;

    if (selectedService == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Veuillez sélectionner une prestation.',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
          ),
          backgroundColor: Colors.red.shade800,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          margin: const EdgeInsets.all(16),
        ),
      );
      return;
    }

    if (_selectedTimeSlot == null || _selectedTimeSlot!.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Veuillez choisir un créneau horaire disponible.',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
          ),
          backgroundColor: Colors.red.shade800,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          margin: const EdgeInsets.all(16),
        ),
      );
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() => _isSaving = true);

    try {
      final userModel = ref.read(userModelProvider).value;
      final activeSalon = ref.read(activeSalonProvider);
      final coiffeurName = (activeSalon?.name.trim().isNotEmpty == true)
          ? activeSalon!.name.trim()
          : ((userModel?.displayName.trim().isNotEmpty == true)
              ? userModel!.displayName.trim()
              : 'Salon Sniplink');

      final durationMins = getDurationMinutes(selectedService);
      final start = combineDateAndSlot(_selectedDate, _selectedTimeSlot!);
      final end = start.add(Duration(minutes: durationMins));

      await ref.read(bookingProvider.notifier).createManualAppointment(
            clientId: _isRegisteredClient
                ? widget.preselectedClientId!.trim()
                : 'MANUAL',
            isManual: !_isRegisteredClient,
            clientName: _nameController.text.trim(),
            coiffeurId: widget.coiffeurId,
            coiffeurName: coiffeurName,
            salonId: widget.salonId,
            serviceId: selectedService.id,
            serviceName: selectedService.name,
            price: selectedService.price,
            durationMinutes: durationMins,
            date: _selectedDate,
            timeSlot: _selectedTimeSlot!,
            source: _isRegisteredClient ? 'en_ligne' : _selectedSource,
            clientPhone: _phoneController.text.trim(),
            notes: _notesController.text.trim(),
          );

      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            _isRegisteredClient
                ? 'Rendez-vous réservé (${formatTimeRange(start, end)}).'
                : 'RDV de passage ajouté (${formatTimeRange(start, end)}).',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w600,
            ),
          ),
          backgroundColor: Colors.black,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          margin: const EdgeInsets.all(16),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      final cleanMsg = e.toString().replaceFirst('Exception:', '').trim();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            cleanMsg.isNotEmpty
                ? cleanMsg
                : 'Impossible d\'ajouter ce rendez-vous.',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w600,
            ),
          ),
          backgroundColor: Colors.red.shade800,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          margin: const EdgeInsets.all(16),
        ),
      );
    }
  }

  InputDecoration _fieldDecoration({
    required String hint,
    IconData? prefixIcon,
  }) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(
        fontSize: 14,
        color: Colors.grey.shade400,
        fontWeight: FontWeight.w400,
      ),
      prefixIcon: prefixIcon != null
          ? Icon(prefixIcon, size: 18, color: Colors.grey.shade600)
          : null,
      filled: true,
      fillColor: const Color(0xFFF7F7F8),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: Colors.grey.shade200),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Colors.black, width: 1.4),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Colors.redAccent),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Colors.redAccent, width: 1.4),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final userModel = ref.watch(userModelProvider).value;
    final servicesAsync = widget.salonId.trim().isNotEmpty
        ? ref.watch(salonServicesProvider(widget.salonId.trim()))
        : ref.watch(coiffeurServicesProvider(widget.coiffeurId));
    final services = servicesAsync.value ?? const <PrestationModel>[];

    // Sélectionne automatiquement la première prestation si aucune n'est encore choisie
    PrestationModel? selectedService;
    if (services.isNotEmpty) {
      if (_selectedServiceId != null &&
          services.any((s) => s.id == _selectedServiceId)) {
        selectedService =
            services.firstWhere((s) => s.id == _selectedServiceId);
      } else {
        selectedService = services.first;
      }
    }

    final durationMins =
        selectedService != null ? getDurationMinutes(selectedService) : 30;
    final serviceColor = selectedService != null
        ? (ServiceColorPalette.parseHex(selectedService.color) ??
            ServiceColorPalette.deterministicFromName(selectedService.name))
        : ServiceColorPalette.entries.first.color;

    // Créneaux générés pour la date choisie
    final generatedSlots = userModel != null && userModel.isPro
        ? generateTimeSlotsForDay(
            date: _selectedDate,
            duration: 30,
            weeklySchedule: userModel.scheduleForSalon(widget.salonId),
            defaultOpenTime: userModel.openTime,
            defaultCloseTime: userModel.closeTime,
            defaultClosedDays: userModel.closedDays,
          )
        : _defaultTimeBlocks;

    final allSlots = <String>{
      if (_selectedTimeSlot != null && _selectedTimeSlot!.isNotEmpty)
        _selectedTimeSlot!,
      ...(generatedSlots.isNotEmpty ? generatedSlots : _defaultTimeBlocks),
    }.toList()
      ..sort();

    final blockingAppointmentsAsync = ref.watch(
      coiffeurDayBlockingAppointmentsProvider(
        (date: _selectedDate, coiffeurId: widget.coiffeurId),
      ),
    );
    final blockingAppointments =
        blockingAppointmentsAsync.value ?? const <AppointmentModel>[];

    bool isSlotOverlapping(String slot) {
      final slotStart = combineDateAndSlot(_selectedDate, slot);
      final slotEnd = slotStart.add(Duration(minutes: durationMins));
      for (final other in blockingAppointments) {
        if (hasTimeOverlap(
          newStart: slotStart,
          newEnd: slotEnd,
          existingStart: getStartTime(other),
          existingEnd: getEndTime(other),
        )) {
          return true;
        }
      }
      return false;
    }

    // Si aucun créneau sélectionné, pré-sélectionne le premier créneau libre
    final effectiveSlot = (_selectedTimeSlot != null &&
            allSlots.contains(_selectedTimeSlot) &&
            !isSlotOverlapping(_selectedTimeSlot!))
        ? _selectedTimeSlot
        : allSlots.cast<String?>().firstWhere(
              (s) => s != null && !isSlotOverlapping(s),
              orElse: () => null,
            );
    if (_selectedTimeSlot == null && effectiveSlot != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _selectedTimeSlot == null) {
          setState(() => _selectedTimeSlot = effectiveSlot);
        }
      });
    }

    final previewSlot = _selectedTimeSlot ?? effectiveSlot;
    String? previewText;
    if (previewSlot != null && selectedService != null) {
      final start = combineDateAndSlot(_selectedDate, previewSlot);
      final end = start.add(Duration(minutes: durationMins));
      previewText =
          '${formatTimeRange(start, end)}  ·  ${selectedService.formattedPrice}';
    }

    final formattedDate = _capitalize(
      DateFormat('EEEE d MMMM yyyy', 'fr_FR').format(_selectedDate),
    );

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.90,
      ),
      child: Container(
        padding: const EdgeInsets.fromLTRB(24, 14, 24, 24),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 18),
                      decoration: BoxDecoration(
                        color: Colors.grey.shade300,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),

                  Text(
                    _isRegisteredClient
                        ? 'Nouveau rendez-vous'
                        : 'Nouveau RDV de passage',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: Colors.black,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _isRegisteredClient
                        ? 'Réservation directe pour ${_nameController.text.trim()}.'
                        : 'Blocage nominatif rapide (Instagram, téléphone, sur place).',
                    style: TextStyle(
                      fontSize: 13,
                      color: Colors.grey.shade600,
                    ),
                  ),
                  const SizedBox(height: 20),

                  // 1. NOM / PSEUDO (OBLIGATOIRE)
                  Text(
                    'NOM OU PSEUDO *',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Colors.grey.shade500,
                      letterSpacing: 1.1,
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: _nameController,
                    cursorColor: Colors.black,
                    textCapitalization: TextCapitalization.words,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: Colors.black,
                    ),
                    decoration: _fieldDecoration(
                      hint: 'Ex : Lucas ou @lucas.djn',
                      prefixIcon: Icons.person_outline_rounded,
                    ),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Veuillez saisir un nom ou un pseudo';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 18),

                  // 2. PRESTATION
                  Text(
                    'PRESTATION',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Colors.grey.shade500,
                      letterSpacing: 1.1,
                    ),
                  ),
                  const SizedBox(height: 6),
                  if (services.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF7F7F8),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.grey.shade200),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          isExpanded: true,
                          dropdownColor: Colors.white,
                          value: selectedService?.id,
                          items: services.map((service) {
                            final dotColor =
                                ServiceColorPalette.parseHex(service.color) ??
                                    ServiceColorPalette.deterministicFromName(
                                      service.name,
                                    );
                            return DropdownMenuItem<String>(
                              value: service.id,
                              child: Row(
                                children: [
                                  Container(
                                    width: 10,
                                    height: 10,
                                    decoration: BoxDecoration(
                                      color: dotColor,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      service.name,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.black,
                                        fontWeight: FontWeight.w600,
                                        fontSize: 14,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    '${formatDurationText(getDurationMinutes(service))} · ${service.formattedPrice}',
                                    style: TextStyle(
                                      color: Colors.grey.shade600,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }).toList(),
                          onChanged: (id) {
                            if (id == null) return;
                            setState(() {
                              _selectedServiceId = id;
                            });
                          },
                        ),
                      ),
                    )
                  else
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF7F7F8),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.grey.shade200),
                      ),
                      child: Text(
                        'Aucune prestation configurée. Ajoutez-en une depuis votre profil.',
                        style: TextStyle(
                          fontSize: 13,
                          color: Colors.grey.shade600,
                        ),
                      ),
                    ),
                  const SizedBox(height: 18),

                  // 3. DATE & HEURE DE DÉBUT + APERÇU PLAGE CALCULÉE
                  Text(
                    'DATE & HEURE',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Colors.grey.shade500,
                      letterSpacing: 1.1,
                    ),
                  ),
                  const SizedBox(height: 6),
                  InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: _pickDate,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 13,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.grey.shade300),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.calendar_today_outlined,
                            size: 17,
                            color: Colors.black,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              formattedDate,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: Colors.black,
                              ),
                            ),
                          ),
                          Icon(
                            Icons.chevron_right_rounded,
                            color: Colors.grey.shade500,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: allSlots.map((slot) {
                      final isTaken = isSlotOverlapping(slot);
                      final isSelected =
                          !isTaken && _selectedTimeSlot == slot;

                      return GestureDetector(
                        onTap: isTaken
                            ? null
                            : () => setState(() => _selectedTimeSlot = slot),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 140),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 13,
                            vertical: 9,
                          ),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? Colors.black
                                : (isTaken
                                    ? Colors.grey.shade100
                                    : Colors.white),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: isSelected
                                  ? Colors.black
                                  : (isTaken
                                      ? Colors.grey.shade200
                                      : Colors.grey.shade300),
                            ),
                          ),
                          child: Text(
                            slot,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: isSelected
                                  ? Colors.white
                                  : (isTaken
                                      ? Colors.grey.shade400
                                      : Colors.black),
                              decoration:
                                  isTaken ? TextDecoration.lineThrough : null,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),

                  if (previewText != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: serviceColor.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: serviceColor.withValues(alpha: 0.28),
                          width: 0.9,
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: serviceColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              previewText,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                                color: Colors.black,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  if (!_isRegisteredClient) ...[
                    const SizedBox(height: 18),

                    // 4. ORIGINE (PUCES RAPIDES)
                    Text(
                      'ORIGINE',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Colors.grey.shade500,
                        letterSpacing: 1.1,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _sourceOptions.map((opt) {
                        final isSelected = _selectedSource == opt.key;
                        return GestureDetector(
                          onTap: () =>
                              setState(() => _selectedSource = opt.key),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 140),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 13,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected ? Colors.black : Colors.white,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: isSelected
                                    ? Colors.black
                                    : Colors.grey.shade300,
                              ),
                            ),
                            child: Text(
                              opt.label,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color:
                                    isSelected ? Colors.white : Colors.black87,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ],

                  const SizedBox(height: 18),

                  // 5. TÉLÉPHONE & NOTE COURTE (OPTIONNELS)
                  Text(
                    'TÉLÉPHONE & NOTE (OPTIONNEL)',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Colors.grey.shade500,
                      letterSpacing: 1.1,
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: _phoneController,
                    keyboardType: TextInputType.phone,
                    cursorColor: Colors.black,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w500,
                      color: Colors.black,
                    ),
                    decoration: _fieldDecoration(
                      hint: 'Téléphone (optionnel)',
                      prefixIcon: Icons.phone_outlined,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _notesController,
                    cursorColor: Colors.black,
                    minLines: 1,
                    maxLines: 3,
                    textCapitalization: TextCapitalization.sentences,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w500,
                      color: Colors.black,
                    ),
                    decoration: _fieldDecoration(
                      hint: 'Note courte (ex : dégradé bas, barbe...)',
                      prefixIcon: Icons.notes_rounded,
                    ),
                  ),

                  const SizedBox(height: 22),

                  // BOUTON VALIDER
                  SizedBox(
                    height: 52,
                    child: ElevatedButton(
                      onPressed:
                          _isSaving ? null : () => _submit(selectedService),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.black,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: _isSaving
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                color: Colors.white,
                                strokeWidth: 2,
                              ),
                            )
                          : const Text(
                              'Ajouter le rendez-vous',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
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
}
