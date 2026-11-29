import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../models/appointment_model.dart';
import '../providers/crm_providers.dart';

class ClientProfileScreen extends ConsumerWidget {
  final CrmClient client;
  final String coiffeurId;

  const ClientProfileScreen({
    super.key,
    required this.client,
    required this.coiffeurId,
  });

  String _formatPrice(double price) {
    if (price == price.roundToDouble()) {
      return '${price.toInt()} €';
    }
    return '${price.toStringAsFixed(2)} €';
  }

  String _capitalize(String value) {
    if (value.isEmpty) return value;
    return value[0].toUpperCase() + value.substring(1);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final historyAsync = ref.watch(
      clientHistoryProvider((clientId: client.id, coiffeurId: coiffeurId)),
    );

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
          'Fiche Client',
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
      body: historyAsync.when(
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
              'Erreur lors du chargement de l\'historique.\n$error',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey.shade600),
            ),
          ),
        ),
        data: (appointments) {
          final totalSpent = appointments
              .where((a) =>
                  a.status.toLowerCase() != 'cancelled' &&
                  a.status.toLowerCase() != 'annulé')
              .fold<double>(0.0, (sum, a) => sum + a.price);

          return CustomScrollView(
            slivers: [
              // En-tête : Nom du client en grand (headlineLarge) et métriques rapides
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        client.name,
                        style: Theme.of(context)
                            .textTheme
                            .headlineLarge
                            ?.copyWith(
                              fontWeight: FontWeight.w900,
                              color: Colors.black,
                              letterSpacing: -0.8,
                            ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          _StatBadge(
                            label: appointments.length <= 1
                                ? '${appointments.length} rendez-vous'
                                : '${appointments.length} rendez-vous',
                          ),
                          const SizedBox(width: 8),
                          _StatBadge(
                            label: 'Total : ${_formatPrice(totalSpent)}',
                          ),
                        ],
                      ),
                      const SizedBox(height: 24),
                      Divider(
                        height: 1,
                        thickness: 0.5,
                        color: Colors.grey.shade200,
                      ),
                      const SizedBox(height: 20),
                      const Text(
                        'HISTORIQUE DES RENDEZ-VOUS',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Colors.grey,
                          letterSpacing: 1.1,
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                  ),
                ),
              ),

              // Liste chronologique des rendez-vous
              if (appointments.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 32,
                    ),
                    child: Center(
                      child: Text(
                        'Aucun rendez-vous dans l\'historique.',
                        style: TextStyle(
                          fontSize: 15,
                          color: Colors.grey.shade500,
                        ),
                      ),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final appointment = appointments[index];
                        return _AppointmentHistoryCard(
                          appointment: appointment,
                          formattedDate: _capitalize(
                            DateFormat('EEEE d MMMM yyyy', 'fr_FR')
                                .format(appointment.date),
                          ),
                          priceString: _formatPrice(appointment.price),
                        );
                      },
                      childCount: appointments.length,
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _StatBadge extends StatelessWidget {
  final String label;

  const _StatBadge({required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.grey.shade100,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: Colors.grey.shade800,
        ),
      ),
    );
  }
}

class _AppointmentHistoryCard extends StatelessWidget {
  final AppointmentModel appointment;
  final String formattedDate;
  final String priceString;

  const _AppointmentHistoryCard({
    required this.appointment,
    required this.formattedDate,
    required this.priceString,
  });

  bool get _isCancelled {
    final status = appointment.status.toLowerCase().trim();
    return status == 'cancelled' || status == 'annulé';
  }

  @override
  Widget build(BuildContext context) {
    final service = (appointment.serviceName?.trim().isNotEmpty == true)
        ? appointment.serviceName!.trim()
        : 'Prestation';
    final hasNote = appointment.note != null && appointment.note!.trim().isNotEmpty;

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: _isCancelled ? Colors.grey.shade50 : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: _isCancelled ? Colors.grey.shade300 : Colors.grey.shade200,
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
                child: Text(
                  formattedDate,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: _isCancelled
                        ? Colors.grey.shade500
                        : Colors.grey.shade600,
                    decoration:
                        _isCancelled ? TextDecoration.lineThrough : null,
                  ),
                ),
              ),
              if (_isCancelled)
                Container(
                  margin: const EdgeInsets.only(right: 6),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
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
                ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 9,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: _isCancelled ? Colors.grey.shade300 : Colors.black,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  appointment.timeSlot,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: _isCancelled ? Colors.grey.shade700 : Colors.white,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  service,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: _isCancelled ? Colors.grey.shade600 : Colors.black,
                    letterSpacing: -0.2,
                    decoration:
                        _isCancelled ? TextDecoration.lineThrough : null,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                priceString,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: _isCancelled ? Colors.grey.shade600 : Colors.black,
                  decoration:
                      _isCancelled ? TextDecoration.lineThrough : null,
                ),
              ),
            ],
          ),

          // Zone dédiée aux détails techniques / notes
          if (hasNote) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.grey.shade50,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.grey.shade200),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.sticky_note_2_outlined,
                    size: 16,
                    color: Colors.black,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'DÉTAILS TECHNIQUES & NOTES',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: Colors.grey,
                            letterSpacing: 0.8,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          appointment.note!.trim(),
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: Colors.black,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

