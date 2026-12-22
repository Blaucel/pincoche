import 'package:supabase_flutter/supabase_flutter.dart';

import '../../domain/models/family_group.dart';
import '../../domain/models/parking_location.dart';
import '../../domain/models/vehicle.dart';
import 'group_repository.dart';
import 'parking_repository.dart';

/// Repositorio en memoria para probar visualmente grupos, vehículos y QR en DEMO_MODE.
class DemoGroupRepository extends GroupRepository {
  static const String demoUserId = 'demo-user-1';

  final List<FamilyGroup> _groups = [
    FamilyGroup(
      id: 'demo-group-1',
      name: 'Familia García',
      role: GroupRole.admin,
      createdAt: DateTime(2026, 11, 1, 10),
    ),
  ];

  final List<Vehicle> _vehicles = [
    Vehicle(
      id: 'demo-car-1',
      groupId: 'demo-group-1',
      name: 'Golf Gris',
      colorHex: '#6B7280',
      iconKey: 'car',
      createdAt: DateTime(2026, 11, 1, 10, 5),
    ),
    Vehicle(
      id: 'demo-car-2',
      groupId: 'demo-group-1',
      name: 'Polo Azul',
      colorHex: '#2563EB',
      iconKey: 'electric',
      createdAt: DateTime(2026, 11, 2, 12, 0),
    ),
  ];

  final Map<String, List<GroupMember>> _membersByGroup = {
    'demo-group-1': [
      GroupMember(
        userId: demoUserId,
        displayName: 'Elena (Tú)',
        avatarUrl: null,
        role: GroupRole.admin,
        joinedAt: DateTime(2026, 11, 1, 10),
      ),
      GroupMember(
        userId: 'demo-user-2',
        displayName: 'Carlos',
        avatarUrl: null,
        role: GroupRole.member,
        joinedAt: DateTime(2026, 11, 1, 11),
      ),
      GroupMember(
        userId: 'demo-user-3',
        displayName: 'Lucía',
        avatarUrl: null,
        role: GroupRole.member,
        joinedAt: DateTime(2026, 11, 3, 18),
      ),
    ],
  };

  @override
  Future<List<FamilyGroup>> fetchMyGroups() async => List.of(_groups);

  @override
  Future<String> createGroupWithVehicle({
    required String groupName,
    required String vehicleName,
    required String colorHex,
    String iconKey = 'car',
  }) async {
    final now = DateTime.now();
    final groupId = 'demo-group-${now.millisecondsSinceEpoch}';
    _groups.add(
      FamilyGroup(
        id: groupId,
        name: groupName.trim(),
        role: GroupRole.admin,
        createdAt: now,
      ),
    );
    _membersByGroup[groupId] = [
      GroupMember(
        userId: demoUserId,
        displayName: 'Elena (Tú)',
        avatarUrl: null,
        role: GroupRole.admin,
        joinedAt: now,
      ),
    ];
    _vehicles.add(
      Vehicle(
        id: 'demo-car-${now.millisecondsSinceEpoch}',
        groupId: groupId,
        name: vehicleName.trim(),
        colorHex: colorHex,
        iconKey: iconKey,
        createdAt: now,
      ),
    );
    return groupId;
  }

  @override
  Future<List<Vehicle>> fetchVehiclesForGroups(List<String> groupIds) async {
    return _vehicles.where((v) => groupIds.contains(v.groupId)).toList();
  }

  @override
  Future<Vehicle> addVehicle({
    required String groupId,
    required String name,
    required String colorHex,
    String iconKey = 'car',
  }) async {
    final vehicle = Vehicle(
      id: 'demo-car-${DateTime.now().millisecondsSinceEpoch}',
      groupId: groupId,
      name: name.trim(),
      colorHex: colorHex,
      iconKey: iconKey,
      createdAt: DateTime.now(),
    );
    _vehicles.add(vehicle);
    return vehicle;
  }

  @override
  Future<Vehicle> updateVehicle({
    required String vehicleId,
    required String name,
    required String colorHex,
    required String iconKey,
  }) async {
    final index = _vehicles.indexWhere((v) => v.id == vehicleId);
    if (index == -1) {
      throw StateError('Vehículo no encontrado: $vehicleId');
    }
    final existing = _vehicles[index];
    final updated = Vehicle(
      id: existing.id,
      groupId: existing.groupId,
      name: name.trim(),
      colorHex: colorHex,
      iconKey: iconKey,
      createdAt: existing.createdAt,
    );
    _vehicles[index] = updated;
    return updated;
  }

  @override
  Future<void> deleteVehicle(String vehicleId) async {
    _vehicles.removeWhere((v) => v.id == vehicleId);
  }

  @override
  Future<List<GroupMember>> fetchGroupMembers(String groupId) async {
    return List.of(_membersByGroup[groupId] ?? const []);
  }

  @override
  Future<void> removeMember({
    required String groupId,
    required String userId,
  }) async {
    _membersByGroup[groupId]?.removeWhere((m) => m.userId == userId);
  }

  @override
  Future<void> renameGroup({
    required String groupId,
    required String name,
  }) async {
    final idx = _groups.indexWhere((g) => g.id == groupId);
    if (idx == -1) return;
    final old = _groups[idx];
    _groups[idx] = FamilyGroup(
      id: old.id,
      name: name.trim(),
      role: old.role,
      createdAt: old.createdAt,
    );
  }

  @override
  Future<void> transferAdminRole({
    required String groupId,
    required String newAdminUserId,
  }) async {
    final gIdx = _groups.indexWhere((g) => g.id == groupId);
    if (gIdx != -1) {
      final old = _groups[gIdx];
      _groups[gIdx] = FamilyGroup(
        id: old.id,
        name: old.name,
        role: GroupRole.member,
        createdAt: old.createdAt,
      );
    }
    final list = _membersByGroup[groupId];
    if (list == null) return;
    _membersByGroup[groupId] = list.map((m) {
      final role = m.userId == newAdminUserId
          ? GroupRole.admin
          : (m.userId == demoUserId ? GroupRole.member : m.role);
      return GroupMember(
        userId: m.userId,
        displayName: m.displayName,
        avatarUrl: m.avatarUrl,
        role: role,
        joinedAt: m.joinedAt,
      );
    }).toList();
  }

  @override
  Future<GroupInvite> createQrInvite({
    required String groupId,
    required String groupName,
    int ttlMinutes = 30,
    int maxUses = 1,
  }) async {
    final now = DateTime.now();
    return GroupInvite(
      token: 'demo_invite_${now.millisecondsSinceEpoch}',
      groupId: groupId,
      groupName: groupName,
      expiresAt: now.add(Duration(minutes: ttlMinutes)),
    );
  }

  @override
  Future<String> redeemQrInvite(String rawToken) async {
    return _groups.first.id;
  }
}

/// Repositorio en memoria de últimos 5 aparcamientos por vehículo para DEMO_MODE.
class DemoParkingRepository extends ParkingRepository {
  DemoParkingRepository() {
    final now = DateTime.now();
    _byVehicle = {
      'demo-car-1': [
        ParkingLocation(
          id: 'p1-1',
          vehicleId: 'demo-car-1',
          latitude: 40.41920,
          longitude: -3.68870,
          accuracyM: 6,
          source: ParkingSource.auto,
          parkedAt: now.subtract(const Duration(minutes: 24)),
        ),
        ParkingLocation(
          id: 'p1-2',
          vehicleId: 'demo-car-1',
          latitude: 40.42410,
          longitude: -3.69280,
          accuracyM: 8,
          source: ParkingSource.auto,
          parkedAt: now.subtract(const Duration(hours: 6)),
        ),
        ParkingLocation(
          id: 'p1-3',
          vehicleId: 'demo-car-1',
          latitude: 40.41530,
          longitude: -3.69940,
          accuracyM: 10,
          source: ParkingSource.manual,
          parkedAt: now.subtract(const Duration(days: 1, hours: 2)),
        ),
        ParkingLocation(
          id: 'p1-4',
          vehicleId: 'demo-car-1',
          latitude: 40.42890,
          longitude: -3.68120,
          accuracyM: 7,
          source: ParkingSource.auto,
          parkedAt: now.subtract(const Duration(days: 2)),
        ),
        ParkingLocation(
          id: 'p1-5',
          vehicleId: 'demo-car-1',
          latitude: 40.41180,
          longitude: -3.69150,
          accuracyM: 12,
          source: ParkingSource.auto,
          parkedAt: now.subtract(const Duration(days: 3)),
        ),
      ],
      'demo-car-2': [
        ParkingLocation(
          id: 'p2-1',
          vehicleId: 'demo-car-2',
          latitude: 40.42280,
          longitude: -3.68450,
          accuracyM: 5,
          source: ParkingSource.auto,
          parkedAt: now.subtract(const Duration(hours: 2)),
        ),
        ParkingLocation(
          id: 'p2-2',
          vehicleId: 'demo-car-2',
          latitude: 40.42210,
          longitude: -3.70110,
          accuracyM: 9,
          source: ParkingSource.manual,
          parkedAt: now.subtract(const Duration(days: 1)),
        ),
        ParkingLocation(
          id: 'p2-3',
          vehicleId: 'demo-car-2',
          latitude: 40.41650,
          longitude: -3.68440,
          accuracyM: 11,
          source: ParkingSource.auto,
          parkedAt: now.subtract(const Duration(days: 2, hours: 5)),
        ),
      ],
    };
  }

  late final Map<String, List<ParkingLocation>> _byVehicle;

  @override
  Future<Map<String, List<ParkingLocation>>> fetchRecentParkings(
    List<String> vehicleIds,
  ) async {
    return {
      for (final id in vehicleIds)
        id: List.of(_byVehicle[id] ?? const []),
    };
  }

  @override
  Future<ParkingLocation> recordParking({
    required String vehicleId,
    required double latitude,
    required double longitude,
    double? accuracyM,
    ParkingSource source = ParkingSource.manual,
    DateTime? parkedAt,
  }) async {
    final loc = ParkingLocation(
      id: 'demo-park-${DateTime.now().millisecondsSinceEpoch}',
      vehicleId: vehicleId,
      latitude: latitude,
      longitude: longitude,
      accuracyM: accuracyM ?? 6,
      source: source,
      parkedAt: parkedAt ?? DateTime.now(),
    );
    final list = _byVehicle.putIfAbsent(vehicleId, () => <ParkingLocation>[]);
    list.insert(0, loc);
    if (list.length > 5) {
      list.removeRange(5, list.length);
    }
    return loc;
  }

  @override
  RealtimeChannel? subscribeToParkingUpdates({
    required void Function() onChanged,
  }) => null;

  @override
  Future<void> unsubscribe(RealtimeChannel? channel) async {}
}
