import 'package:flutter/foundation.dart';

import '../../../core/utils/error_formatter.dart';
import '../../../data/repositories/group_repository.dart';
import '../../../domain/models/family_group.dart';
import '../../../domain/models/vehicle.dart';

/// ViewModel para gestionar grupos familiares, miembros, vehículos e invitaciones QR.
class GroupViewModel extends ChangeNotifier {
  GroupViewModel({required this._groupRepository});

  final GroupRepository _groupRepository;

  List<FamilyGroup> _groups = const [];
  List<FamilyGroup> get groups => _groups;

  FamilyGroup? _activeGroup;
  FamilyGroup? get activeGroup => _activeGroup;

  List<Vehicle> _vehicles = const [];
  List<Vehicle> get vehicles => _vehicles;

  List<GroupMember> _members = const [];
  List<GroupMember> get members => _members;

  GroupInvite? _latestInvite;
  GroupInvite? get latestInvite => _latestInvite;

  bool _isLoading = false;
  bool get isLoading => _isLoading;

  bool _hasLoadedOnce = false;
  bool get hasLoadedOnce => _hasLoadedOnce;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  Future<void> loadAll() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      _groups = await _groupRepository.fetchMyGroups();
      if (_groups.isEmpty) {
        _activeGroup = null;
        _vehicles = const [];
        _members = const [];
      } else {
        final currentId = _activeGroup?.id;
        _activeGroup = _groups.firstWhere(
          (g) => g.id == currentId,
          orElse: () => _groups.first,
        );
        final groupIds = _groups.map((g) => g.id).toList();
        _vehicles = await _groupRepository.fetchVehiclesForGroups(groupIds);
        _members = await _groupRepository.fetchGroupMembers(_activeGroup!.id);
      }
      _hasLoadedOnce = true;
    } catch (e) {
      _errorMessage = ErrorFormatter.friendlyMessage(
        e,
        fallback: 'Error cargando grupos y vehículos.',
      );
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  void clearSession() {
    _groups = const [];
    _activeGroup = null;
    _vehicles = const [];
    _members = const [];
    _latestInvite = null;
    _isLoading = false;
    _hasLoadedOnce = false;
    _errorMessage = null;
    notifyListeners();
  }

  Future<void> selectGroup(FamilyGroup group) async {
    _activeGroup = group;
    _latestInvite = null;
    notifyListeners();
    try {
      _members = await _groupRepository.fetchGroupMembers(group.id);
      notifyListeners();
    } catch (e) {
      _errorMessage = ErrorFormatter.friendlyMessage(
        e,
        fallback: 'No se pudieron cargar los miembros del grupo.',
      );
      notifyListeners();
    }
  }

  Future<bool> createGroupWithVehicle({
    required String groupName,
    required String vehicleName,
    required String colorHex,
    String iconKey = 'car',
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await _groupRepository.createGroupWithVehicle(
        groupName: groupName,
        vehicleName: vehicleName,
        colorHex: colorHex,
        iconKey: iconKey,
      );
      await loadAll();
      return true;
    } catch (e) {
      _errorMessage = ErrorFormatter.friendlyMessage(
        e,
        fallback: 'No se pudo crear el grupo familiar.',
      );
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> redeemQrPayload(String rawQr) async {
    final token = GroupInvite.parseTokenFromQr(rawQr);
    if (token == null) {
      _errorMessage = 'El código QR no corresponde a una invitación válida.';
      notifyListeners();
      return false;
    }

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await _groupRepository.redeemQrInvite(token);
      await loadAll();
      return true;
    } catch (e) {
      _errorMessage = ErrorFormatter.friendlyMessage(
        e,
        fallback: 'No se pudo canjear la invitación.',
      );
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<GroupInvite?> generateQrInvite({
    int ttlMinutes = 30,
    int maxUses = 1,
  }) async {
    final group = _activeGroup;
    if (group == null) return null;

    _errorMessage = null;
    try {
      _latestInvite = await _groupRepository.createQrInvite(
        groupId: group.id,
        groupName: group.name,
        ttlMinutes: ttlMinutes,
        maxUses: maxUses,
      );
      notifyListeners();
      return _latestInvite;
    } catch (e) {
      _errorMessage = ErrorFormatter.friendlyMessage(
        e,
        fallback: 'No se pudo generar la invitación QR.',
      );
      notifyListeners();
      return null;
    }
  }

  Future<bool> addVehicle({
    required String groupId,
    required String name,
    required String colorHex,
    String iconKey = 'car',
  }) async {
    _errorMessage = null;
    try {
      await _groupRepository.addVehicle(
        groupId: groupId,
        name: name,
        colorHex: colorHex,
        iconKey: iconKey,
      );
      await loadAll();
      return true;
    } catch (e) {
      _errorMessage = ErrorFormatter.friendlyMessage(
        e,
        fallback: 'No se pudo añadir el vehículo.',
      );
      notifyListeners();
      return false;
    }
  }

  Future<bool> updateVehicle({
    required String vehicleId,
    required String name,
    required String colorHex,
    required String iconKey,
  }) async {
    _errorMessage = null;
    try {
      await _groupRepository.updateVehicle(
        vehicleId: vehicleId,
        name: name,
        colorHex: colorHex,
        iconKey: iconKey,
      );
      await loadAll();
      return true;
    } catch (e) {
      _errorMessage = ErrorFormatter.friendlyMessage(
        e,
        fallback: 'No se pudo actualizar el vehículo.',
      );
      notifyListeners();
      return false;
    }
  }

  Future<void> deleteVehicle(String vehicleId) async {
    try {
      await _groupRepository.deleteVehicle(vehicleId);
      await loadAll();
    } catch (e) {
      _errorMessage = ErrorFormatter.friendlyMessage(
        e,
        fallback: 'No se pudo eliminar el vehículo.',
      );
      notifyListeners();
    }
  }

  Future<void> removeMember(String userId) async {
    final group = _activeGroup;
    if (group == null) return;
    try {
      await _groupRepository.removeMember(groupId: group.id, userId: userId);
      await loadAll();
    } catch (e) {
      _errorMessage = ErrorFormatter.friendlyMessage(
        e,
        fallback: 'No se pudo quitar al miembro.',
      );
      notifyListeners();
    }
  }

  Future<bool> renameActiveGroup(String newName) async {
    final group = _activeGroup;
    final trimmed = newName.trim();
    if (group == null || trimmed.isEmpty) return false;
    _errorMessage = null;
    try {
      await _groupRepository.renameGroup(groupId: group.id, name: trimmed);
      await loadAll();
      return true;
    } catch (e) {
      _errorMessage = ErrorFormatter.friendlyMessage(
        e,
        fallback: 'No se pudo renombrar el grupo.',
      );
      notifyListeners();
      return false;
    }
  }

  Future<bool> transferAdminTo(String newAdminUserId) async {
    final group = _activeGroup;
    if (group == null || !group.isAdmin) return false;
    _errorMessage = null;
    try {
      await _groupRepository.transferAdminRole(
        groupId: group.id,
        newAdminUserId: newAdminUserId,
      );
      await loadAll();
      return true;
    } catch (e) {
      _errorMessage = ErrorFormatter.friendlyMessage(
        e,
        fallback: 'No se pudo transferir el rol de administrador.',
      );
      notifyListeners();
      return false;
    }
  }
}
