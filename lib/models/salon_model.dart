import 'dart:math';
import 'package:flutter/foundation.dart';

class SalonModel {
  final String id;
  final String name;
  final String city;
  final String type; // 'independent' ou 'salon'
  final String ownerId;
  final List<String> staffIds;
  final String? inviteCode;

  SalonModel({
    required this.id,
    required this.name,
    required this.city,
    required this.type,
    required this.ownerId,
    List<String>? staffIds,
    this.inviteCode,
  }) : staffIds = (staffIds != null && staffIds.isNotEmpty)
            ? staffIds
            : (ownerId.isNotEmpty ? [ownerId] : const []);

  /// Génère un code d'invitation aléatoire de 6 caractères alphanumériques en majuscules (ex: "SNIP42")
  static String generateInviteCode() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rnd = Random.secure();
    return List.generate(6, (_) => chars[rnd.nextInt(chars.length)]).join();
  }

  SalonModel copyWith({
    String? id,
    String? name,
    String? city,
    String? type,
    String? ownerId,
    List<String>? staffIds,
    String? inviteCode,
  }) {
    return SalonModel(
      id: id ?? this.id,
      name: name ?? this.name,
      city: city ?? this.city,
      type: type ?? this.type,
      ownerId: ownerId ?? this.ownerId,
      staffIds: staffIds ?? this.staffIds,
      inviteCode: inviteCode ?? this.inviteCode,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'city': city,
      'type': type,
      'ownerId': ownerId,
      'staffIds': staffIds.isNotEmpty
          ? staffIds
          : (ownerId.isNotEmpty ? [ownerId] : const <String>[]),
      'inviteCode': type == 'salon' ? inviteCode : null,
    };
  }

  factory SalonModel.fromMap(Map<String, dynamic> map, {String? docId}) {
    final ownerId = (map['ownerId'] ?? '').toString().trim();
    final rawStaffIds = map['staffIds'];
    final parsedStaffIds = rawStaffIds is List
        ? rawStaffIds
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList()
        : <String>[];

    if (parsedStaffIds.isEmpty && ownerId.isNotEmpty) {
      parsedStaffIds.add(ownerId);
    }

    final rawType = (map['type'] ?? 'independent').toString().toLowerCase().trim();
    final normalizedType = rawType == 'salon' ? 'salon' : 'independent';

    final rawInviteCode = map['inviteCode']?.toString().trim().toUpperCase();
    final parsedInviteCode = (normalizedType == 'salon' &&
            rawInviteCode != null &&
            rawInviteCode.isNotEmpty)
        ? rawInviteCode
        : null;

    return SalonModel(
      id: (docId != null && docId.isNotEmpty)
          ? docId
          : (map['id'] ?? '').toString(),
      name: (map['name'] ?? '').toString().trim(),
      city: (map['city'] ?? '').toString().trim(),
      type: normalizedType,
      ownerId: ownerId,
      staffIds: parsedStaffIds,
      inviteCode: parsedInviteCode,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is SalonModel &&
        other.id == id &&
        other.name == name &&
        other.city == city &&
        other.type == type &&
        other.ownerId == ownerId &&
        listEquals(other.staffIds, staffIds) &&
        other.inviteCode == inviteCode;
  }

  @override
  int get hashCode => Object.hash(
        id,
        name,
        city,
        type,
        ownerId,
        Object.hashAll(staffIds),
        inviteCode,
      );
}
