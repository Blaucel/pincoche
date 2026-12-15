import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../../../domain/models/parking_location.dart';
import '../../../domain/models/vehicle.dart';

/// Hoja inferior con el historial de los últimos 5 aparcamientos y logs de calibración.
class HistoryBottomSheet extends StatelessWidget {
  const HistoryBottomSheet({
    super.key,
    required this.vehicle,
    required this.history,
    required this.debugLogs,
    required this.onFocusLocation,
    required this.onClearLogs,
  });

  final Vehicle vehicle;
  final List<ParkingLocation> history;
  final List<String> debugLogs;
  final void Function(ParkingLocation location) onFocusLocation;
  final VoidCallback onClearLogs;

  @override
  Widget build(BuildContext context) {
    final df = DateFormat('dd/MM HH:mm');
    return DefaultTabController(
      length: 2,
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.58,
        child: Column(
          children: [
            const SizedBox(height: 8),
            Text(
              'Últimos 5 aparcamientos · ${vehicle.name}',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const TabBar(
              tabs: [
                Tab(text: 'Estacionamientos'),
                Tab(text: 'Registro detección'),
              ],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  if (history.isEmpty)
                    const Center(
                      child: Text('Aún no hay estacionamientos registrados.'),
                    )
                  else
                    ListView.separated(
                      padding: const EdgeInsets.all(12),
                      itemCount: history.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final item = history[index];
                        final isLatest = index == 0;
                        return ListTile(
                          leading: CircleAvatar(
                            backgroundColor: isLatest
                                ? Theme.of(context).colorScheme.primary
                                : Theme.of(context)
                                    .colorScheme
                                    .surfaceContainerHighest,
                            child: Text(
                              '${index + 1}',
                              style: TextStyle(
                                color: isLatest
                                    ? Colors.white
                                    : Theme.of(context).colorScheme.onSurface,
                              ),
                            ),
                          ),
                          title: Text(
                            isLatest
                                ? 'Aparcamiento actual (${item.source.value})'
                                : 'Anterior #${index + 1} (${item.source.value})',
                          ),
                          subtitle: Text(
                            '${df.format(item.parkedAt.toLocal())} · '
                            '${item.latitude.toStringAsFixed(5)}, ${item.longitude.toStringAsFixed(5)}'
                            '${item.accuracyM != null ? ' (±${item.accuracyM!.round()} m)' : ''}',
                          ),
                          trailing: const Icon(Icons.my_location_rounded),
                          onTap: () {
                            Navigator.of(context).pop();
                            onFocusLocation(item);
                          },
                        );
                      },
                    ),
                  Column(
                    children: [
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: onClearLogs,
                          child: const Text('Limpiar logs'),
                        ),
                      ),
                      Expanded(
                        child: debugLogs.isEmpty
                            ? const Center(child: Text('Sin eventos recientes.'))
                            : ListView.builder(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                ),
                                itemCount: debugLogs.length,
                                itemBuilder: (context, i) => Padding(
                                  padding: const EdgeInsets.only(bottom: 6),
                                  child: Text(
                                    debugLogs[i],
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(fontFamily: 'monospace'),
                                  ),
                                ),
                              ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
