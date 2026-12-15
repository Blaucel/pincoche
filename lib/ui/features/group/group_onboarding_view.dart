import 'package:material_ui/material_ui.dart';

import '../../core/widgets/vehicle_style_picker.dart';
import 'group_view_model.dart';
import 'qr_scanner_view.dart';

/// Pantalla inicial cuando el usuario aún no pertenece a ningún grupo familiar.
class GroupOnboardingView extends StatefulWidget {
  const GroupOnboardingView({
    super.key,
    required this.viewModel,
    required this.onSignOut,
  });

  final GroupViewModel viewModel;
  final VoidCallback onSignOut;

  @override
  State<GroupOnboardingView> createState() => _GroupOnboardingViewState();
}

class _GroupOnboardingViewState extends State<GroupOnboardingView> {
  final _groupController = TextEditingController(text: 'Familia');
  final _vehicleController = TextEditingController(text: 'Coche principal');
  String _selectedColor = '#0D9488';
  String _selectedIconKey = 'car';

  @override
  void dispose() {
    _groupController.dispose();
    _vehicleController.dispose();
    super.dispose();
  }

  Future<void> _createGroup() async {
    final groupName = _groupController.text.trim();
    final vehicleName = _vehicleController.text.trim();
    if (groupName.isEmpty || vehicleName.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Introduce el nombre del grupo y del vehículo.'),
        ),
      );
      return;
    }

    await widget.viewModel.createGroupWithVehicle(
      groupName: groupName,
      vehicleName: vehicleName,
      colorHex: _selectedColor,
      iconKey: _selectedIconKey,
    );
  }

  Future<void> _scanQrToJoin() async {
    final raw = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(builder: (_) => const QrScannerView()),
    );
    if (raw == null || !mounted) return;
    await widget.viewModel.redeemQrPayload(raw);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Configurar grupo familiar'),
        actions: [
          IconButton(
            onPressed: widget.onSignOut,
            icon: const Icon(Icons.logout_rounded),
            tooltip: 'Cerrar sesión',
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: widget.viewModel,
        builder: (context, _) {
          return SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.viewModel.errorMessage != null) ...[
                  Card(
                    color: theme.colorScheme.errorContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        widget.viewModel.errorMessage!,
                        style: TextStyle(
                          color: theme.colorScheme.onErrorContainer,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '¿Ya tienes un grupo en familia?',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Pide a un familiar que abra Ajustes > Invitar por QR y escanéalo para acceder al instante.',
                        ),
                        const SizedBox(height: 16),
                        OutlinedButton.icon(
                          onPressed: widget.viewModel.isLoading
                              ? null
                              : _scanQrToJoin,
                          icon: const Icon(Icons.qr_code_scanner_rounded),
                          label: const Text('Escanear QR para unirme'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'O crea un nuevo grupo familiar',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: _groupController,
                          maxLength: 80,
                          decoration: const InputDecoration(
                            labelText: 'Nombre del grupo',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _vehicleController,
                          maxLength: 60,
                          decoration: const InputDecoration(
                            labelText: 'Primer vehículo (ej. Golf gris)',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 12),
                        VehicleStylePicker(
                          selectedColorHex: _selectedColor,
                          selectedIconKey: _selectedIconKey,
                          onColorChanged: (hex) =>
                              setState(() => _selectedColor = hex),
                          onIconChanged: (key) =>
                              setState(() => _selectedIconKey = key),
                        ),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: widget.viewModel.isLoading
                              ? null
                              : _createGroup,
                          icon: const Icon(Icons.group_add_rounded),
                          label: const Text('Crear grupo y empezar'),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
