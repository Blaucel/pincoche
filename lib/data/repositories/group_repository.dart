import '../../domain/models/family_group.dart';
import '../../domain/models/vehicle.dart';
import '../services/supabase_service.dart';

/// Repositorio para grupos familiares, invitaciones QR y vehículos.
class GroupRepository {
  Future<List<FamilyGroup>> fetchMyGroups() async {
    final client = SupabaseService.client;
    final uid = client.auth.currentUser?.id;
    if (uid == null) return const [];

    final rows = await client
        .from('group_members')
        .select('role, joined_at, family_groups(id, name, created_at)')
        .eq('user_id', uid);

    final groups = <FamilyGroup>[];
    for (final row in (rows as List<dynamic>).cast<Map<String, dynamic>>()) {
      final fg = row['family_groups'] as Map<String, dynamic>?;
      if (fg == null) continue;
      groups.add(
        FamilyGroup(
          id: fg['id'] as String,
          name: fg['name'] as String,
          role: GroupRole.fromString((row['role'] as String?) ?? 'member'),
          createdAt: DateTime.parse(fg['created_at'] as String),
        ),
      );
    }
    groups.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return groups;
  }

  Future<String> createGroupWithVehicle({
    required String groupName,
    required String vehicleName,
    required String colorHex,
    String iconKey = 'car',
  }) async {
    final res = await SupabaseService.client.rpc(
      'create_family_group_with_vehicle',
      params: {
        'group_name': groupName.trim(),
        'vehicle_name': vehicleName.trim(),
        'color_hex': colorHex,
        'icon_key': iconKey,
      },
    );
    return res as String;
  }

  Future<List<Vehicle>> fetchVehiclesForGroups(List<String> groupIds) async {
    if (groupIds.isEmpty) return const [];
    final rows = await SupabaseService.client
        .from('vehicles')
        .select()
        .inFilter('group_id', groupIds)
        .order('created_at', ascending: true);

    return (rows as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .map(Vehicle.fromJson)
        .toList();
  }

  Future<Vehicle> addVehicle({
    required String groupId,
    required String name,
    required String colorHex,
    String iconKey = 'car',
  }) async {
    final row = await SupabaseService.client
        .from('vehicles')
        .insert({
          'group_id': groupId,
          'name': name.trim(),
          'color_hex': colorHex,
          'icon_key': iconKey,
        })
        .select()
        .single();
    return Vehicle.fromJson(row);
  }

  Future<Vehicle> updateVehicle({
    required String vehicleId,
    required String name,
    required String colorHex,
    required String iconKey,
  }) async {
    final row = await SupabaseService.client
        .from('vehicles')
        .update({
          'name': name.trim(),
          'color_hex': colorHex,
          'icon_key': iconKey,
        })
        .eq('id', vehicleId)
        .select()
        .single();
    return Vehicle.fromJson(row);
  }

  Future<void> deleteVehicle(String vehicleId) async {
    await SupabaseService.client.from('vehicles').delete().eq('id', vehicleId);
  }

  Future<List<GroupMember>> fetchGroupMembers(String groupId) async {
    final rows = await SupabaseService.client
        .from('group_members')
        .select('user_id, role, joined_at')
        .eq('group_id', groupId)
        .order('joined_at', ascending: true);

    final memberRows = (rows as List<dynamic>).cast<Map<String, dynamic>>();
    if (memberRows.isEmpty) return const [];

    final userIds = memberRows
        .map((row) => row['user_id'] as String)
        .toSet()
        .toList();
    final rawProfiles = await SupabaseService.client
        .from('profiles')
        .select('id, display_name, avatar_url')
        .inFilter('id', userIds);

    final profileRows =
        (rawProfiles as List<dynamic>).cast<Map<String, dynamic>>();
    return mergeMembersWithProfiles(memberRows, profileRows);
  }

  /// Combina filas de `group_members` y `profiles` sin depender de un join implícito en PostgREST.
  static List<GroupMember> mergeMembersWithProfiles(
    List<Map<String, dynamic>> memberRows,
    List<Map<String, dynamic>> profileRows,
  ) {
    final profilesById = <String, Map<String, dynamic>>{
      for (final p in profileRows) p['id'] as String: p,
    };

    return memberRows.map((row) {
      final userId = row['user_id'] as String;
      final profile = profilesById[userId];
      final rawName = (profile?['display_name'] as String?)?.trim();
      return GroupMember(
        userId: userId,
        displayName:
            (rawName != null && rawName.isNotEmpty) ? rawName : 'Familiar',
        avatarUrl: profile?['avatar_url'] as String?,
        role: GroupRole.fromString((row['role'] as String?) ?? 'member'),
        joinedAt: DateTime.parse(row['joined_at'] as String),
      );
    }).toList();
  }

  Future<void> removeMember({
    required String groupId,
    required String userId,
  }) async {
    await SupabaseService.client
        .from('group_members')
        .delete()
        .eq('group_id', groupId)
        .eq('user_id', userId);
  }

  Future<void> renameGroup({
    required String groupId,
    required String name,
  }) async {
    await SupabaseService.client
        .from('family_groups')
        .update({'name': name.trim()})
        .eq('id', groupId);
  }

  Future<void> transferAdminRole({
    required String groupId,
    required String newAdminUserId,
  }) async {
    await SupabaseService.client.rpc(
      'transfer_group_admin',
      params: {
        'target_group_id': groupId,
        'new_admin_user_id': newAdminUserId,
      },
    );
  }

  Future<GroupInvite> createQrInvite({
    required String groupId,
    required String groupName,
    int ttlMinutes = 30,
    int maxUses = 1,
  }) async {
    final rows = await SupabaseService.client.rpc(
      'create_group_invite',
      params: {
        'target_group_id': groupId,
        'ttl_minutes': ttlMinutes,
        'invite_max_uses': maxUses,
      },
    );
    final first = (rows as List<dynamic>).first as Map<String, dynamic>;
    return GroupInvite(
      token: first['token'] as String,
      groupId: groupId,
      groupName: groupName,
      expiresAt: DateTime.parse(first['expires_at'] as String),
    );
  }

  Future<String> redeemQrInvite(String rawToken) async {
    final res = await SupabaseService.client.rpc(
      'redeem_group_invite',
      params: {'raw_token': rawToken},
    );
    return res as String;
  }
}

