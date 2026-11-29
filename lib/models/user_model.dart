import 'package:flutter/foundation.dart';

class DaySchedule {
  final bool isOpen;
  final String openTime;
  final String closeTime;

  const DaySchedule({
    this.isOpen = true,
    this.openTime = '09:00',
    this.closeTime = '19:00',
  });

  DaySchedule copyWith({
    bool? isOpen,
    String? openTime,
    String? closeTime,
  }) {
    return DaySchedule(
      isOpen: isOpen ?? this.isOpen,
      openTime: openTime ?? this.openTime,
      closeTime: closeTime ?? this.closeTime,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'isOpen': isOpen,
      'openTime': openTime,
      'closeTime': closeTime,
    };
  }

  factory DaySchedule.fromMap(Map<String, dynamic>? map) {
    if (map == null) return const DaySchedule();
    return DaySchedule(
      isOpen: map['isOpen'] as bool? ?? true,
      openTime: (map['openTime']?.toString().trim().isNotEmpty == true)
          ? map['openTime'].toString().trim()
          : '09:00',
      closeTime: (map['closeTime']?.toString().trim().isNotEmpty == true)
          ? map['closeTime'].toString().trim()
          : '19:00',
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is DaySchedule &&
        other.isOpen == isOpen &&
        other.openTime == openTime &&
        other.closeTime == closeTime;
  }

  @override
  int get hashCode => Object.hash(isOpen, openTime, closeTime);
}

class UserModel {
  final String id;
  final String email;
  final String role;
  final String displayName;
  final DateTime createdAt;
  final bool isProfileComplete;
  final bool isPremium;
  final String? firstName;
  final String? lastName;
  final String? specialty;
  final String? city;
  final String? phoneNumber;
  final String? description;
  final String openTime;
  final String closeTime;
  final int slotDuration;
  final List<int> closedDays;
  final Map<int, DaySchedule> weeklySchedule;
  final List<String> salonIds;
  final String? activeSalonId;
  final int loyaltyPoints;

  bool get isPro =>
      role.toLowerCase().trim() == 'pro' ||
      role.toLowerCase().trim() == 'coiffeur';

  UserModel({
    required this.id,
    required this.email,
    required this.role,
    required this.displayName,
    required this.createdAt,
    this.isProfileComplete = false,
    this.isPremium = false,
    this.firstName,
    this.lastName,
    this.specialty,
    this.city,
    this.phoneNumber,
    this.description,
    this.openTime = '09:00',
    this.closeTime = '19:00',
    this.slotDuration = 30,
    this.closedDays = const [],
    this.weeklySchedule = const {},
    this.salonIds = const [],
    this.activeSalonId,
    this.loyaltyPoints = 0,
  });

  UserModel copyWith({
    String? id,
    String? email,
    String? role,
    String? displayName,
    DateTime? createdAt,
    bool? isProfileComplete,
    bool? isPremium,
    String? firstName,
    String? lastName,
    String? specialty,
    String? city,
    String? phoneNumber,
    String? description,
    String? openTime,
    String? closeTime,
    int? slotDuration,
    List<int>? closedDays,
    Map<int, DaySchedule>? weeklySchedule,
    List<String>? salonIds,
    String? activeSalonId,
    int? loyaltyPoints,
  }) {
    return UserModel(
      id: id ?? this.id,
      email: email ?? this.email,
      role: role ?? this.role,
      displayName: displayName ?? this.displayName,
      createdAt: createdAt ?? this.createdAt,
      isProfileComplete: isProfileComplete ?? this.isProfileComplete,
      isPremium: isPremium ?? this.isPremium,
      firstName: firstName ?? this.firstName,
      lastName: lastName ?? this.lastName,
      specialty: specialty ?? this.specialty,
      city: city ?? this.city,
      phoneNumber: phoneNumber ?? this.phoneNumber,
      description: description ?? this.description,
      openTime: openTime ?? this.openTime,
      closeTime: closeTime ?? this.closeTime,
      slotDuration: slotDuration ?? this.slotDuration,
      closedDays: closedDays ?? this.closedDays,
      weeklySchedule: weeklySchedule ?? this.weeklySchedule,
      salonIds: salonIds ?? this.salonIds,
      activeSalonId: activeSalonId ?? this.activeSalonId,
      loyaltyPoints: loyaltyPoints ?? this.loyaltyPoints,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'email': email,
      'role': role,
      'displayName': displayName,
      'createdAt': createdAt,
      'isProfileComplete': isProfileComplete,
      'isPremium': isPremium,
      if (firstName != null) 'firstName': firstName,
      if (lastName != null) 'lastName': lastName,
      if (specialty != null) 'specialty': specialty,
      if (city != null) 'city': city,
      if (phoneNumber != null) 'phoneNumber': phoneNumber,
      if (description != null) 'description': description,
      'openTime': openTime,
      'closeTime': closeTime,
      'slotDuration': slotDuration,
      'closedDays': closedDays,
      if (weeklySchedule.isNotEmpty)
        'weeklySchedule': weeklySchedule.map(
          (key, value) => MapEntry(key.toString(), value.toMap()),
        ),
      'salonIds': salonIds,
      'activeSalonId': activeSalonId,
      'loyaltyPoints': loyaltyPoints,
    };
  }

  factory UserModel.fromMap(Map<String, dynamic> map) {
    final rawClosedDays = map['closedDays'];
    final parsedClosedDays = rawClosedDays is List
        ? rawClosedDays
            .whereType<num>()
            .map((e) => e.toInt())
            .toList()
        : const <int>[];

    List<String> parsedSalonIds = const <String>[];
    try {
      if (map['salonIds'] is List) {
        parsedSalonIds = List<String>.from(
          (map['salonIds'] as List)
              .where((e) => e != null)
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty),
        );
      }
    } catch (_) {
      parsedSalonIds = const <String>[];
    }

    final rawWeeklySchedule = map['weeklySchedule'];
    final Map<int, DaySchedule> parsedSchedule = {};
    if (rawWeeklySchedule is Map) {
      rawWeeklySchedule.forEach((key, value) {
        final dayIndex = int.tryParse(key.toString());
        if (dayIndex != null && value is Map) {
          parsedSchedule[dayIndex] = DaySchedule.fromMap(
            Map<String, dynamic>.from(value),
          );
        }
      });
    }

    DateTime parsedCreatedAt = DateTime.now();
    try {
      final rawCreatedAt = map['createdAt'];
      if (rawCreatedAt != null) {
        if (rawCreatedAt is DateTime) {
          parsedCreatedAt = rawCreatedAt;
        } else if (rawCreatedAt.runtimeType.toString().contains('Timestamp')) {
          parsedCreatedAt = (rawCreatedAt as dynamic).toDate();
        } else {
          parsedCreatedAt =
              DateTime.tryParse(rawCreatedAt.toString()) ?? DateTime.now();
        }
      }
    } catch (_) {
      parsedCreatedAt = DateTime.now();
    }

    final rawLoyalty = map['loyaltyPoints'];
    final parsedLoyaltyPoints = rawLoyalty is num
        ? rawLoyalty.toInt()
        : int.tryParse(rawLoyalty?.toString() ?? '0') ?? 0;

    return UserModel(
      id: (map['id'] ?? '').toString(),
      email: (map['email'] ?? '').toString(),
      role: (map['role'] ?? 'client').toString(),
      displayName: (map['displayName'] ?? '').toString(),
      createdAt: parsedCreatedAt,
      isProfileComplete: map['isProfileComplete'] == true,
      isPremium: map['isPremium'] == true ||
          map['isPremium']?.toString().toLowerCase() == 'true' ||
          map['isVip'] == true,
      firstName: map['firstName']?.toString(),
      lastName: map['lastName']?.toString(),
      specialty: map['specialty']?.toString(),
      city: map['city']?.toString(),
      phoneNumber: (map['phoneNumber'] ?? map['phone'])?.toString(),
      description: (map['description'] ?? map['bio'])?.toString(),
      openTime: (map['openTime']?.toString().trim().isNotEmpty == true)
          ? map['openTime'].toString().trim()
          : '09:00',
      closeTime: (map['closeTime']?.toString().trim().isNotEmpty == true)
          ? map['closeTime'].toString().trim()
          : '19:00',
      slotDuration: (map['slotDuration'] as num?)?.toInt() ?? 30,
      closedDays: parsedClosedDays,
      weeklySchedule: parsedSchedule,
      salonIds: parsedSalonIds,
      activeSalonId: map['activeSalonId']?.toString(),
      loyaltyPoints: parsedLoyaltyPoints,
    );
  }

  @override
  String toString() {
    return 'UserModel(id: $id, email: $email, role: $role, displayName: $displayName, createdAt: $createdAt, isProfileComplete: $isProfileComplete)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
  
    return other is UserModel &&
      other.id == id &&
      other.email == email &&
      other.role == role &&
      other.displayName == displayName &&
      other.createdAt == createdAt &&
      other.isProfileComplete == isProfileComplete &&
      other.isPremium == isPremium &&
      other.firstName == firstName &&
      other.lastName == lastName &&
      other.specialty == specialty &&
      other.city == city &&
      other.openTime == openTime &&
      other.closeTime == closeTime &&
      other.slotDuration == slotDuration &&
      listEquals(other.closedDays, closedDays) &&
      mapEquals(other.weeklySchedule, weeklySchedule) &&
      listEquals(other.salonIds, salonIds) &&
      other.activeSalonId == activeSalonId;
  }

  @override
  int get hashCode {
    return id.hashCode ^
      email.hashCode ^
      role.hashCode ^
      displayName.hashCode ^
      createdAt.hashCode ^
      isProfileComplete.hashCode ^
      isPremium.hashCode ^
      firstName.hashCode ^
      lastName.hashCode ^
      specialty.hashCode ^
      city.hashCode ^
      openTime.hashCode ^
      closeTime.hashCode ^
      slotDuration.hashCode ^
      Object.hashAll(closedDays) ^
      Object.hashAll(weeklySchedule.entries) ^
      Object.hashAll(salonIds) ^
      activeSalonId.hashCode;
  }
}
