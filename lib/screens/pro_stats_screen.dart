import 'dart:math' as math;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../models/appointment_model.dart';
import '../models/prestation_model.dart';
import '../providers/barber_provider.dart';
import '../providers/calendar_provider.dart';
import '../providers/prestation_provider.dart';
import '../repositories/auth_repository.dart';
import '../utils/appointment_utils.dart';

enum _StatsPeriod { week, month, year }

enum _ChartMetric { revenue, count }

enum _TopServiceSort { revenue, count }

class _ChartBucket {
  final String shortLabel;
  final String fullLabel;
  double revenue = 0.0;
  int count = 0;

  _ChartBucket({
    required this.shortLabel,
    required this.fullLabel,
  });
}

class _ServiceStat {
  final String name;
  final Color color;
  int count = 0;
  double revenue = 0.0;

  _ServiceStat({
    required this.name,
    required this.color,
  });
}

class ProStatsScreen extends ConsumerStatefulWidget {
  const ProStatsScreen({super.key});

  @override
  ConsumerState<ProStatsScreen> createState() => _ProStatsScreenState();
}

class _ProStatsScreenState extends ConsumerState<ProStatsScreen> {
  static const Color _borderColor = Color(0xFFE5E7EB);

  _StatsPeriod _period = _StatsPeriod.month;
  _ChartMetric _chartMetric = _ChartMetric.revenue;
  _TopServiceSort _topSort = _TopServiceSort.revenue;
  DateTime _anchorDate = DateTime.now();
  int? _selectedBarIndex;
  int? _hoveredBarIndex;

  /// Normalise un statut de manière insensible à la casse et aux accents.
  static String _normalizeStatus(String raw) {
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

  static bool _isWalkIn(AppointmentModel app) {
    return app.isManual || app.clientId.trim().toUpperCase() == 'MANUAL';
  }

  static String _normalizeSourceKey(AppointmentModel app) {
    if (!_isWalkIn(app)) return 'en_ligne';
    final raw = (app.source ?? '')
        .toLowerCase()
        .trim()
        .replaceAll('é', 'e')
        .replaceAll('è', 'e');
    switch (raw) {
      case 'instagram':
        return 'instagram';
      case 'telephone':
      case 'tel':
        return 'telephone';
      case 'autre':
        return 'autre';
      case 'sur_place':
      case 'sur place':
      default:
        return 'sur_place';
    }
  }

  static String _formatEuro(double value) {
    if (value == value.roundToDouble()) {
      return '${value.toInt()} €';
    }
    return '${value.toStringAsFixed(2).replaceAll('.', ',')} €';
  }

  static String _formatTotalDuration(int minutes) {
    if (minutes <= 0) return '0h';
    final h = minutes ~/ 60;
    final m = minutes % 60;
    if (h == 0) return '$m min';
    if (m == 0) return '${h}h';
    return '${h}h${m.toString().padLeft(2, '0')}';
  }

  static String _capitalize(String s) {
    if (s.isEmpty) return s;
    return s[0].toUpperCase() + s.substring(1);
  }

  /// Retourne l'intervalle `[start, end[` de la période sélectionnée ainsi que de la période précédente.
  ({DateTime start, DateTime end, DateTime prevStart, DateTime prevEnd})
      _resolvePeriodRanges() {
    final anchor =
        DateTime(_anchorDate.year, _anchorDate.month, _anchorDate.day);

    switch (_period) {
      case _StatsPeriod.week:
        final monday = anchor.subtract(Duration(days: anchor.weekday - 1));
        final nextMonday = monday.add(const Duration(days: 7));
        final prevMonday = monday.subtract(const Duration(days: 7));
        return (
          start: monday,
          end: nextMonday,
          prevStart: prevMonday,
          prevEnd: monday,
        );
      case _StatsPeriod.month:
        final firstOfMonth = DateTime(anchor.year, anchor.month, 1);
        final firstNextMonth = DateTime(anchor.year, anchor.month + 1, 1);
        final firstPrevMonth = DateTime(anchor.year, anchor.month - 1, 1);
        return (
          start: firstOfMonth,
          end: firstNextMonth,
          prevStart: firstPrevMonth,
          prevEnd: firstOfMonth,
        );
      case _StatsPeriod.year:
        final firstOfYear = DateTime(anchor.year, 1, 1);
        final firstNextYear = DateTime(anchor.year + 1, 1, 1);
        final firstPrevYear = DateTime(anchor.year - 1, 1, 1);
        return (
          start: firstOfYear,
          end: firstNextYear,
          prevStart: firstPrevYear,
          prevEnd: firstOfYear,
        );
    }
  }

  String _formatPeriodTitle(DateTime start, DateTime end) {
    switch (_period) {
      case _StatsPeriod.week:
        final sunday = end.subtract(const Duration(days: 1));
        final startFmt = DateFormat('d MMM', 'fr_FR').format(start);
        final endFmt = DateFormat('d MMM yyyy', 'fr_FR').format(sunday);
        return '$startFmt – $endFmt';
      case _StatsPeriod.month:
        return _capitalize(DateFormat('MMMM yyyy', 'fr_FR').format(start));
      case _StatsPeriod.year:
        return '${start.year}';
    }
  }

  void _shiftPeriod(int delta) {
    setState(() {
      _selectedBarIndex = null;
      _hoveredBarIndex = null;
      switch (_period) {
        case _StatsPeriod.week:
          _anchorDate = _anchorDate.add(Duration(days: 7 * delta));
          break;
        case _StatsPeriod.month:
          _anchorDate = DateTime(_anchorDate.year, _anchorDate.month + delta, 1);
          break;
        case _StatsPeriod.year:
          _anchorDate = DateTime(_anchorDate.year + delta, 1, 1);
          break;
      }
    });
  }

  List<_ChartBucket> _buildChartBuckets({
    required List<AppointmentModel> activeAppointments,
    required DateTime start,
    required DateTime end,
    required bool useDailyMonthBuckets,
  }) {
    switch (_period) {
      case _StatsPeriod.week:
        const dayNames = ['Lun', 'Mar', 'Mer', 'Jeu', 'Ven', 'Sam', 'Dim'];
        final buckets = List.generate(7, (idx) {
          final day = start.add(Duration(days: idx));
          final full = _capitalize(
            DateFormat('EEE d MMM', 'fr_FR').format(day),
          );
          return _ChartBucket(shortLabel: dayNames[idx], fullLabel: full);
        });
        for (final app in activeAppointments) {
          final dt = getStartTime(app);
          final idx = (dt.weekday - 1).clamp(0, 6);
          buckets[idx].revenue += app.price;
          buckets[idx].count += 1;
        }
        return buckets;

      case _StatsPeriod.month:
        final daysInMonth = end.subtract(const Duration(days: 1)).day;
        if (useDailyMonthBuckets) {
          final buckets = List.generate(daysInMonth, (idx) {
            final dayNum = idx + 1;
            final dayDate = DateTime(start.year, start.month, dayNum);
            final showLabel =
                dayNum == 1 || dayNum % 5 == 0 || dayNum == daysInMonth;
            return _ChartBucket(
              shortLabel: showLabel ? '$dayNum' : '',
              fullLabel: _capitalize(
                DateFormat('EEE d MMM', 'fr_FR').format(dayDate),
              ),
            );
          });
          for (final app in activeAppointments) {
            final dt = getStartTime(app);
            final idx = (dt.day - 1).clamp(0, daysInMonth - 1);
            buckets[idx].revenue += app.price;
            buckets[idx].count += 1;
          }
          return buckets;
        } else {
          final weekCount = ((daysInMonth - 1) ~/ 7) + 1;
          final monthShort = DateFormat('MMM', 'fr_FR').format(start);
          final buckets = List.generate(weekCount, (idx) {
            final dStart = idx * 7 + 1;
            final dEnd = math.min((idx + 1) * 7, daysInMonth);
            return _ChartBucket(
              shortLabel: 'S${idx + 1}',
              fullLabel: 'Semaine ${idx + 1} ($dStart–$dEnd $monthShort)',
            );
          });
          for (final app in activeAppointments) {
            final dt = getStartTime(app);
            final idx = ((dt.day - 1) ~/ 7).clamp(0, weekCount - 1);
            buckets[idx].revenue += app.price;
            buckets[idx].count += 1;
          }
          return buckets;
        }

      case _StatsPeriod.year:
        const monthShorts = [
          'Jan',
          'Fév',
          'Mar',
          'Avr',
          'Mai',
          'Juin',
          'Juil',
          'Août',
          'Sep',
          'Oct',
          'Nov',
          'Déc',
        ];
        final buckets = List.generate(12, (idx) {
          final mDate = DateTime(start.year, idx + 1, 1);
          return _ChartBucket(
            shortLabel: monthShorts[idx],
            fullLabel: _capitalize(
              DateFormat('MMMM yyyy', 'fr_FR').format(mDate),
            ),
          );
        });
        for (final app in activeAppointments) {
          final dt = getStartTime(app);
          final idx = (dt.month - 1).clamp(0, 11);
          buckets[idx].revenue += app.price;
          buckets[idx].count += 1;
        }
        return buckets;
    }
  }

  @override
  Widget build(BuildContext context) {
    final userModel = ref.watch(userModelProvider).value;
    final activeSalon = ref.watch(activeSalonProvider);
    final authUid = FirebaseAuth.instance.currentUser?.uid ??
        ref.watch(authStateChangesProvider).value?.uid ??
        '';
    final coiffeurId =
        (userModel != null && userModel.id.isNotEmpty) ? userModel.id : authUid;
    final activeSalonId =
        (userModel?.activeSalonId?.trim().isNotEmpty == true)
            ? userModel!.activeSalonId!.trim()
            : (activeSalon?.id.trim() ?? '');

    final appointmentsAsync = coiffeurId.isNotEmpty
        ? ref.watch(coiffeurAppointmentsProvider(coiffeurId))
        : const AsyncValue<List<AppointmentModel>>.data([]);

    final servicesList = (activeSalonId.isNotEmpty
            ? ref.watch(salonServicesProvider(activeSalonId)).value
            : ref.watch(coiffeurServicesProvider(coiffeurId)).value) ??
        const <PrestationModel>[];
    final servicesById = <String, PrestationModel>{
      for (final s in servicesList) s.id: s,
    };
    final servicesByName = <String, PrestationModel>{
      for (final s in servicesList) s.name.toLowerCase().trim(): s,
    };

    final ranges = _resolvePeriodRanges();
    final periodTitle = _formatPeriodTitle(ranges.start, ranges.end);

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.black, size: 22),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text(
          'Statistiques',
          style: TextStyle(
            color: Colors.black,
            fontSize: 19,
            fontWeight: FontWeight.w800,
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
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: appointmentsAsync.when(
            loading: () => const Center(
              child: CircularProgressIndicator(
                color: Colors.black,
                strokeWidth: 2,
              ),
            ),
            error: (error, _) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Impossible de charger les statistiques.\n$error',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey.shade600, fontSize: 14),
                ),
              ),
            ),
            data: (allAppointments) {
              // Filtrage par espace actif côté client (évite tout nouvel index Firestore)
              final scopedAppointments = allAppointments.where((app) {
                if (_normalizeStatus(app.status) == 'blocked') return false;
                if (activeSalonId.isNotEmpty &&
                    app.salonId.trim().isNotEmpty &&
                    app.salonId.trim() != activeSalonId) {
                  return false;
                }
                return true;
              }).toList();

              final periodAppointments = scopedAppointments.where((app) {
                final dt = getStartTime(app);
                return !dt.isBefore(ranges.start) && dt.isBefore(ranges.end);
              }).toList();

              final prevPeriodAppointments = scopedAppointments.where((app) {
                final dt = getStartTime(app);
                return !dt.isBefore(ranges.prevStart) &&
                    dt.isBefore(ranges.prevEnd);
              }).toList();

              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 40),
                children: [
                  // 1. SÉLECTEUR DE PÉRIODE + FLÈCHES < >
                  _buildPeriodSelector(periodTitle),
                  const SizedBox(height: 20),

                  // 2. ÉTAT VIDE ÉLÉGANT OU CONTENU STATISTIQUES
                  if (periodAppointments.isEmpty)
                    _buildEmptyState(periodTitle)
                  else
                    _buildStatsContent(
                      periodAppointments: periodAppointments,
                      prevPeriodAppointments: prevPeriodAppointments,
                      start: ranges.start,
                      end: ranges.end,
                      servicesById: servicesById,
                      servicesByName: servicesByName,
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildPeriodSelector(String periodTitle) {
    return Column(
      children: [
        // Segmented control Semaine | Mois | Année
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: const Color(0xFFF3F4F6),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              _buildPeriodTab(_StatsPeriod.week, 'Semaine'),
              _buildPeriodTab(_StatsPeriod.month, 'Mois'),
              _buildPeriodTab(_StatsPeriod.year, 'Année'),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Navigation < Période >
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _borderColor, width: 1),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                tooltip: 'Période précédente',
                onPressed: () => _shiftPeriod(-1),
                icon: const Icon(
                  Icons.chevron_left_rounded,
                  color: Colors.black,
                  size: 22,
                ),
              ),
              Expanded(
                child: Text(
                  periodTitle,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Colors.black,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Période suivante',
                onPressed: () => _shiftPeriod(1),
                icon: const Icon(
                  Icons.chevron_right_rounded,
                  color: Colors.black,
                  size: 22,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPeriodTab(_StatsPeriod period, String label) {
    final isSelected = _period == period;
    return Expanded(
      child: GestureDetector(
        onTap: () {
          if (_period == period) return;
          setState(() {
            _period = period;
            _selectedBarIndex = null;
            _hoveredBarIndex = null;
          });
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 9),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isSelected ? Colors.black : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: isSelected ? Colors.white : Colors.grey.shade700,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState(String periodTitle) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 52),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _borderColor, width: 1),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 54,
            height: 54,
            decoration: const BoxDecoration(
              color: Color(0xFFF3F4F6),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.bar_chart_rounded,
              size: 26,
              color: Colors.grey.shade500,
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Aucun rendez-vous sur cette période',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: Colors.black,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Aucune activité enregistrée pour $periodTitle.\nUtilisez les flèches pour consulter une autre période.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.5,
              color: Colors.grey.shade600,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatsContent({
    required List<AppointmentModel> periodAppointments,
    required List<AppointmentModel> prevPeriodAppointments,
    required DateTime start,
    required DateTime end,
    required Map<String, PrestationModel> servicesById,
    required Map<String, PrestationModel> servicesByName,
  }) {
    final now = DateTime.now();

    final List<AppointmentModel> activeAppointments = [];
    int cancelledCount = 0;
    int absentCount = 0;

    for (final app in periodAppointments) {
      final st = _normalizeStatus(app.status);
      if (st == 'cancelled') {
        cancelledCount++;
      } else if (st == 'absent') {
        absentCount++;
      } else {
        activeAppointments.add(app);
      }
    }

    // Chiffre d'affaires & ventilation réalisé / à venir
    double totalRevenue = 0.0;
    double realizedRevenue = 0.0;
    double upcomingRevenue = 0.0;
    int totalDurationMins = 0;
    int onlineCount = 0;
    int walkInCount = 0;

    for (final app in activeAppointments) {
      final st = _normalizeStatus(app.status);
      final appEnd = getEndTime(app);
      totalRevenue += app.price;
      totalDurationMins += getDurationMinutes(app);

      if (st == 'completed' || !appEnd.isAfter(now)) {
        realizedRevenue += app.price;
      } else {
        upcomingRevenue += app.price;
      }

      if (_isWalkIn(app)) {
        walkInCount++;
      } else {
        onlineCount++;
      }
    }

    // CA période précédente pour l'évolution %
    double prevRevenue = 0.0;
    for (final app in prevPeriodAppointments) {
      final st = _normalizeStatus(app.status);
      if (st != 'cancelled' && st != 'absent') {
        prevRevenue += app.price;
      }
    }
    final double? revenueDeltaPct = prevRevenue > 0
        ? ((totalRevenue - prevRevenue) / prevRevenue) * 100.0
        : null;

    final int activeCount = activeAppointments.length;
    final double avgBasket = activeCount > 0 ? totalRevenue / activeCount : 0.0;
    final int totalPeriodCount = periodAppointments.length;
    final double cancelAbsentRate = totalPeriodCount > 0
        ? ((cancelledCount + absentCount) / totalPeriodCount) * 100.0
        : 0.0;

    // Top Prestations
    final Map<String, _ServiceStat> serviceStatsMap = {};
    for (final app in activeAppointments) {
      final resolvedName = (app.serviceName?.trim().isNotEmpty == true)
          ? app.serviceName!.trim()
          : (servicesById[app.serviceId?.trim() ?? '']?.name ?? 'Prestation');
      final key = resolvedName.toLowerCase().trim();
      final color = ServiceColorPalette.resolveForAppointment(
        serviceId: app.serviceId,
        serviceName: resolvedName,
        servicesById: servicesById,
        servicesByName: servicesByName,
      );
      final stat = serviceStatsMap.putIfAbsent(
        key,
        () => _ServiceStat(name: resolvedName, color: color),
      );
      stat.count += 1;
      stat.revenue += app.price;
    }
    final topServices = serviceStatsMap.values.toList()
      ..sort((a, b) {
        if (_topSort == _TopServiceSort.revenue) {
          final cmp = b.revenue.compareTo(a.revenue);
          return cmp != 0 ? cmp : b.count.compareTo(a.count);
        }
        final cmp = b.count.compareTo(a.count);
        return cmp != 0 ? cmp : b.revenue.compareTo(a.revenue);
      });

    // Sources de réservation
    final Map<String, int> sourceCounts = {
      'en_ligne': 0,
      'sur_place': 0,
      'instagram': 0,
      'telephone': 0,
      'autre': 0,
    };
    for (final app in activeAppointments) {
      final key = _normalizeSourceKey(app);
      sourceCounts[key] = (sourceCounts[key] ?? 0) + 1;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. GRILLE KPI 2x2
        _buildKpiGrid(
          totalRevenue: totalRevenue,
          realizedRevenue: realizedRevenue,
          upcomingRevenue: upcomingRevenue,
          revenueDeltaPct: revenueDeltaPct,
          activeCount: activeCount,
          onlineCount: onlineCount,
          walkInCount: walkInCount,
          avgBasket: avgBasket,
          totalDurationMins: totalDurationMins,
          cancelAbsentRate: cancelAbsentRate,
          absentCount: absentCount,
          cancelledCount: cancelledCount,
        ),
        const SizedBox(height: 18),

        // 2. GRAPHIQUE EN BARRES MINIMALISTE (PUR FLUTTER)
        _buildBarChartCard(
          activeAppointments: activeAppointments,
          start: start,
          end: end,
        ),
        const SizedBox(height: 18),

        // 3. TOP PRESTATIONS
        _buildTopServicesCard(
          topServices: topServices,
          totalRevenue: totalRevenue,
          totalCount: activeCount,
        ),
        const SizedBox(height: 18),

        // 4. SOURCES DE RÉSERVATION
        _buildSourcesCard(
          sourceCounts: sourceCounts,
          totalCount: activeCount,
        ),
      ],
    );
  }

  Widget _buildKpiGrid({
    required double totalRevenue,
    required double realizedRevenue,
    required double upcomingRevenue,
    required double? revenueDeltaPct,
    required int activeCount,
    required int onlineCount,
    required int walkInCount,
    required double avgBasket,
    required int totalDurationMins,
    required double cancelAbsentRate,
    required int absentCount,
    required int cancelledCount,
  }) {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _buildKpiCard(
                label: 'Chiffre d\'affaires',
                value: _formatEuro(totalRevenue),
                subtext:
                    '${_formatEuro(realizedRevenue)} réalisés · ${_formatEuro(upcomingRevenue)} à venir',
                badge: revenueDeltaPct != null
                    ? _buildDeltaPill(revenueDeltaPct)
                    : null,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildKpiCard(
                label: 'Rendez-vous',
                value: '$activeCount',
                subtext: '$onlineCount en ligne · $walkInCount de passage',
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _buildKpiCard(
                label: 'Panier moyen',
                value: _formatEuro(avgBasket),
                subtext: 'Temps total : ${_formatTotalDuration(totalDurationMins)}',
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildKpiCard(
                label: 'Absences / Annul.',
                value: '${cancelAbsentRate.round()} %',
                subtext: '$absentCount abs. · $cancelledCount ann.',
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildDeltaPill(double deltaPct) {
    final isPositive = deltaPct >= 0;
    final rounded = deltaPct.round();
    final text = isPositive ? '+$rounded%' : '$rounded%';
    final color = isPositive
        ? const Color(0xFF059669)
        : const Color(0xFFE5484D);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );
  }

  Widget _buildKpiCard({
    required String label,
    required String value,
    required String subtext,
    Widget? badge,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _borderColor, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Colors.grey.shade600,
                  ),
                ),
              ),
              if (badge != null) ...[
                const SizedBox(width: 4),
                badge,
              ],
            ],
          ),
          const SizedBox(height: 8),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 23,
              fontWeight: FontWeight.w800,
              color: Colors.black,
              letterSpacing: -0.6,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            subtext,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: Colors.grey.shade600,
              height: 1.3,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBarChartCard({
    required List<AppointmentModel> activeAppointments,
    required DateTime start,
    required DateTime end,
  }) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _borderColor, width: 1),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final useDailyMonth =
              _period == _StatsPeriod.month && constraints.maxWidth >= 500;
          final buckets = _buildChartBuckets(
            activeAppointments: activeAppointments,
            start: start,
            end: end,
            useDailyMonthBuckets: useDailyMonth,
          );

          final maxVal = buckets.fold<double>(0.0, (acc, b) {
            final v = _chartMetric == _ChartMetric.revenue
                ? b.revenue
                : b.count.toDouble();
            return v > acc ? v : acc;
          });

          // Priorité : barre survolée > barre cliquée > barre maximale par défaut
          int? effectiveSelected = _hoveredBarIndex ?? _selectedBarIndex;
          if (effectiveSelected != null &&
              (effectiveSelected < 0 || effectiveSelected >= buckets.length)) {
            effectiveSelected = null;
          }
          if (effectiveSelected == null && maxVal > 0) {
            for (int i = 0; i < buckets.length; i++) {
              final v = _chartMetric == _ChartMetric.revenue
                  ? buckets[i].revenue
                  : buckets[i].count.toDouble();
              if (v == maxVal) {
                effectiveSelected = i;
                break;
              }
            }
          }

          final selectedBucket =
              effectiveSelected != null ? buckets[effectiveSelected] : null;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // En-tête + toggle CA (€) / RDV
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Évolution',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: Colors.black,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF3F4F6),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _buildMiniToggle(
                          label: 'CA (€)',
                          isSelected: _chartMetric == _ChartMetric.revenue,
                          onTap: () => setState(
                            () => _chartMetric = _ChartMetric.revenue,
                          ),
                        ),
                        _buildMiniToggle(
                          label: 'RDV',
                          isSelected: _chartMetric == _ChartMetric.count,
                          onTap: () => setState(
                            () => _chartMetric = _ChartMetric.count,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              if (selectedBucket != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8F9FA),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: _borderColor, width: 0.8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        selectedBucket.fullLabel,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Colors.grey.shade700,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${_formatEuro(selectedBucket.revenue)}  ·  ${selectedBucket.count} RDV',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: Colors.black,
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 18),

              // Barres minimalistes (hauteur max 140 px) avec remise à l'index cliqué à la sortie de la souris
              MouseRegion(
                onExit: (_) {
                  if (_hoveredBarIndex != null) {
                    setState(() => _hoveredBarIndex = null);
                  }
                },
                child: SizedBox(
                  height: 170,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: List.generate(buckets.length, (index) {
                      final bucket = buckets[index];
                      final value = _chartMetric == _ChartMetric.revenue
                          ? bucket.revenue
                          : bucket.count.toDouble();
                      final ratio = maxVal > 0 ? (value / maxVal) : 0.0;
                      final barHeight =
                          value > 0 ? math.max(8.0, ratio * 132.0) : 4.0;
                      final isSelected = effectiveSelected == index;

                      // En vue Mois journalière, affiche toujours le numéro exact sous la barre active
                      // et masque les graduations immédiatement voisines pour un alignement visuel parfait.
                      String axisLabel = bucket.shortLabel;
                      if (useDailyMonth && effectiveSelected != null) {
                        if (isSelected) {
                          axisLabel = '${index + 1}';
                        } else if ((index - effectiveSelected).abs() == 1) {
                          axisLabel = '';
                        }
                      }

                      return Expanded(
                        child: MouseRegion(
                          cursor: SystemMouseCursors.click,
                          onEnter: (_) =>
                              setState(() => _hoveredBarIndex = index),
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => setState(() {
                              _selectedBarIndex = index;
                              _hoveredBarIndex = null;
                            }),
                            child: Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: buckets.length > 15 ? 1.5 : 4.0,
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  AnimatedContainer(
                                    duration: const Duration(milliseconds: 220),
                                    curve: Curves.easeOutCubic,
                                    height: barHeight,
                                    width: double.infinity,
                                    decoration: BoxDecoration(
                                      color: isSelected
                                          ? Colors.black
                                          : (value > 0
                                              ? const Color(0xFFD1D5DB)
                                              : const Color(0xFFF3F4F6)),
                                      borderRadius: const BorderRadius.vertical(
                                        top: Radius.circular(6),
                                        bottom: Radius.circular(3),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  SizedBox(
                                    height: 16,
                                    child: Center(
                                      child: Text(
                                        axisLabel,
                                        textAlign: TextAlign.center,
                                        maxLines: 1,
                                        overflow: TextOverflow.visible,
                                        softWrap: false,
                                        style: TextStyle(
                                          fontSize:
                                              buckets.length > 10 ? 10 : 11,
                                          fontWeight: isSelected
                                              ? FontWeight.w800
                                              : FontWeight.w500,
                                          color: isSelected
                                              ? Colors.black
                                              : Colors.grey.shade500,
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
                    }),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildMiniToggle({
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: isSelected ? Colors.black : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: isSelected ? Colors.white : Colors.grey.shade700,
          ),
        ),
      ),
    );
  }

  Widget _buildTopServicesCard({
    required List<_ServiceStat> topServices,
    required double totalRevenue,
    required int totalCount,
  }) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _borderColor, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Top Prestations',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: Colors.black,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: const Color(0xFFF3F4F6),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildMiniToggle(
                      label: 'Par CA',
                      isSelected: _topSort == _TopServiceSort.revenue,
                      onTap: () =>
                          setState(() => _topSort = _TopServiceSort.revenue),
                    ),
                    _buildMiniToggle(
                      label: 'Par RDV',
                      isSelected: _topSort == _TopServiceSort.count,
                      onTap: () =>
                          setState(() => _topSort = _TopServiceSort.count),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (topServices.isEmpty)
            Text(
              'Aucune prestation réalisée sur cette période.',
              style: TextStyle(fontSize: 13.5, color: Colors.grey.shade500),
            )
          else
            ...topServices.asMap().entries.map((entry) {
              final idx = entry.key;
              final item = entry.value;
              final pct = _topSort == _TopServiceSort.revenue
                  ? (totalRevenue > 0 ? item.revenue / totalRevenue : 0.0)
                  : (totalCount > 0 ? item.count / totalCount : 0.0);
              final pctInt = (pct * 100).round();

              return Padding(
                padding: EdgeInsets.only(
                  bottom: idx == topServices.length - 1 ? 0 : 14,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            color: item.color,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: Colors.black,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${item.count} RDV · ${_formatEuro(item.revenue)} ($pctInt%)',
                          maxLines: 1,
                          softWrap: false,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: Colors.grey.shade700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 7),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: pct.clamp(0.0, 1.0),
                        minHeight: 6,
                        backgroundColor: const Color(0xFFF3F4F6),
                        valueColor: AlwaysStoppedAnimation<Color>(item.color),
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildSourcesCard({
    required Map<String, int> sourceCounts,
    required int totalCount,
  }) {
    const sourceMeta = <({String key, String label, IconData icon})>[
      (key: 'en_ligne', label: 'En ligne (App)', icon: Icons.smartphone_rounded),
      (key: 'sur_place', label: 'Sur place', icon: Icons.storefront_outlined),
      (key: 'instagram', label: 'Instagram', icon: Icons.camera_alt_outlined),
      (key: 'telephone', label: 'Téléphone', icon: Icons.phone_outlined),
      (key: 'autre', label: 'Autre', icon: Icons.more_horiz_rounded),
    ];

    final rows = sourceMeta
        .map(
          (m) => (
            key: m.key,
            label: m.label,
            icon: m.icon,
            count: sourceCounts[m.key] ?? 0,
          ),
        )
        .where((row) => row.count > 0 || row.key == 'en_ligne')
        .toList()
      ..sort((a, b) => b.count.compareTo(a.count));

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _borderColor, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Sources de réservation',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: Colors.black,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 14),
          ...rows.asMap().entries.map((entry) {
            final idx = entry.key;
            final row = entry.value;
            final ratio = totalCount > 0 ? row.count / totalCount : 0.0;
            final pct = (ratio * 100).round();

            return Padding(
              padding: EdgeInsets.only(
                bottom: idx == rows.length - 1 ? 0 : 12,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(row.icon, size: 16, color: Colors.black87),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          row.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: Colors.black,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${row.count} RDV · $pct%',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.grey.shade700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: ratio.clamp(0.0, 1.0),
                      minHeight: 5,
                      backgroundColor: const Color(0xFFF3F4F6),
                      valueColor: AlwaysStoppedAnimation<Color>(
                        row.key == 'en_ligne'
                            ? Colors.black
                            : const Color(0xFF475569),
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }
}
