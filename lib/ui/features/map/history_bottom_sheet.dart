import 'dart:async';

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../data/repositories/debug_log_repository.dart';
import '../../../data/services/tracking_storage_service.dart';
import '../../../domain/models/parking_location.dart';
import '../../../domain/models/vehicle.dart';

/// Hoja inferior con el historial de los últimos 5 aparcamientos y logs alfa.
class HistoryBottomSheet extends StatefulWidget {
  const HistoryBottomSheet({
    super.key,
    required this.vehicle,
    required this.history,
    required this.debugLogs,
    this.remoteDeviceLogs = const [],
    this.isSyncingLogs = false,
    this.onSyncLogs,
    this.onExportLogs,
    required this.onFocusLocation,
    required this.onClearLogs,
  });

  final Vehicle vehicle;
  final List<ParkingLocation> history;
  final List<String> debugLogs;
  final List<DeviceDebugLogRecord> remoteDeviceLogs;
  final bool isSyncingLogs;
  final VoidCallback? onSyncLogs;
  final Future<void> Function(String text, String deviceSlug)? onExportLogs;
  final void Function(ParkingLocation location) onFocusLocation;
  final VoidCallback onClearLogs;

  @override
  State<HistoryBottomSheet> createState() => _HistoryBottomSheetState();
}

class _HistoryBottomSheetState extends State<HistoryBottomSheet> {
  String _selectedSourceKey = 'local';

  ({String label, List<String> lines, DateTime? updatedAt}) _resolveLogSource() {
    if (_selectedSourceKey == 'local') {
      return (
        label: 'Este dispositivo',
        lines: widget.debugLogs,
        updatedAt: null,
      );
    }
    for (final rec in widget.remoteDeviceLogs) {
      if (rec.deviceLabel == _selectedSourceKey) {
        final rawLines = rec.logsText
            .split('\n')
            .where((l) => l.trim().isNotEmpty)
            .toList();
        return (
          label: rec.deviceLabel,
          lines: TrackingStorageService.compactConsecutiveSyncLogs(rawLines),
          updatedAt: rec.updatedAt,
        );
      }
    }
    return (
      label: 'Este dispositivo',
      lines: widget.debugLogs,
      updatedAt: null,
    );
  }

  Future<void> _copyLogs(List<String> lines) async {
    if (lines.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: lines.join('\n')));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Registro copiado al portapapeles.')),
    );
  }

  Future<void> _exportLogs(String sourceLabel, List<String> lines) async {
    if (lines.isEmpty || widget.onExportLogs == null) return;
    final slug = sourceLabel
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-|-$'), '');
    await widget.onExportLogs!(
      lines.join('\n'),
      slug.isEmpty ? 'dispositivo' : slug,
    );
  }

  @override
  Widget build(BuildContext context) {
    final df = DateFormat('dd/MM HH:mm');
    final activeSource = _resolveLogSource();
    final theme = Theme.of(context);

    return DefaultTabController(
      length: 2,
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.64,
        child: Column(
          children: [
            const SizedBox(height: 8),
            Text(
              'Últimos 5 aparcamientos · ${widget.vehicle.name}',
              style: theme.textTheme.titleMedium?.copyWith(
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
                  if (widget.history.isEmpty)
                    const Center(
                      child: Text('Aún no hay estacionamientos registrados.'),
                    )
                  else
                    ListView.separated(
                      padding: const EdgeInsets.all(12),
                      itemCount: widget.history.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final item = widget.history[index];
                        final isLatest = index == 0;
                        return ListTile(
                          leading: CircleAvatar(
                            backgroundColor: isLatest
                                ? theme.colorScheme.primary
                                : theme.colorScheme.surfaceContainerHighest,
                            child: Text(
                              '${index + 1}',
                              style: TextStyle(
                                color: isLatest
                                    ? Colors.white
                                    : theme.colorScheme.onSurface,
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
                            widget.onFocusLocation(item);
                          },
                        );
                      },
                    ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.remoteDeviceLogs.isNotEmpty)
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 2),
                          child: Row(
                            children: [
                              ChoiceChip(
                                label: const Text('Este dispositivo'),
                                selected: _selectedSourceKey == 'local',
                                onSelected: (_) => setState(
                                  () => _selectedSourceKey = 'local',
                                ),
                              ),
                              for (final rec in widget.remoteDeviceLogs) ...[
                                const SizedBox(width: 8),
                                ChoiceChip(
                                  label: Text(
                                    '${rec.deviceLabel} (${df.format(rec.updatedAt.toLocal())})',
                                  ),
                                  selected:
                                      _selectedSourceKey == rec.deviceLabel,
                                  onSelected: (_) => setState(
                                    () => _selectedSourceKey = rec.deviceLabel,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        child: Wrap(
                          alignment: WrapAlignment.end,
                          spacing: 4,
                          children: [
                            if (widget.onSyncLogs != null)
                              TextButton.icon(
                                onPressed: widget.isSyncingLogs
                                    ? null
                                    : widget.onSyncLogs,
                                icon: widget.isSyncingLogs
                                    ? const SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(Icons.sync_rounded, size: 18),
                                label: const Text('Sincronizar'),
                              ),
                            TextButton.icon(
                              onPressed: activeSource.lines.isEmpty
                                  ? null
                                  : () => unawaited(
                                      _copyLogs(activeSource.lines),
                                    ),
                              icon: const Icon(Icons.copy_rounded, size: 18),
                              label: const Text('Copiar'),
                            ),
                            if (widget.onExportLogs != null)
                              TextButton.icon(
                                onPressed: activeSource.lines.isEmpty
                                    ? null
                                    : () => unawaited(
                                        _exportLogs(
                                          activeSource.label,
                                          activeSource.lines,
                                        ),
                                      ),
                                icon: const Icon(
                                  Icons.download_rounded,
                                  size: 18,
                                ),
                                label: const Text('Exportar .txt'),
                              ),
                            TextButton(
                              onPressed: widget.onClearLogs,
                              child: const Text('Limpiar'),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: activeSource.lines.isEmpty
                            ? const Center(child: Text('Sin eventos recientes.'))
                            : ListView.builder(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                ),
                                itemCount: activeSource.lines.length,
                                itemBuilder: (context, i) => Padding(
                                  padding: const EdgeInsets.only(bottom: 6),
                                  child: SelectableText(
                                    activeSource.lines[i],
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      fontFamily: 'monospace',
                                    ),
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
