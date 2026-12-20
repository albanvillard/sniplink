import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/appointment_model.dart';
import '../models/prestation_model.dart';
import '../models/user_model.dart';
import '../repositories/auth_repository.dart';
import '../utils/appointment_utils.dart';
import 'barber_provider.dart';
import 'calendar_provider.dart';
import 'prestation_provider.dart';

/// Normalise un statut de rendez-vous de manière insensible à la casse et aux accents.
String normalizeCrmStatus(String raw) {
  final lower = raw
      .toLowerCase()
      .trim()
      .replaceAll('é', 'e')
      .replaceAll('è', 'e')
      .replaceAll('ê', 'e')
      .replaceAll('ë', 'e')
      .replaceAll('à', 'a')
      .replaceAll('â', 'a')
      .replaceAll('ù', 'u')
      .replaceAll('û', 'u')
      .replaceAll('î', 'i')
      .replaceAll('ï', 'i')
      .replaceAll('ô', 'o');

  if (lower == 'blocked' || lower == 'pause') return 'blocked';
  if (lower == 'cancelled' || lower == 'annule') return 'cancelled';
  if (lower == 'absent' || lower == 'no_show' || lower == 'noshow') {
    return 'absent';
  }
  if (lower == 'completed' || lower == 'termine') return 'completed';
  if (lower == 'confirmed' || lower == 'confirme') return 'confirmed';
  return 'pending';
}

bool _isCrmActiveStatus(String status) {
  final norm = normalizeCrmStatus(status);
  return norm != 'blocked' && norm != 'cancelled' && norm != 'absent';
}

bool _isSyntheticOrManual(AppointmentModel app) {
  final upperId = app.clientId.trim().toUpperCase();
  return app.isManual ||
      upperId.isEmpty ||
      upperId == 'MANUAL' ||
      upperId == 'ADMIN';
}

/// Cache Riverpod par `clientId` pour éviter les rechargements Firestore répétitifs
/// lorsque le stream `appointments` émet une mise à jour.
/// Ne lit JAMAIS `users/MANUAL` ni `users/ADMIN`.
final crmUserProfileProvider =
    FutureProvider.family<UserModel?, String>((ref, clientId) async {
  final cleanId = clientId.trim();
  final upperId = cleanId.toUpperCase();
  if (cleanId.isEmpty || upperId == 'MANUAL' || upperId == 'ADMIN') {
    return null;
  }

  try {
    final doc = await FirebaseFirestore.instance
        .collection('users')
        .doc(cleanId)
        .get();
    if (doc.exists && doc.data() != null) {
      return UserModel.fromMap({
        ...doc.data()!,
        'id': doc.id,
      });
    }
  } catch (_) {}
  return null;
});

/// Modèle enrichi représentant un client inscrit dans le Fichier client Pro,
/// agrégé en mémoire à partir des `appointments` du coiffeur et de `users/{clientId}`.
class CrmClient {
  final String id;
  final String name;
  final String email;
  final String? phone;
  final String? photoUrl;
  final int totalAppointments;
  final int upcomingCount;
  final double totalRevenue;
  final double averageBasket;
  final String? favoriteServiceName;
  final Color? favoriteServiceColor;
  final DateTime? lastAppointmentDate;
  final DateTime? firstAppointmentDate;
  final AppointmentModel? nextAppointment;
  final int? averageIntervalDays;
  final int absentCount;
  final int cancelledCount;
  final String? lastServiceName;
  final List<AppointmentModel> appointments;

  const CrmClient({
    required this.id,
    required this.name,
    this.email = '',
    this.phone,
    this.photoUrl,
    this.totalAppointments = 0,
    this.upcomingCount = 0,
    this.totalRevenue = 0.0,
    this.averageBasket = 0.0,
    this.favoriteServiceName,
    this.favoriteServiceColor,
    this.lastAppointmentDate,
    this.firstAppointmentDate,
    this.nextAppointment,
    this.averageIntervalDays,
    this.absentCount = 0,
    this.cancelledCount = 0,
    this.lastServiceName,
    this.appointments = const [],
  });

  String get firstName {
    final cleaned = name.trim();
    if (cleaned.isEmpty) return '';
    final parts = cleaned.split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
    return parts.isNotEmpty ? parts.first : cleaned;
  }

  String get initials {
    final cleaned = name.trim();
    if (cleaned.isEmpty) return 'C';
    final parts =
        cleaned.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.length >= 2) {
      return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    }
    return cleaned[0].toUpperCase();
  }

  bool get hasPhone => phone != null && phone!.trim().isNotEmpty;

  int get totalReliabilityIssues => absentCount + cancelledCount;

  /// Client régulier : >= 3 RDV actifs.
  bool get isRegular => totalAppointments >= 3;

  /// Client nouveau : 1 seul RDV actif OU 1er RDV dans les 30 derniers jours.
  bool isNew(DateTime now) {
    if (totalAppointments == 1) return true;
    if (firstAppointmentDate != null) {
      final diffDays = now.difference(firstAppointmentDate!).inDays;
      return diffDays >= 0 && diffDays <= 30;
    }
    return false;
  }

  /// Client à relancer : dernière visite > 30 jours et aucun RDV à venir.
  bool needsFollowUp(DateTime now) {
    if (nextAppointment != null) return false;
    if (lastAppointmentDate == null) return false;
    return now.difference(lastAppointmentDate!).inDays > 30;
  }

  /// Client avec au moins 1 absence ou 1 annulation.
  bool get hasCancellationOrAbsence => absentCount > 0 || cancelledCount > 0;

  /// Alerte fiabilité forte : >= 2 absences.
  bool get hasHighAbsenceAlert => absentCount >= 2;

  /// Date de référence pour le tri "Visite récente" (prochain RDV ou dernière visite ou dernier RDV).
  DateTime? get sortRecentDate {
    if (nextAppointment != null) return getStartTime(nextAppointment!);
    if (lastAppointmentDate != null) return lastAppointmentDate;
    if (appointments.isNotEmpty) return getStartTime(appointments.first);
    return null;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CrmClient &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          name == other.name &&
          phone == other.phone &&
          email == other.email &&
          photoUrl == other.photoUrl &&
          totalAppointments == other.totalAppointments &&
          upcomingCount == other.upcomingCount &&
          totalRevenue == other.totalRevenue &&
          absentCount == other.absentCount &&
          cancelledCount == other.cancelledCount &&
          appointments.length == other.appointments.length;

  @override
  int get hashCode => Object.hash(
        id,
        name,
        phone,
        email,
        photoUrl,
        totalAppointments,
        upcomingCount,
        totalRevenue,
        absentCount,
        cancelledCount,
        appointments.length,
      );
}

/// Résultat agrégé pour le Fichier client :
/// - `clients` : uniquement les comptes inscrits (jamais `MANUAL` ni `ADMIN`).
/// - `walkInAppointments` : RDV de passage (`MANUAL`) en lecture seule, sans création de fiche client.
class SalonClientsData {
  final List<CrmClient> clients;
  final List<AppointmentModel> walkInAppointments;

  const SalonClientsData({
    this.clients = const [],
    this.walkInAppointments = const [],
  });
}

/// Provider principal du Fichier client Pro :
/// réutilise le stream `.snapshots()` de `coiffeurAppointmentsProvider(uid)` (aucun nouvel index Firestore),
/// filtre en mémoire sur l'espace actif (`activeSalonId`), enrichit en parallèle depuis `users/{clientId}`
/// avec cache Riverpod (`crmUserProfileProvider`), et calcule tous les KPIs individuels.
final salonClientsDataProvider = FutureProvider<SalonClientsData>((ref) async {
  final userModel = ref.watch(userModelProvider).value;
  final activeSalon = ref.watch(activeSalonProvider);
  final authUid = FirebaseAuth.instance.currentUser?.uid ??
      ref.watch(authStateChangesProvider).value?.uid ??
      '';

  final currentUserId =
      (userModel != null && userModel.id.isNotEmpty) ? userModel.id : authUid;
  final activeSalonId =
      (userModel?.activeSalonId?.trim().isNotEmpty == true)
          ? userModel!.activeSalonId!.trim()
          : (activeSalon?.id.trim() ?? '');

  if (currentUserId.isEmpty) {
    return const SalonClientsData();
  }

  // Écoute réactive du stream des RDV du coiffeur connecté
  final allAppointments =
      await ref.watch(coiffeurAppointmentsProvider(currentUserId).future);

  // Prestations pour la résolution des couleurs de prestation favorite
  final servicesList = (activeSalonId.isNotEmpty
          ? ref.watch(salonServicesProvider(activeSalonId)).value
          : ref.watch(coiffeurServicesProvider(currentUserId)).value) ??
      const <PrestationModel>[];
  final servicesById = <String, PrestationModel>{
    for (final s in servicesList) s.id: s,
  };
  final servicesByName = <String, PrestationModel>{
    for (final s in servicesList) s.name.toLowerCase().trim(): s,
  };

  final Map<String, List<AppointmentModel>> appointmentsByClient = {};
  final List<AppointmentModel> walkInAppointments = [];

  for (final app in allAppointments) {
    if (normalizeCrmStatus(app.status) == 'blocked') continue;

    // Isolation par espace actif (conserve les anciens RDV sans salonId)
    if (activeSalonId.isNotEmpty &&
        app.salonId.trim().isNotEmpty &&
        app.salonId.trim() != activeSalonId) {
      continue;
    }

    final upperId = app.clientId.trim().toUpperCase();
    if (upperId == 'ADMIN' || upperId.isEmpty) continue;

    if (_isSyntheticOrManual(app)) {
      walkInAppointments.add(app);
      continue;
    }

    appointmentsByClient.putIfAbsent(app.clientId.trim(), () => []).add(app);
  }

  walkInAppointments.sort((a, b) => getStartTime(b).compareTo(getStartTime(a)));

  if (appointmentsByClient.isEmpty) {
    return SalonClientsData(
      clients: const <CrmClient>[],
      walkInAppointments: walkInAppointments,
    );
  }

  // Enrichissement en parallèle avec cache Riverpod (`crmUserProfileProvider`)
  final clientIds = appointmentsByClient.keys.toList();
  final profiles = await Future.wait(
    clientIds.map((uid) async {
      try {
        return await ref.read(crmUserProfileProvider(uid).future);
      } catch (_) {
        return null;
      }
    }),
  );

  final now = DateTime.now();
  final List<CrmClient> clients = [];

  for (int i = 0; i < clientIds.length; i++) {
    final clientId = clientIds[i];
    final clientUser = profiles[i];
    final clientAppointments = List<AppointmentModel>.from(
      appointmentsByClient[clientId] ?? const <AppointmentModel>[],
    )..sort((a, b) => getStartTime(b).compareTo(getStartTime(a)));

    // Partitionnement statuts
    int absentCount = 0;
    int cancelledCount = 0;
    final List<AppointmentModel> activeAppointments = [];

    for (final app in clientAppointments) {
      final norm = normalizeCrmStatus(app.status);
      if (norm == 'absent') {
        absentCount++;
      } else if (norm == 'cancelled') {
        cancelledCount++;
      } else if (_isCrmActiveStatus(app.status)) {
        activeAppointments.add(app);
      }
    }

    // CA, panier moyen, prestation favorite
    double totalRevenue = 0.0;
    final Map<String, ({int count, String displayName, String? serviceId})>
        serviceFrequency = {};

    final List<AppointmentModel> pastActive = [];
    final List<AppointmentModel> futureActive = [];

    for (final app in activeAppointments) {
      totalRevenue += app.price;
      final start = getStartTime(app);
      if (!start.isAfter(now)) {
        pastActive.add(app);
      } else {
        futureActive.add(app);
      }

      final resolvedServiceName = (app.serviceName?.trim().isNotEmpty == true)
          ? app.serviceName!.trim()
          : (servicesById[app.serviceId?.trim() ?? '']?.name ?? 'Prestation');
      final svcKey = resolvedServiceName.toLowerCase().trim();
      final prev = serviceFrequency[svcKey];
      serviceFrequency[svcKey] = (
        count: (prev?.count ?? 0) + 1,
        displayName: resolvedServiceName,
        serviceId: app.serviceId ?? prev?.serviceId,
      );
    }

    pastActive.sort((a, b) => getStartTime(b).compareTo(getStartTime(a)));
    futureActive.sort((a, b) => getStartTime(a).compareTo(getStartTime(b)));

    final DateTime? lastVisitDate =
        pastActive.isNotEmpty ? getStartTime(pastActive.first) : null;
    final AppointmentModel? nextAppointment =
        futureActive.isNotEmpty ? futureActive.first : null;

    DateTime? firstVisitDate;
    if (activeAppointments.isNotEmpty) {
      final sortedAsc = List<AppointmentModel>.from(activeAppointments)
        ..sort((a, b) => getStartTime(a).compareTo(getStartTime(b)));
      firstVisitDate = getStartTime(sortedAsc.first);
    }

    // Rythme moyen (écart moyen en jours entre les visites actives passées si >= 2 ;
    // retourne 0 si tous les RDV ont eu lieu le même jour / écart moyen < 1 jour)
    int? averageIntervalDays;
    if (pastActive.length >= 2) {
      final pastAsc = List<AppointmentModel>.from(pastActive)
        ..sort((a, b) => getStartTime(a).compareTo(getStartTime(b)));
      int totalGapDays = 0;
      for (int j = 1; j < pastAsc.length; j++) {
        final d1 = getStartTime(pastAsc[j - 1]);
        final d2 = getStartTime(pastAsc[j]);
        final gap = DateTime(d2.year, d2.month, d2.day)
            .difference(DateTime(d1.year, d1.month, d1.day))
            .inDays;
        totalGapDays += gap < 0 ? 0 : gap;
      }
      final avgExact = totalGapDays / (pastAsc.length - 1);
      averageIntervalDays = avgExact < 1.0 ? 0 : avgExact.round();
    }

    // Prestation favorite + couleur
    String? favServiceName;
    Color? favServiceColor;
    if (serviceFrequency.isNotEmpty) {
      final best = serviceFrequency.values.reduce(
        (a, b) => b.count > a.count ? b : a,
      );
      favServiceName = best.displayName;
      favServiceColor = ServiceColorPalette.resolveForAppointment(
        serviceId: best.serviceId,
        serviceName: best.displayName,
        servicesById: servicesById,
        servicesByName: servicesByName,
      );
    }

    final int activeCount = activeAppointments.length;
    final double averageBasket =
        activeCount > 0 ? totalRevenue / activeCount : 0.0;

    // Résolution robuste nom, téléphone, email, photo (avec repli sur les RDV si doc users absent/incomplet)
    final fullNameFromUser =
        '${clientUser?.firstName ?? ''} ${clientUser?.lastName ?? ''}'.trim();
    final nameFromAppointments = clientAppointments
        .map((a) => a.clientName?.trim() ?? '')
        .firstWhere((n) => n.isNotEmpty, orElse: () => '');
    final shortId = clientId.length > 5 ? clientId.substring(0, 5) : clientId;

    final resolvedName =
        (clientUser != null && clientUser.displayName.trim().isNotEmpty)
            ? clientUser.displayName.trim()
            : (fullNameFromUser.isNotEmpty
                ? fullNameFromUser
                : (nameFromAppointments.isNotEmpty
                    ? nameFromAppointments
                    : 'Client #$shortId'));

    final phoneFromUser = clientUser?.phoneNumber?.trim() ?? '';
    final phoneFromAppointments = clientAppointments
        .map((a) => a.clientPhone?.trim() ?? '')
        .firstWhere((p) => p.isNotEmpty, orElse: () => '');
    final resolvedPhone =
        phoneFromUser.isNotEmpty ? phoneFromUser : phoneFromAppointments;

    final resolvedEmail = clientUser?.email.trim() ?? '';
    final resolvedPhoto = clientUser?.photoBase64?.trim();

    final lastServiceName = pastActive.isNotEmpty
        ? pastActive.first.serviceName
        : (activeAppointments.isNotEmpty
            ? activeAppointments.first.serviceName
            : (clientAppointments.isNotEmpty
                ? clientAppointments.first.serviceName
                : null));

    clients.add(
      CrmClient(
        id: clientId,
        name: resolvedName,
        email: resolvedEmail,
        phone: resolvedPhone.isNotEmpty ? resolvedPhone : null,
        photoUrl: (resolvedPhoto != null && resolvedPhoto.isNotEmpty)
            ? resolvedPhoto
            : null,
        totalAppointments: activeCount,
        upcomingCount: futureActive.length,
        totalRevenue: totalRevenue,
        averageBasket: averageBasket,
        favoriteServiceName: favServiceName,
        favoriteServiceColor: favServiceColor,
        lastAppointmentDate: lastVisitDate,
        firstAppointmentDate: firstVisitDate,
        nextAppointment: nextAppointment,
        averageIntervalDays: averageIntervalDays,
        absentCount: absentCount,
        cancelledCount: cancelledCount,
        lastServiceName: lastServiceName,
        appointments: clientAppointments,
      ),
    );
  }

  // Tri par défaut : prochain RDV ou visite la plus récente en haut
  clients.sort((a, b) {
    final aHasNext = a.nextAppointment != null;
    final bHasNext = b.nextAppointment != null;
    if (aHasNext && !bHasNext) return -1;
    if (!aHasNext && bHasNext) return 1;
    if (aHasNext && bHasNext) {
      return getStartTime(a.nextAppointment!)
          .compareTo(getStartTime(b.nextAppointment!));
    }
    final aDate = a.sortRecentDate;
    final bDate = b.sortRecentDate;
    if (aDate == null && bDate == null) {
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    }
    if (aDate == null) return 1;
    if (bDate == null) return -1;
    return bDate.compareTo(aDate);
  });

  return SalonClientsData(
    clients: clients,
    walkInAppointments: walkInAppointments,
  );
});

/// Provider rétrocompatible retournant la liste des clients inscrits (`AsyncValue<List<CrmClient>>`).
final salonClientsProvider = FutureProvider<List<CrmClient>>((ref) async {
  final data = await ref.watch(salonClientsDataProvider.future);
  return data.clients;
});

/// Provider de l'Annuaire (rétrocompatibilité) : redirige vers `salonClientsProvider`.
final coiffeurClientsProvider =
    FutureProvider.family<List<CrmClient>, String>((ref, coiffeurId) {
  return ref.watch(salonClientsProvider.future);
});

/// Tuple identifiant la relation client / coiffeur pour l'historique.
typedef ClientHistoryQuery = ({String clientId, String coiffeurId});

/// Provider d'Historique : récupère tous les rendez-vous entre un client et un coiffeur
/// dans l'espace actif, triés par date décroissante (du plus récent au plus ancien).
final clientHistoryProvider =
    StreamProvider.family<List<AppointmentModel>, ClientHistoryQuery>(
        (ref, query) {
  final userModel = ref.watch(userModelProvider).value;
  final activeSalon = ref.watch(activeSalonProvider);
  final activeSalonId =
      (userModel?.activeSalonId?.trim().isNotEmpty == true)
          ? userModel!.activeSalonId!.trim()
          : (activeSalon?.id.trim() ?? '');

  final upperClientId = query.clientId.trim().toUpperCase();
  if (query.coiffeurId.trim().isEmpty ||
      upperClientId.isEmpty ||
      upperClientId == 'MANUAL' ||
      upperClientId == 'ADMIN') {
    return Stream.value([]);
  }

  Query<Map<String, dynamic>> firestoreQuery = FirebaseFirestore.instance
      .collection('appointments')
      .where('coiffeurId', isEqualTo: query.coiffeurId)
      .where('clientId', isEqualTo: query.clientId);

  if (activeSalonId.isNotEmpty) {
    firestoreQuery =
        firestoreQuery.where('salonId', isEqualTo: activeSalonId);
  }

  return firestoreQuery.snapshots().map((snapshot) {
    final appointments = snapshot.docs.map((doc) {
      return AppointmentModel.fromMap({
        ...doc.data(),
        'id': doc.id,
      });
    }).toList();

    appointments.sort((a, b) {
      final dateCmp = b.date.compareTo(a.date);
      if (dateCmp != 0) return dateCmp;
      return b.timeSlot.compareTo(a.timeSlot);
    });

    return appointments;
  });
});
