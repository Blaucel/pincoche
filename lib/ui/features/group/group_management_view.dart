import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/utils/geo_utils.dart';
import '../../../data/services/device_bridge_service.dart';
import '../../../data/services/tracking_storage_service.dart';
import '../../../domain/models/family_group.dart';
import '../../../domain/models/parking_detection.dart';
import '../../../domain/models/vehicle.dart';
import '../../core/widgets/vehicle_icon_widget.dart';
import '../../core/widgets/vehicle_style_picker.dart';
import 'group_view_model.dart';
import 'qr_scanner_view.dart';

/// Gestión del grupo familiar: vehículos, Bluetooth opcional, QR y miembros.
class GroupManagementView extends StatelessWidget {
  const GroupManagementView({
    super.key,
    required this.viewModel,
    required this.currentUserId,
    required this.onSignOut,
    this.storage,
    this.deviceBridge,
    this.onBluetoothBindingsChanged,
  });

  final GroupViewModel viewModel;
  final String currentUserId;
  final VoidCallback onSignOut;
  final TrackingStorageService? storage;
  final DeviceBridgeService? deviceBridge;
  final VoidCallback? onBluetoothBindingsChanged;

  Future<void> _showAddVehicleDialog(
    BuildContext context,
    String groupId,
  ) async {
    final result =
        await showDialog<({String name, String colorHex, String iconKey})>(
      context: context,
      builder: (_) => const _VehicleFormDialog(),
    );

    if (result != null) {
      await viewModel.addVehicle(
        groupId: groupId,
        name: result.name,
        colorHex: result.colorHex,
        iconKey: result.iconKey,
      );
    }
  }

  Future<void> _showEditVehicleDialog(
    BuildContext context,
    Vehicle vehicle,
  ) async {
    final result =
        await showDialog<({String name, String colorHex, String iconKey})>(
      context: context,
      builder: (_) => _VehicleFormDialog(initialVehicle: vehicle),
    );

    if (result != null) {
      await viewModel.updateVehicle(
        vehicleId: vehicle.id,
        name: result.name,
        colorHex: result.colorHex,
        iconKey: result.iconKey,
      );
    }
  }

  Future<void> _confirmDeleteVehicle(
    BuildContext context,
    Vehicle vehicle,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Eliminar vehículo'),
        content: Text(
          '¿Seguro que quieres eliminar «${vehicle.name}»? Se perderá también su historial de aparcamientos.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await viewModel.deleteVehicle(vehicle.id);
      await storage?.saveBluetoothBinding(vehicle.id, null);
      onBluetoothBindingsChanged?.call();
    }
  }

  Future<void> _showRenameGroupDialog(
    BuildContext context,
    FamilyGroup group,
  ) async {
    final newName = await showDialog<String>(
      context: context,
      builder: (_) => _RenameGroupDialog(initialName: group.name),
    );
    if (newName != null && newName.isNotEmpty && newName != group.name) {
      await viewModel.renameActiveGroup(newName);
    }
  }

  Future<void> _confirmTransferAdmin(
    BuildContext context,
    GroupMember member,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Transferir administración'),
        content: Text(
          '¿Seguro que quieres hacer administrador a «${member.displayName}»? Pasarás a ser miembro normal de este grupo.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Transferir'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await viewModel.transferAdminTo(member.userId);
    }
  }

  Future<void> _confirmRemoveMember(
    BuildContext context,
    GroupMember member,
    bool isSelf,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(isSelf ? 'Salir del grupo' : 'Quitar miembro'),
        content: Text(
          isSelf
              ? '¿Seguro que quieres abandonar este grupo familiar?'
              : '¿Seguro que quieres quitar a «${member.displayName}» del grupo?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(isSelf ? 'Salir' : 'Quitar'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await viewModel.removeMember(member.userId);
    }
  }

  Future<void> _scanAnotherGroup(BuildContext context) async {
    final raw = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(builder: (_) => const QrScannerView()),
    );
    if (raw != null) {
      await viewModel.redeemQrPayload(raw);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Grupo familiar y coches'),
        actions: [
          IconButton(
            onPressed: () => _scanAnotherGroup(context),
            icon: const Icon(Icons.qr_code_scanner_rounded),
            tooltip: 'Unirse a otro grupo por QR',
          ),
          IconButton(
            onPressed: onSignOut,
            icon: const Icon(Icons.logout_rounded),
            tooltip: 'Cerrar sesión',
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: viewModel,
        builder: (context, _) {
          final activeGroup = viewModel.activeGroup;
          if (activeGroup == null) {
            return const Center(child: Text('Sin grupo activo'));
          }

          final groupVehicles = viewModel.vehicles
              .where((v) => v.groupId == activeGroup.id)
              .toList();

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (viewModel.errorMessage != null) ...[
                Card(
                  color: theme.colorScheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      viewModel.errorMessage!,
                      style: TextStyle(
                        color: theme.colorScheme.onErrorContainer,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (viewModel.groups.length > 1) ...[
                DropdownButtonFormField(
                  initialValue: activeGroup,
                  decoration: const InputDecoration(
                    labelText: 'Grupo activo',
                    border: OutlineInputBorder(),
                  ),
                  items: viewModel.groups
                      .map((g) => DropdownMenuItem(value: g, child: Text(g.name)))
                      .toList(),
                  onChanged: (g) {
                    if (g != null) viewModel.selectGroup(g);
                  },
                ),
                const SizedBox(height: 12),
              ],
              Card(
                child: ListTile(
                  leading: const Icon(Icons.home_work_outlined),
                  title: Text(
                    activeGroup.name,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  subtitle: Text(
                    activeGroup.isAdmin ? 'Eres administrador' : 'Miembro',
                  ),
                  trailing: activeGroup.isAdmin
                      ? IconButton(
                          icon: const Icon(Icons.edit_outlined),
                          tooltip: 'Renombrar grupo',
                          onPressed: () => unawaited(
                            _showRenameGroupDialog(context, activeGroup),
                          ),
                        )
                      : null,
                ),
              ),
              const SizedBox(height: 16),
              _GroupVehiclesCard(
                activeGroup: activeGroup,
                vehicles: groupVehicles,
                storage: storage,
                deviceBridge: deviceBridge,
                onAddVehicle: () =>
                    _showAddVehicleDialog(context, activeGroup.id),
                onEditVehicle: (v) => _showEditVehicleDialog(context, v),
                onDeleteVehicle: (v) => _confirmDeleteVehicle(context, v),
                onBluetoothBindingsChanged: onBluetoothBindingsChanged,
              ),
              const SizedBox(height: 16),
              if (activeGroup.isAdmin)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Invitar familiar por QR',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'El código caduca automáticamente en 30 minutos y es de un solo uso.',
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: () => viewModel.generateQrInvite(),
                          icon: const Icon(Icons.qr_code_2_rounded),
                          label: const Text('Generar QR de invitación'),
                        ),
                        if (viewModel.latestInvite != null) ...[
                          const SizedBox(height: 16),
                          Center(
                            child: Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: QrImageView(
                                data: viewModel.latestInvite!.toQrPayload(),
                                size: 200,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Válido hasta ${TimeOfDay.fromDateTime(viewModel.latestInvite!.expiresAt.toLocal()).format(context)}',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Miembros (${viewModel.members.length})',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 8),
                      for (final m in viewModel.members)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: _MemberAvatar(member: m),
                          title: Text(m.displayName),
                          subtitle: Text(
                            m.role.value == 'admin' ? 'Administrador' : 'Miembro',
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (activeGroup.isAdmin &&
                                  m.userId != currentUserId &&
                                  m.role.value != 'admin')
                                IconButton(
                                  icon: const Icon(
                                    Icons.admin_panel_settings_outlined,
                                  ),
                                  tooltip: 'Transferir administración',
                                  onPressed: () => unawaited(
                                    _confirmTransferAdmin(context, m),
                                  ),
                                ),
                              if ((activeGroup.isAdmin &&
                                      m.userId != currentUserId) ||
                                  (!activeGroup.isAdmin &&
                                      m.userId == currentUserId))
                                IconButton(
                                  icon: const Icon(Icons.person_remove_rounded),
                                  tooltip: m.userId == currentUserId
                                      ? 'Salir del grupo'
                                      : 'Quitar miembro',
                                  onPressed: () => unawaited(
                                    _confirmRemoveMember(
                                      context,
                                      m,
                                      m.userId == currentUserId,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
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

class _RenameGroupDialog extends StatefulWidget {
  const _RenameGroupDialog({required this.initialName});

  final String initialName;

  @override
  State<_RenameGroupDialog> createState() => _RenameGroupDialogState();
}

class _RenameGroupDialogState extends State<_RenameGroupDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Renombrar grupo'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 80,
        textInputAction: TextInputAction.done,
        onSubmitted: (val) => Navigator.of(context).pop(val.trim()),
        decoration: const InputDecoration(
          labelText: 'Nombre del grupo familiar',
          border: OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}

class _VehicleFormDialog extends StatefulWidget {
  const _VehicleFormDialog({this.initialVehicle});

  final Vehicle? initialVehicle;

  @override
  State<_VehicleFormDialog> createState() => _VehicleFormDialogState();
}

class _VehicleFormDialogState extends State<_VehicleFormDialog> {
  late final TextEditingController _nameController;
  late String _selectedColor;
  late String _selectedIconKey;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialVehicle;
    _nameController = TextEditingController(text: initial?.name ?? '');
    _selectedColor = initial?.colorHex ?? '#2563EB';
    _selectedIconKey = initial == null
        ? 'car'
        : GeoUtils.resolveVehicleIconKey(initial.iconKey);
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _submit() {
    if (_submitting) return;
    final trimmed = _nameController.text.trim();
    if (trimmed.isEmpty) return;
    _submitting = true;
    Navigator.of(context).pop((
      name: trimmed,
      colorHex: _selectedColor,
      iconKey: _selectedIconKey,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.initialVehicle != null;
    return AlertDialog(
      title: Text(isEditing ? 'Editar vehículo' : 'Añadir vehículo'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _nameController,
              autofocus: true,
              maxLength: 60,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              decoration: const InputDecoration(
                labelText: 'Nombre o alias (ej. Moto, Polo rojo)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            VehicleStylePicker(
              selectedColorHex: _selectedColor,
              selectedIconKey: _selectedIconKey,
              onColorChanged: (hex) => setState(() => _selectedColor = hex),
              onIconChanged: (key) => setState(() => _selectedIconKey = key),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}

class _GroupVehiclesCard extends StatefulWidget {
  const _GroupVehiclesCard({
    required this.activeGroup,
    required this.vehicles,
    required this.storage,
    required this.deviceBridge,
    required this.onAddVehicle,
    required this.onEditVehicle,
    required this.onDeleteVehicle,
    required this.onBluetoothBindingsChanged,
  });

  final FamilyGroup activeGroup;
  final List<Vehicle> vehicles;
  final TrackingStorageService? storage;
  final DeviceBridgeService? deviceBridge;
  final VoidCallback onAddVehicle;
  final Future<void> Function(Vehicle vehicle) onEditVehicle;
  final Future<void> Function(Vehicle vehicle) onDeleteVehicle;
  final VoidCallback? onBluetoothBindingsChanged;

  @override
  State<_GroupVehiclesCard> createState() => _GroupVehiclesCardState();
}

class _GroupVehiclesCardState extends State<_GroupVehiclesCard> {
  Map<String, BluetoothCarBinding> _bindings = const {};

  bool get _supportsBluetoothPicker =>
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      widget.storage != null;

  @override
  void initState() {
    super.initState();
    unawaited(_loadBindings());
  }

  Future<void> _loadBindings() async {
    final storage = widget.storage;
    if (storage == null) return;
    final loaded = await storage.loadBluetoothBindings();
    if (mounted) {
      setState(() => _bindings = loaded);
    }
  }

  Future<void> _pickBluetoothForVehicle(Vehicle vehicle) async {
    final storage = widget.storage;
    if (storage == null) return;
    final bridge = widget.deviceBridge ?? DeviceBridgeService();

    final granted = await bridge.requestBluetoothConnectPermission();
    final devices = granted
        ? await bridge.getBondedBluetoothDevices()
        : const <BluetoothCarBinding>[];
    if (!mounted) return;

    final current = _bindings[vehicle.id];
    final selected = await showDialog<_BtDialogChoice>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Bluetooth de ${vehicle.name}'),
        content: SizedBox(
          width: double.maxFinite,
          child: !granted
              ? const Text(
                  'Concede el permiso de Bluetooth cercano para vincular el manos libres o radio del coche.',
                )
              : devices.isEmpty
              ? const Text(
                  'No hay dispositivos Bluetooth emparejados en este móvil. Emparéjalo primero en Ajustes de Android.',
                )
              : ListView(
                  shrinkWrap: true,
                  children: [
                    const Text(
                      'Al conectarse por Bluetooth identificaremos el coche sin dudas y confirmaremos el aparcamiento al apagar el motor.',
                      style: TextStyle(fontSize: 12),
                    ),
                    const SizedBox(height: 8),
                    for (final d in devices)
                      ListTile(
                        dense: true,
                        leading: Icon(
                          current?.address.toLowerCase() ==
                                  d.address.toLowerCase()
                              ? Icons.bluetooth_connected_rounded
                              : Icons.bluetooth_rounded,
                        ),
                        title: Text(d.name),
                        subtitle: Text(d.address),
                        onTap: () => Navigator.of(dialogContext).pop(
                          _BtDialogChoice(binding: d),
                        ),
                      ),
                  ],
                ),
        ),
        actions: [
          if (current != null)
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(
                const _BtDialogChoice(binding: null),
              ),
              child: const Text('Desvincular'),
            ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
    if (selected == null) return;

    await storage.saveBluetoothBinding(vehicle.id, selected.binding);
    await _loadBindings();
    widget.onBluetoothBindingsChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Vehículos (${widget.vehicles.length})',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                TextButton.icon(
                  onPressed: widget.onAddVehicle,
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Añadir'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (widget.vehicles.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'No hay vehículos en este grupo. Pulsa «Añadir» para crear uno.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            for (final v in widget.vehicles)
              Builder(
                builder: (context) {
                  final bg = GeoUtils.parseColorHex(v.colorHex);
                  final bt = _bindings[v.id];
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: VehicleAvatarBadge(
                      iconKey: v.iconKey,
                      carColor: bg,
                      size: 42,
                      showSelectionBorder: false,
                    ),
                    title: Text(v.name),
                    subtitle: bt != null
                        ? Text(
                            'Bluetooth: ${bt.name}',
                            style: TextStyle(color: theme.colorScheme.primary),
                          )
                        : null,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_supportsBluetoothPicker)
                          IconButton(
                            icon: Icon(
                              bt != null
                                  ? Icons.bluetooth_connected_rounded
                                  : Icons.bluetooth_rounded,
                              color: bt != null
                                  ? theme.colorScheme.primary
                                  : null,
                            ),
                            tooltip: 'Vincular Bluetooth del coche',
                            onPressed: () =>
                                unawaited(_pickBluetoothForVehicle(v)),
                          ),
                        IconButton(
                          icon: const Icon(Icons.edit_outlined),
                          tooltip: 'Editar vehículo',
                          onPressed: () => unawaited(widget.onEditVehicle(v)),
                        ),
                        if (widget.activeGroup.isAdmin)
                          IconButton(
                            icon: const Icon(Icons.delete_outline_rounded),
                            tooltip: 'Eliminar vehículo',
                            onPressed: () =>
                                unawaited(widget.onDeleteVehicle(v)),
                          ),
                      ],
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _BtDialogChoice {
  const _BtDialogChoice({required this.binding});
  final BluetoothCarBinding? binding;
}

class _MemberAvatar extends StatelessWidget {
  const _MemberAvatar({required this.member});

  final GroupMember member;

  @override
  Widget build(BuildContext context) {
    final initial = CircleAvatar(
      child: Text(
        member.displayName.isNotEmpty
            ? member.displayName[0].toUpperCase()
            : '?',
      ),
    );
    final url = member.avatarUrl?.trim();
    if (url == null || !url.startsWith('https://')) {
      return initial;
    }
    return ClipOval(
      child: Image.network(
        url,
        width: 40,
        height: 40,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => initial,
      ),
    );
  }
}
