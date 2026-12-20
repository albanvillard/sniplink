import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../models/appointment_model.dart';
import '../models/prestation_model.dart';
import '../providers/barber_provider.dart';
import '../providers/crm_providers.dart';
import '../providers/prestation_provider.dart';
import '../repositories/auth_repository.dart';
import '../utils/appointment_utils.dart';
import '../utils/phone_launcher_helper.dart';
import '../widgets/avatar_widget.dart';
import '../widgets/skeleton_placeholders.dart';
import 'agenda_screen.dart';

enum _ClientFilter { all, regular, recentNew, followUp, issues }

enum _ClientSort { recentVisit, alphabetical, highestRevenue, appointmentCount }

const Color _matteBlack = Color(0xFF111111);
const Color _thinBorder = Color(0xFFE5E7EB);
const Color _selectedBg = Color(0xFFF3F4F6);

String _stripAccents(String input) {
  return input
      .toLowerCase()
      .trim()
      .replaceAll(RegExp(r'[àáâãäå]'), 'a')
      .replaceAll(RegExp(r'[èéêë]'), 'e')
      .replaceAll(RegExp(r'[ìíîï]'), 'i')
      .replaceAll(RegExp(r'[òóôõö]'), 'o')
      .replaceAll(RegExp(r'[ùúûü]'), 'u')
      .replaceAll('ç', 'c')
      .replaceAll('ñ', 'n');
}

String _formatEuroCrm(double value) {
  if (value == value.roundToDouble()) {
    return '${value.toInt()} €';
  }
  return '${value.toStringAsFixed(2).replaceAll('.', ',')} €';
}

String _capitalizeCrm(String value) {
  if (value.isEmpty) return value;
  return value[0].toUpperCase() + value.substring(1);
}

String _formatRelativeVisit(DateTime? lastVisit, DateTime now) {
  if (lastVisit == null) return 'Aucune visite passée';
  final today = DateTime(now.year, now.month, now.day);
  final visitDay = DateTime(lastVisit.year, lastVisit.month, lastVisit.day);
  final days = today.difference(visitDay).inDays;
  if (days <= 0) return 'Aujourd\'hui';
  if (days == 1) return 'Hier';
  return 'Il y a $days j';
}

String _crmStatusLabel(String statusKey) {
  switch (statusKey) {
    case 'confirmed':
      return 'Confirmé';
    case 'completed':
      return 'Terminé';
    case 'absent':
      return 'Absent';
    case 'cancelled':
      return 'Annulé';
    default:
      return 'En attente';
  }
}

class ProClientsScreen extends ConsumerStatefulWidget {
  const ProClientsScreen({super.key});

  @override
  ConsumerState<ProClientsScreen> createState() => _ProClientsScreenState();
}

class _ProClientsScreenState extends ConsumerState<ProClientsScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  _ClientFilter _filter = _ClientFilter.all;
  _ClientSort _sort = _ClientSort.recentVisit;
  String? _selectedClientId;

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() {
      final q = _searchController.text.trim();
      if (q != _searchQuery) {
        setState(() => _searchQuery = q);
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _resetFilters() {
    _searchController.clear();
    setState(() {
      _searchQuery = '';
      _filter = _ClientFilter.all;
      _sort = _ClientSort.recentVisit;
    });
  }

  String _sortLabel(_ClientSort sort) {
    switch (sort) {
      case _ClientSort.recentVisit:
        return 'Visite récente';
      case _ClientSort.alphabetical:
        return 'A–Z';
      case _ClientSort.highestRevenue:
        return 'Plus gros CA';
      case _ClientSort.appointmentCount:
        return 'Nombre de RDV';
    }
  }

  List<CrmClient> _applyFiltersAndSort(
    List<CrmClient> clients,
    DateTime now,
  ) {
    final normalizedQuery = _stripAccents(_searchQuery);

    final filtered = clients.where((client) {
      // 1. Filtre segment
      switch (_filter) {
        case _ClientFilter.all:
          break;
        case _ClientFilter.regular:
          if (!client.isRegular) return false;
          break;
        case _ClientFilter.recentNew:
          if (!client.isNew(now)) return false;
          break;
        case _ClientFilter.followUp:
          if (!client.needsFollowUp(now)) return false;
          break;
        case _ClientFilter.issues:
          if (!client.hasCancellationOrAbsence) return false;
          break;
      }

      // 2. Recherche nom / téléphone / email (insensible casse & accents)
      if (normalizedQuery.isNotEmpty) {
        final nameMatch = _stripAccents(client.name).contains(normalizedQuery);
        final emailMatch =
            _stripAccents(client.email).contains(normalizedQuery);
        final phoneRaw = (client.phone ?? '').replaceAll(RegExp(r'\s+'), '');
        final queryNoSpace = normalizedQuery.replaceAll(RegExp(r'\s+'), '');
        final phoneMatch =
            phoneRaw.toLowerCase().contains(queryNoSpace) ||
                _stripAccents(client.phone ?? '').contains(normalizedQuery);
        if (!nameMatch && !emailMatch && !phoneMatch) {
          return false;
        }
      }

      return true;
    }).toList();

    // 3. Tri
    filtered.sort((a, b) {
      switch (_sort) {
        case _ClientSort.recentVisit:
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
            return _stripAccents(a.name).compareTo(_stripAccents(b.name));
          }
          if (aDate == null) return 1;
          if (bDate == null) return -1;
          return bDate.compareTo(aDate);

        case _ClientSort.alphabetical:
          return _stripAccents(a.name).compareTo(_stripAccents(b.name));

        case _ClientSort.highestRevenue:
          final cmp = b.totalRevenue.compareTo(a.totalRevenue);
          return cmp != 0
              ? cmp
              : b.totalAppointments.compareTo(a.totalAppointments);

        case _ClientSort.appointmentCount:
          final cmp = b.totalAppointments.compareTo(a.totalAppointments);
          return cmp != 0 ? cmp : b.totalRevenue.compareTo(a.totalRevenue);
      }
    });

    return filtered;
  }

  void _openWalkInReadOnlySheet(
    BuildContext context,
    List<AppointmentModel> walkIns,
  ) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) {
        return ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(sheetContext).size.height * 0.78,
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 14, 24, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 36,
                          height: 4,
                          margin: const EdgeInsets.only(bottom: 16),
                          decoration: BoxDecoration(
                            color: Colors.grey.shade300,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      Text(
                        'RDV de passage (${walkIns.length})',
                        style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          color: _matteBlack,
                          letterSpacing: -0.4,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Consultation uniquement · Non rattachés au fichier clients inscrits.',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Colors.grey.shade600,
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, thickness: 0.6, color: _thinBorder),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.all(20),
                    itemCount: walkIns.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (_, idx) {
                      final app = walkIns[idx];
                      final start = getStartTime(app);
                      final dateStr = DateFormat('d MMM yyyy', 'fr_FR').format(start);
                      final statusKey = normalizeCrmStatus(app.status);
                      return InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
                          Navigator.of(sheetContext).pop();
                          showAppointmentDetailsBottomSheet(context, app);
                        },
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: _thinBorder),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            app.clientName?.trim().isNotEmpty == true
                                                ? app.clientName!.trim()
                                                : 'Client de passage',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 14.5,
                                              fontWeight: FontWeight.w700,
                                              color: _matteBlack,
                                            ),
                                          ),
                                        ),
                                        if (app.manualSourceLabel != null) ...[
                                          const SizedBox(width: 6),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 1.5,
                                            ),
                                            decoration: BoxDecoration(
                                              color: _selectedBg,
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                            child: Text(
                                              app.manualSourceLabel!,
                                              style: TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.w700,
                                                color: Colors.grey.shade700,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '$dateStr · ${app.timeRangeLabel} · ${app.serviceName ?? 'Prestation'}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: Colors.grey.shade600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    _formatEuroCrm(app.price),
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w800,
                                      color: _matteBlack,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  _CrmStatusPill(statusKey: statusKey),
                                ],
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
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final dataAsync = ref.watch(salonClientsDataProvider);

    return Scaffold(
      backgroundColor: Colors.white,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isDesktop = constraints.maxWidth >= 860;

          return dataAsync.when(
            loading: () => isDesktop
                ? Row(
                    children: [
                      SizedBox(
                        width: 380,
                        child: Column(
                          children: [
                            _buildListHeader(
                              totalClients: 0,
                              regularCount: 0,
                              followUpCount: 0,
                              walkIns: const [],
                              showSummary: false,
                            ),
                            const Expanded(child: ClientsSkeletonList()),
                          ],
                        ),
                      ),
                      const VerticalDivider(
                        width: 1,
                        thickness: 1,
                        color: _thinBorder,
                      ),
                      const Expanded(
                        child: Center(
                          child: SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: _matteBlack,
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                : Column(
                    children: [
                      _buildListHeader(
                        totalClients: 0,
                        regularCount: 0,
                        followUpCount: 0,
                        walkIns: const [],
                        showSummary: false,
                      ),
                      const Expanded(child: ClientsSkeletonList()),
                    ],
                  ),
            error: (error, _) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Impossible de charger le fichier clients.\n$error',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey.shade600, fontSize: 14),
                ),
              ),
            ),
            data: (clientsData) {
              final now = DateTime.now();
              final allClients = clientsData.clients;
              final walkIns = clientsData.walkInAppointments;

              final regularCount =
                  allClients.where((c) => c.isRegular).length;
              final followUpCount =
                  allClients.where((c) => c.needsFollowUp(now)).length;

              final visibleClients = _applyFiltersAndSort(allClients, now);

              // Auto-sélection sur Desktop du 1er client visible si nécessaire
              CrmClient? selectedClient;
              if (visibleClients.isNotEmpty) {
                if (_selectedClientId != null &&
                    visibleClients.any((c) => c.id == _selectedClientId)) {
                  selectedClient = visibleClients.firstWhere(
                    (c) => c.id == _selectedClientId,
                  );
                } else if (isDesktop) {
                  selectedClient = visibleClients.first;
                }
              }

              final listColumn = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildListHeader(
                    totalClients: allClients.length,
                    regularCount: regularCount,
                    followUpCount: followUpCount,
                    walkIns: walkIns,
                    showSummary: true,
                  ),
                  const Divider(height: 1, thickness: 0.8, color: _thinBorder),
                  Expanded(
                    child: _buildClientListBody(
                      allClients: allClients,
                      visibleClients: visibleClients,
                      selectedClientId: selectedClient?.id,
                      isDesktop: isDesktop,
                      now: now,
                    ),
                  ),
                ],
              );

              if (!isDesktop) {
                return listColumn;
              }

              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(width: 380, child: listColumn),
                  const VerticalDivider(
                    width: 1,
                    thickness: 1,
                    color: _thinBorder,
                  ),
                  Expanded(
                    child: selectedClient != null
                        ? _ClientDetailPane(
                            key: ValueKey(selectedClient.id),
                            client: selectedClient,
                            isDesktopPane: true,
                          )
                        : _buildDesktopNoSelectionState(
                            hasAnyClient: allClients.isNotEmpty,
                          ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildListHeader({
    required int totalClients,
    required int regularCount,
    required int followUpCount,
    required List<AppointmentModel> walkIns,
    required bool showSummary,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Ligne titre + Tri discret
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Clients',
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    color: _matteBlack,
                    letterSpacing: -0.6,
                  ),
                ),
              ),
              PopupMenuButton<_ClientSort>(
                tooltip: 'Trier les clients',
                color: Colors.white,
                elevation: 3,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: const BorderSide(color: _thinBorder),
                ),
                initialValue: _sort,
                onSelected: (val) => setState(() => _sort = val),
                itemBuilder: (context) => [
                  _buildSortMenuItem(_ClientSort.recentVisit, 'Visite récente'),
                  _buildSortMenuItem(_ClientSort.alphabetical, 'A–Z'),
                  _buildSortMenuItem(_ClientSort.highestRevenue, 'Plus gros CA'),
                  _buildSortMenuItem(
                    _ClientSort.appointmentCount,
                    'Nombre de RDV',
                  ),
                ],
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: _thinBorder),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.swap_vert_rounded,
                        size: 16,
                        color: _matteBlack,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        _sortLabel(_sort),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: _matteBlack,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          if (showSummary) ...[
            const SizedBox(height: 5),
            Text(
              '$totalClients client${totalClients > 1 ? 's' : ''} · $regularCount régulier${regularCount > 1 ? 's' : ''} · $followUpCount à relancer',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: Colors.grey.shade600,
              ),
            ),
            if (walkIns.isNotEmpty) ...[
              const SizedBox(height: 6),
              GestureDetector(
                onTap: () => _openWalkInReadOnlySheet(context, walkIns),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8F9FA),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: _thinBorder, width: 0.9),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.person_off_outlined,
                        size: 13,
                        color: Colors.grey.shade600,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        '${walkIns.length} RDV de passage hors fichier',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: Colors.grey.shade700,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 14,
                        color: Colors.grey.shade500,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],

          const SizedBox(height: 12),

          // Barre de recherche épurée
          TextField(
            controller: _searchController,
            cursorColor: _matteBlack,
            style: const TextStyle(
              fontSize: 14.5,
              color: _matteBlack,
              fontWeight: FontWeight.w500,
            ),
            decoration: InputDecoration(
              hintText: 'Nom, téléphone ou email...',
              hintStyle: TextStyle(
                color: Colors.grey.shade400,
                fontSize: 14,
                fontWeight: FontWeight.w400,
              ),
              prefixIcon: Icon(
                Icons.search_rounded,
                color: Colors.grey.shade500,
                size: 19,
              ),
              suffixIcon: _searchQuery.isNotEmpty
                  ? IconButton(
                      icon: Icon(
                        Icons.close_rounded,
                        color: Colors.grey.shade500,
                        size: 18,
                      ),
                      onPressed: () => _searchController.clear(),
                    )
                  : null,
              filled: true,
              fillColor: const Color(0xFFF7F7F8),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 11,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(11),
                borderSide: const BorderSide(color: _thinBorder, width: 0.9),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(11),
                borderSide: const BorderSide(color: _matteBlack, width: 1.3),
              ),
            ),
          ),

          const SizedBox(height: 10),

          // Filtres en pilules (défilement horizontal sur mobile)
          SizedBox(
            height: 34,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                _buildFilterPill(_ClientFilter.all, 'Tous'),
                const SizedBox(width: 7),
                _buildFilterPill(_ClientFilter.regular, 'Réguliers'),
                const SizedBox(width: 7),
                _buildFilterPill(_ClientFilter.recentNew, 'Nouveaux'),
                const SizedBox(width: 7),
                _buildFilterPill(_ClientFilter.followUp, 'À relancer'),
                const SizedBox(width: 7),
                _buildFilterPill(
                  _ClientFilter.issues,
                  'Absences / Annulations',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  PopupMenuItem<_ClientSort> _buildSortMenuItem(
    _ClientSort value,
    String label,
  ) {
    final isSelected = _sort == value;
    return PopupMenuItem<_ClientSort>(
      value: value,
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                color: _matteBlack,
              ),
            ),
          ),
          if (isSelected)
            const Icon(Icons.check_rounded, size: 16, color: _matteBlack),
        ],
      ),
    );
  }

  Widget _buildFilterPill(_ClientFilter filter, String label) {
    final isSelected = _filter == filter;
    return GestureDetector(
      onTap: () => setState(() => _filter = filter),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isSelected ? _matteBlack : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? _matteBlack : _thinBorder,
            width: 1,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: isSelected ? Colors.white : Colors.grey.shade700,
          ),
        ),
      ),
    );
  }

  Widget _buildClientListBody({
    required List<CrmClient> allClients,
    required List<CrmClient> visibleClients,
    required String? selectedClientId,
    required bool isDesktop,
    required DateTime now,
  }) {
    if (allClients.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 54,
                height: 54,
                decoration: const BoxDecoration(
                  color: _selectedBg,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.people_outline_rounded,
                  size: 26,
                  color: Colors.grey.shade500,
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Aucun client inscrit',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: _matteBlack,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Votre fichier client se remplira automatiquement dès la première réservation en ligne.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  color: Colors.grey.shade600,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (visibleClients.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.search_off_rounded,
                size: 36,
                color: Colors.grey.shade400,
              ),
              const SizedBox(height: 12),
              const Text(
                'Aucun client trouvé',
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  color: _matteBlack,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Essayez un autre mot-clé ou réinitialisez vos filtres.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: Colors.grey.shade600,
                ),
              ),
              const SizedBox(height: 16),
              OutlinedButton(
                onPressed: _resetFilters,
                style: OutlinedButton.styleFrom(
                  foregroundColor: _matteBlack,
                  side: const BorderSide(color: _matteBlack, width: 1.1),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: const Text(
                  'Réinitialiser les filtres',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(vertical: 6),
      itemCount: visibleClients.length,
      separatorBuilder: (_, _) => const Divider(
        height: 1,
        thickness: 0.6,
        color: _thinBorder,
        indent: 74,
        endIndent: 16,
      ),
      itemBuilder: (context, index) {
        final client = visibleClients[index];
        final isSelected = isDesktop && selectedClientId == client.id;

        return _ClientListTile(
          client: client,
          now: now,
          isSelected: isSelected,
          onTap: () {
            if (isDesktop) {
              setState(() => _selectedClientId = client.id);
            } else {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => _ClientDetailMobileScreen(
                    clientId: client.id,
                    initialClient: client,
                  ),
                ),
              );
            }
          },
        );
      },
    );
  }

  Widget _buildDesktopNoSelectionState({required bool hasAnyClient}) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 58,
            height: 58,
            decoration: const BoxDecoration(
              color: _selectedBg,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.person_outline_rounded,
              size: 28,
              color: Colors.grey.shade500,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            hasAnyClient ? 'Sélectionnez un client' : 'Aucun client à afficher',
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: _matteBlack,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            hasAnyClient
                ? 'Consultez son historique, ses indicateurs ou relancez-le en un clic.'
                : 'Les fiches clients apparaîtront dès les premiers rendez-vous.',
            style: TextStyle(
              fontSize: 13.5,
              color: Colors.grey.shade600,
            ),
          ),
        ],
      ),
    );
  }
}

class _ClientListTile extends StatelessWidget {
  final CrmClient client;
  final DateTime now;
  final bool isSelected;
  final VoidCallback onTap;

  const _ClientListTile({
    required this.client,
    required this.now,
    required this.isSelected,
    required this.onTap,
  });

  Widget? _buildSingleDiscreetPill() {
    if (client.hasHighAbsenceAlert) {
      return _MiniTag(
        label: '${client.absentCount} abs.',
        bgColor: const Color(0xFFFEE2E2),
        textColor: const Color(0xFFB91C1C),
      );
    }
    if (client.needsFollowUp(now)) {
      return const _MiniTag(
        label: 'À relancer',
        bgColor: Color(0xFFFEF3C7),
        textColor: Color(0xFFB45309),
      );
    }
    if (client.isRegular) {
      return const _MiniTag(
        label: 'Régulier',
        bgColor: Color(0xFFECFDF5),
        textColor: Color(0xFF047857),
      );
    }
    if (client.isNew(now)) {
      return const _MiniTag(
        label: 'Nouveau',
        bgColor: Color(0xFFEFF6FF),
        textColor: Color(0xFF1D4ED8),
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final relativeVisit = _formatRelativeVisit(client.lastAppointmentDate, now);
    final baseSubtitle =
        '$relativeVisit · ${client.totalAppointments} RDV · ${_formatEuroCrm(client.totalRevenue)}';
    final nextStr = client.nextAppointment != null
        ? ' · Prochain : ${DateFormat('d MMM', 'fr_FR').format(getStartTime(client.nextAppointment!))}'
        : '';
    final pill = _buildSingleDiscreetPill();

    return Material(
      color: isSelected ? _selectedBg : Colors.white,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          child: Row(
            children: [
              AvatarWidget(
                photoBase64: client.photoUrl,
                initial: client.initials,
                size: 44,
                backgroundColor: _selectedBg,
                textColor: _matteBlack,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            client.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: _matteBlack,
                              letterSpacing: -0.2,
                            ),
                          ),
                        ),
                        if (pill != null) ...[
                          const SizedBox(width: 8),
                          pill,
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$baseSubtitle$nextStr',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: Colors.grey.shade600,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniTag extends StatelessWidget {
  final String label;
  final Color bgColor;
  final Color textColor;

  const _MiniTag({
    required this.label,
    required this.bgColor,
    required this.textColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        maxLines: 1,
        softWrap: false,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: textColor,
        ),
      ),
    );
  }
}

/// Écran mobile plein écran affichant la fiche client réactive.
class _ClientDetailMobileScreen extends ConsumerWidget {
  final String clientId;
  final CrmClient initialClient;

  const _ClientDetailMobileScreen({
    required this.clientId,
    required this.initialClient,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(salonClientsDataProvider).value;
    final liveClient = data?.clients.cast<CrmClient?>().firstWhere(
          (c) => c?.id == clientId,
          orElse: () => null,
        ) ??
        initialClient;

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
        title: Text(
          liveClient.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            color: _matteBlack,
            letterSpacing: -0.3,
          ),
        ),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(0.8),
          child: Divider(height: 0.8, thickness: 0.8, color: _thinBorder),
        ),
      ),
      body: _ClientDetailPane(
        client: liveClient,
        isDesktopPane: false,
      ),
    );
  }
}

/// Fiche client détaillée (partagée entre la colonne droite Desktop et l'écran plein Mobile).
class _ClientDetailPane extends ConsumerStatefulWidget {
  final CrmClient client;
  final bool isDesktopPane;

  const _ClientDetailPane({
    super.key,
    required this.client,
    required this.isDesktopPane,
  });

  @override
  ConsumerState<_ClientDetailPane> createState() => _ClientDetailPaneState();
}

class _ClientDetailPaneState extends ConsumerState<_ClientDetailPane> {
  late final TextEditingController _followUpController;
  late bool _isFollowUpExpanded;

  String _defaultFollowUpMessage(CrmClient client) {
    final prenom = client.firstName.isNotEmpty ? client.firstName : 'toi';
    return 'Salut $prenom, ça fait un moment depuis ta dernière coupe ! Si tu veux bloquer un créneau cette semaine : https://sniplink-98dea.web.app';
  }

  @override
  void initState() {
    super.initState();
    _followUpController = TextEditingController(
      text: _defaultFollowUpMessage(widget.client),
    );
    _isFollowUpExpanded = widget.client.needsFollowUp(DateTime.now());
  }

  @override
  void didUpdateWidget(covariant _ClientDetailPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.client.id != widget.client.id) {
      _followUpController.text = _defaultFollowUpMessage(widget.client);
      _isFollowUpExpanded = widget.client.needsFollowUp(DateTime.now());
    }
  }

  @override
  void dispose() {
    _followUpController.dispose();
    super.dispose();
  }

  void _openBookingForClient() {
    final userModel = ref.read(userModelProvider).value;
    final activeSalon = ref.read(activeSalonProvider);
    final authUid = FirebaseAuth.instance.currentUser?.uid ??
        ref.read(authStateChangesProvider).value?.uid ??
        '';
    final coiffeurId =
        (userModel != null && userModel.id.isNotEmpty) ? userModel.id : authUid;
    final salonId = (userModel?.activeSalonId?.trim().isNotEmpty == true)
        ? userModel!.activeSalonId!.trim()
        : (activeSalon?.id.trim() ?? '');

    showProCreateAppointmentBottomSheet(
      context,
      initialDate: DateTime.now(),
      coiffeurId: coiffeurId,
      salonId: salonId,
      preselectedClientId: widget.client.id,
      preselectedClientName: widget.client.name,
      preselectedClientPhone: widget.client.phone,
    );
  }

  @override
  Widget build(BuildContext context) {
    final client = widget.client;
    final now = DateTime.now();
    final needsFollowUp = client.needsFollowUp(now);

    final userModel = ref.watch(userModelProvider).value;
    final activeSalon = ref.watch(activeSalonProvider);
    final authUid = FirebaseAuth.instance.currentUser?.uid ?? '';
    final coiffeurId =
        (userModel != null && userModel.id.isNotEmpty) ? userModel.id : authUid;
    final activeSalonId =
        (userModel?.activeSalonId?.trim().isNotEmpty == true)
            ? userModel!.activeSalonId!.trim()
            : (activeSalon?.id.trim() ?? '');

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

    // Séparation chronologique : À venir (triés du plus proche au plus loin) puis Passés (les plus récents d'abord)
    final List<AppointmentModel> upcomingAppointments = [];
    final List<AppointmentModel> pastAppointments = [];
    for (final app in client.appointments) {
      final start = getStartTime(app);
      final norm = normalizeCrmStatus(app.status);
      if (start.isAfter(now) && norm != 'cancelled' && norm != 'absent') {
        upcomingAppointments.add(app);
      } else {
        pastAppointments.add(app);
      }
    }
    upcomingAppointments
        .sort((a, b) => getStartTime(a).compareTo(getStartTime(b)));
    pastAppointments.sort((a, b) => getStartTime(b).compareTo(getStartTime(a)));

    return LayoutBuilder(
      builder: (context, constraints) {
        final wideKpis = constraints.maxWidth >= 560;

        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            widget.isDesktopPane ? 32 : 20,
            24,
            widget.isDesktopPane ? 32 : 20,
            40,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 1. EN-TÊTE CLIENT (Avatar + Nom + Coordonnées + Pilule fiabilité)
                  _buildHeader(client),
                  const SizedBox(height: 20),

                  // 2. BARRE D'ACTIONS RAPIDES (Réserver, Appeler, SMS, WhatsApp)
                  _buildQuickActionsBar(client),
                  const SizedBox(height: 18),

                  // 3. BANDEAU PROCHAIN RDV (si présent)
                  if (client.nextAppointment != null) ...[
                    _buildNextAppointmentBanner(
                      client.nextAppointment!,
                      servicesById,
                      servicesByName,
                    ),
                    const SizedBox(height: 18),
                  ],

                  // 4. CARTE "RELANCE DOUCE" (en évidence si À relancer, discrète/repliée sinon)
                  if (needsFollowUp || client.hasPhone) ...[
                    _buildFollowUpCard(
                      client: client,
                      isHighlighted: needsFollowUp,
                    ),
                    const SizedBox(height: 18),
                  ],

                  // 5. GRILLE KPI INDIVIDUELLE
                  _buildClientKpiGrid(client, wideKpis: wideKpis),
                  const SizedBox(height: 24),

                  // 6. HISTORIQUE CHRONOLOGIQUE (À venir / Passés)
                  if (upcomingAppointments.isNotEmpty) ...[
                    _buildHistorySectionHeader(
                      'À VENIR (${upcomingAppointments.length})',
                    ),
                    const SizedBox(height: 10),
                    ...upcomingAppointments.map(
                      (app) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _ClientAppointmentHistoryCard(
                          appointment: app,
                          servicesById: servicesById,
                          servicesByName: servicesByName,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  _buildHistorySectionHeader(
                    'PASSÉS (${pastAppointments.length})',
                  ),
                  const SizedBox(height: 10),
                  if (pastAppointments.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFAFAFA),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: _thinBorder),
                      ),
                      child: Text(
                        'Aucun rendez-vous passé pour le moment.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13.5,
                          color: Colors.grey.shade600,
                        ),
                      ),
                    )
                  else
                    ...pastAppointments.map(
                      (app) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _ClientAppointmentHistoryCard(
                          appointment: app,
                          servicesById: servicesById,
                          servicesByName: servicesByName,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildHeader(CrmClient client) {
    final isReliable = client.absentCount == 0 && client.cancelledCount == 0;
    final hasRedAlert = client.absentCount >= 2;

    final reliabilityBg = isReliable
        ? const Color(0xFFECFDF5)
        : (hasRedAlert
            ? const Color(0xFFFEE2E2)
            : const Color(0xFFFEF3C7));
    final reliabilityColor = isReliable
        ? const Color(0xFF047857)
        : (hasRedAlert
            ? const Color(0xFFB91C1C)
            : const Color(0xFFB45309));
    final reliabilityText = isReliable
        ? 'Fiable · 0 absence'
        : '${client.absentCount} absence${client.absentCount > 1 ? 's' : ''} · ${client.cancelledCount} annulation${client.cancelledCount > 1 ? 's' : ''}';

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AvatarWidget(
          photoBase64: client.photoUrl,
          initial: client.initials,
          size: 62,
          backgroundColor: _selectedBg,
          textColor: _matteBlack,
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                client.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: _matteBlack,
                  letterSpacing: -0.5,
                  height: 1.15,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  if (client.hasPhone)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.phone_outlined,
                          size: 14,
                          color: Colors.grey.shade600,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          client.phone!,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: Colors.grey.shade700,
                          ),
                        ),
                      ],
                    ),
                  if (client.email.isNotEmpty)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.mail_outline_rounded,
                          size: 14,
                          color: Colors.grey.shade600,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          client.email,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: Colors.grey.shade700,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: reliabilityBg,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isReliable
                          ? Icons.verified_outlined
                          : Icons.info_outline_rounded,
                      size: 13,
                      color: reliabilityColor,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      reliabilityText,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: reliabilityColor,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildQuickActionsBar(CrmClient client) {
    final hasPhone = client.hasPhone;

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        // Bouton noir principal : Réserver
        ElevatedButton.icon(
          onPressed: _openBookingForClient,
          style: ElevatedButton.styleFrom(
            backgroundColor: _matteBlack,
            foregroundColor: Colors.white,
            elevation: 0,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(11),
            ),
          ),
          icon: const Icon(Icons.event_available_outlined, size: 17),
          label: const Text(
            'Réserver',
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
          ),
        ),

        // Boutons secondaires contour fin (#E5E7EB)
        _buildSecondaryActionButton(
          icon: Icons.phone_outlined,
          label: 'Appeler',
          enabled: hasPhone,
          onTap: hasPhone
              ? () => PhoneLauncherHelper.launchCall(context, client.phone!)
              : null,
        ),
        _buildSecondaryActionButton(
          icon: Icons.sms_outlined,
          label: 'SMS',
          enabled: hasPhone,
          onTap: hasPhone
              ? () => PhoneLauncherHelper.launchSms(context, client.phone!)
              : null,
        ),
        _buildSecondaryActionButton(
          icon: Icons.chat_bubble_outline_rounded,
          label: 'WhatsApp',
          enabled: hasPhone,
          onTap: hasPhone
              ? () => PhoneLauncherHelper.launchWhatsApp(context, client.phone!)
              : null,
        ),
      ],
    );
  }

  Widget _buildSecondaryActionButton({
    required IconData icon,
    required String label,
    required bool enabled,
    required VoidCallback? onTap,
  }) {
    return OutlinedButton.icon(
      onPressed: enabled ? onTap : null,
      style: OutlinedButton.styleFrom(
        foregroundColor: _matteBlack,
        disabledForegroundColor: Colors.grey.shade400,
        backgroundColor: enabled ? Colors.white : const Color(0xFFFAFAFA),
        side: BorderSide(
          color: enabled ? _thinBorder : Colors.grey.shade200,
          width: 1,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(11),
        ),
      ),
      icon: Icon(icon, size: 16),
      label: Text(
        label,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
    );
  }

  Widget _buildNextAppointmentBanner(
    AppointmentModel nextApp,
    Map<String, PrestationModel> servicesById,
    Map<String, PrestationModel> servicesByName,
  ) {
    final start = getStartTime(nextApp);
    final dayFmt = _capitalizeCrm(DateFormat('EEE d MMM', 'fr_FR').format(start));
    final timeFmt = formatHourMinute(start);
    final svcName = (nextApp.serviceName?.trim().isNotEmpty == true)
        ? nextApp.serviceName!.trim()
        : (servicesById[nextApp.serviceId?.trim() ?? '']?.name ?? 'Prestation');
    final svcColor = ServiceColorPalette.resolveForAppointment(
      serviceId: nextApp.serviceId,
      serviceName: svcName,
      servicesById: servicesById,
      servicesByName: servicesByName,
    );

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => showAppointmentDetailsBottomSheet(context, nextApp),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: svcColor.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: svcColor.withValues(alpha: 0.28),
            width: 0.9,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: svcColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Prochain RDV : $dayFmt · $timeFmt · $svcName',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: _matteBlack,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: Colors.grey.shade600,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFollowUpCard({
    required CrmClient client,
    required bool isHighlighted,
  }) {
    final bgColor =
        isHighlighted ? const Color(0xFFFFFBEB) : const Color(0xFFFAFAFA);
    final borderColor =
        isHighlighted ? const Color(0xFFFDE68A) : _thinBorder;

    return Container(
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () =>
                setState(() => _isFollowUpExpanded = !_isFollowUpExpanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
              child: Row(
                children: [
                  Icon(
                    Icons.auto_awesome_outlined,
                    size: 17,
                    color: isHighlighted
                        ? const Color(0xFFB45309)
                        : _matteBlack,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isHighlighted
                          ? 'Relance douce · Client à relancer'
                          : 'Relance douce',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: isHighlighted
                            ? const Color(0xFF92400E)
                            : _matteBlack,
                      ),
                    ),
                  ),
                  Icon(
                    _isFollowUpExpanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 20,
                    color: Colors.grey.shade600,
                  ),
                ],
              ),
            ),
          ),
          if (_isFollowUpExpanded) ...[
            Divider(height: 1, thickness: 0.7, color: borderColor),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _followUpController,
                    cursorColor: _matteBlack,
                    minLines: 2,
                    maxLines: 4,
                    style: const TextStyle(
                      fontSize: 13.5,
                      color: _matteBlack,
                      height: 1.35,
                    ),
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: Colors.white,
                      contentPadding: const EdgeInsets.all(12),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: _thinBorder),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide:
                            const BorderSide(color: _matteBlack, width: 1.2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (client.hasPhone)
                        ElevatedButton.icon(
                          onPressed: () => PhoneLauncherHelper.launchSms(
                            context,
                            client.phone!,
                            body: _followUpController.text.trim(),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _matteBlack,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 13,
                              vertical: 9,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(9),
                            ),
                          ),
                          icon: const Icon(Icons.sms_outlined, size: 15),
                          label: const Text(
                            'SMS',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      if (client.hasPhone)
                        OutlinedButton.icon(
                          onPressed: () => PhoneLauncherHelper.launchWhatsApp(
                            context,
                            client.phone!,
                            message: _followUpController.text.trim(),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: _matteBlack,
                            backgroundColor: Colors.white,
                            side: const BorderSide(color: _thinBorder),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 13,
                              vertical: 9,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(9),
                            ),
                          ),
                          icon: const Icon(
                            Icons.chat_bubble_outline_rounded,
                            size: 15,
                          ),
                          label: const Text(
                            'WhatsApp',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      OutlinedButton.icon(
                        onPressed: () => PhoneLauncherHelper.copyToClipboard(
                          context,
                          _followUpController.text.trim(),
                          successMessage: 'Message de relance copié.',
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: _matteBlack,
                          backgroundColor: Colors.white,
                          side: const BorderSide(color: _thinBorder),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 13,
                            vertical: 9,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(9),
                          ),
                        ),
                        icon: const Icon(Icons.copy_rounded, size: 15),
                        label: const Text(
                          'Copier',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildClientKpiGrid(CrmClient client, {required bool wideKpis}) {
    final kpi1 = _ClientKpiCard(
      label: 'Rendez-vous',
      value: '${client.totalAppointments}',
      subtext: '${client.upcomingCount} à venir',
    );
    final kpi2 = _ClientKpiCard(
      label: 'CA généré',
      value: _formatEuroCrm(client.totalRevenue),
      subtext: 'Moy. ${_formatEuroCrm(client.averageBasket)}',
    );
    final kpi3 = _ClientKpiCard(
      label: 'Prestation favorite',
      value: client.favoriteServiceName ?? '—',
      valueFontSize: 15,
      accentDotColor: client.favoriteServiceColor,
      subtext: client.favoriteServiceName != null ? 'Plus fréquente' : 'Aucune',
    );
    final kpi4 = _ClientKpiCard(
      label: 'Rythme moyen',
      value: client.averageIntervalDays == null
          ? '—'
          : (client.averageIntervalDays == 0
              ? 'Même jour'
              : '~${client.averageIntervalDays} j'),
      valueFontSize: client.averageIntervalDays == 0 ? 16 : 20,
      subtext: client.averageIntervalDays == null
          ? 'Moins de 2 visites'
          : (client.averageIntervalDays == 0
              ? 'Visites le même jour'
              : 'Entre 2 visites'),
    );

    if (wideKpis) {
      return Row(
        children: [
          Expanded(child: kpi1),
          const SizedBox(width: 10),
          Expanded(child: kpi2),
          const SizedBox(width: 10),
          Expanded(child: kpi3),
          const SizedBox(width: 10),
          Expanded(child: kpi4),
        ],
      );
    }

    return Column(
      children: [
        Row(
          children: [
            Expanded(child: kpi1),
            const SizedBox(width: 10),
            Expanded(child: kpi2),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(child: kpi3),
            const SizedBox(width: 10),
            Expanded(child: kpi4),
          ],
        ),
      ],
    );
  }

  Widget _buildHistorySectionHeader(String title) {
    return Text(
      title,
      style: TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.1,
        color: Colors.grey.shade500,
      ),
    );
  }
}

class _ClientKpiCard extends StatelessWidget {
  final String label;
  final String value;
  final String subtext;
  final double valueFontSize;
  final Color? accentDotColor;

  const _ClientKpiCard({
    required this.label,
    required this.value,
    required this.subtext,
    this.valueFontSize = 20,
    this.accentDotColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _thinBorder, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: Colors.grey.shade600,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              if (accentDotColor != null) ...[
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: accentDotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: valueFontSize,
                    fontWeight: FontWeight.w800,
                    color: _matteBlack,
                    letterSpacing: -0.4,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            subtext,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: Colors.grey.shade500,
            ),
          ),
        ],
      ),
    );
  }
}

class _ClientAppointmentHistoryCard extends StatelessWidget {
  final AppointmentModel appointment;
  final Map<String, PrestationModel> servicesById;
  final Map<String, PrestationModel> servicesByName;

  const _ClientAppointmentHistoryCard({
    required this.appointment,
    required this.servicesById,
    required this.servicesByName,
  });

  @override
  Widget build(BuildContext context) {
    final start = getStartTime(appointment);
    final dateFmt = DateFormat('d MMM yyyy', 'fr_FR').format(start);
    final statusKey = normalizeCrmStatus(appointment.status);
    final isCancelled = statusKey == 'cancelled';

    final serviceName = (appointment.serviceName?.trim().isNotEmpty == true)
        ? appointment.serviceName!.trim()
        : (servicesById[appointment.serviceId?.trim() ?? '']?.name ??
            'Prestation');
    final serviceColor = ServiceColorPalette.resolveForAppointment(
      serviceId: appointment.serviceId,
      serviceName: serviceName,
      servicesById: servicesById,
      servicesByName: servicesByName,
    );

    return Opacity(
      opacity: isCancelled ? 0.55 : 1.0,
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => showAppointmentDetailsBottomSheet(context, appointment),
          child: Container(
            decoration: BoxDecoration(
              color: isCancelled
                  ? const Color(0xFFFAFAFA)
                  : serviceColor.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isCancelled
                    ? _thinBorder
                    : serviceColor.withValues(alpha: 0.25),
                width: 0.9,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    width: 4,
                    color: isCancelled ? Colors.grey.shade400 : serviceColor,
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Ligne 1 : Date + Plage horaire + Pilule statut alignée à droite
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(
                                child: Text(
                                  '$dateFmt · ${appointment.timeRangeLabel}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: isCancelled
                                        ? Colors.grey.shade500
                                        : serviceColor,
                                    decoration: isCancelled
                                        ? TextDecoration.lineThrough
                                        : null,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              _CrmStatusPill(statusKey: statusKey),
                            ],
                          ),
                          const SizedBox(height: 5),

                          // Ligne 2 : Prestation + Durée à gauche, Prix aligné à droite
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(
                                child: Text(
                                  '$serviceName · ${appointment.formattedDuration}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: isCancelled
                                        ? Colors.grey.shade500
                                        : _matteBlack,
                                    decoration: isCancelled
                                        ? TextDecoration.lineThrough
                                        : null,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                _formatEuroCrm(appointment.price),
                                maxLines: 1,
                                softWrap: false,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: isCancelled
                                      ? Colors.grey.shade500
                                      : _matteBlack,
                                ),
                              ),
                            ],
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
}

class _CrmStatusPill extends StatelessWidget {
  final String statusKey;

  const _CrmStatusPill({required this.statusKey});

  @override
  Widget build(BuildContext context) {
    Color bgColor;
    Color textColor;

    switch (statusKey) {
      case 'confirmed':
        bgColor = _matteBlack;
        textColor = Colors.white;
        break;
      case 'completed':
        bgColor = const Color(0xFFECFDF5);
        textColor = const Color(0xFF047857);
        break;
      case 'absent':
        bgColor = const Color(0xFFFFF7ED);
        textColor = const Color(0xFFC2410C);
        break;
      case 'cancelled':
        bgColor = Colors.grey.shade200;
        textColor = Colors.grey.shade700;
        break;
      default:
        bgColor = _selectedBg;
        textColor = _matteBlack;
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        _crmStatusLabel(statusKey),
        maxLines: 1,
        softWrap: false,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: textColor,
        ),
      ),
    );
  }
}
