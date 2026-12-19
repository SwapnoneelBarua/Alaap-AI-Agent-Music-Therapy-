import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../services/face_sensor_service.dart';
import '../services/motion_sensor_service.dart';
import '../app_scope.dart';
import '../services/sensor_coordinator.dart';
import '../services/wearable_data_source.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/mood_picker.dart';
import '../widgets/shift_summary.dart';

class SensorsScreen extends StatefulWidget {
  const SensorsScreen({super.key});

  @override
  State<SensorsScreen> createState() => _SensorsScreenState();
}

class _SensorsScreenState extends State<SensorsScreen> {
  String _percent(double value) => '${(value.clamp(0.0, 1.0) * 100).round()}%';

  Color _statusColor(BuildContext context, SensorStatus status) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return switch (status) {
      SensorStatus.active => dark ? AlaapColors.darkTeal : AlaapColors.lightTeal,
      SensorStatus.simulated || SensorStatus.permissionNeeded =>
        dark ? AlaapColors.darkAmber : AlaapColors.lightAmber,
      SensorStatus.off || SensorStatus.unavailable => theme.colorScheme.onSurfaceVariant,
    };
  }

  @override
  Widget build(BuildContext context) {
    final controller = AlaapScope.of(context);
    final theme = Theme.of(context);
    final sensors = controller.sensors;
    final settings = controller.settings;
    final shift = controller.shift;
    final completedHistory = controller.history
        .where((item) => item.baseline != null && item.after != null)
        .toList();

    final faceState = faceStatus(sensors.faceReading);
    final motionState = motionStatus(sensors.motionReading);
    final watchState = watchStatus(sensors.watchReading, consented: settings.watchConsent);
    final ambientStatus = !settings.ambientLightConsent
        ? SensorStatus.off
        : (sensors.ambientAvailable ? SensorStatus.active : SensorStatus.unavailable);
    final watchReading = sensors.watchReading;
    final watchIsSimulated =
        settings.watchConsent &&
        (watchReading?.simulated == true || watchReading?.status == WearableStatus.simulated);

    return SafeArea(
      bottom: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Sensors & insights', style: theme.textTheme.titleLarge),
                      const SizedBox(height: 1),
                      Text(
                        'Optional, on-device wellness estimates',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh readings',
                  onPressed: () async {
                    await sensors.refreshWatch(phase: controller.phase.name == 'inSession' ? 'during' : 'pre');
                  },
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const SectionTitle('Before and after'),
            if (shift != null && shift.available)
              ShiftSummaryCard(shift: shift, title: 'This session')
            else if (completedHistory.isNotEmpty)
              AlaapCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${completedHistory.first.baseline!.emotion} to '
                            '${completedHistory.first.after!.emotion}',
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                        const StatusPill(label: 'Wellness estimate', color: AlaapColors.lightAmber),
                      ],
                    ),
                    const SizedBox(height: 14),
                    MoodCompareBars(
                      before: completedHistory.first.baseline!,
                      after: completedHistory.first.after!,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Pleasantness ${_signed(completedHistory.first.valenceDelta ?? 0)} · '
                      'Energy ${_signed(completedHistory.first.arousalDelta ?? 0)} '
                      'in your most recent completed session.',
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Non-clinical wellness reflection. Not a diagnosis or treatment.',
                      style: theme.textTheme.bodySmall?.copyWith(fontSize: 10.5, fontStyle: FontStyle.italic),
                    ),
                  ],
                ),
              )
            else
              AlaapCard(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.insights_rounded, color: theme.colorScheme.primary, size: 22),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Your shift chart will appear here', style: theme.textTheme.titleSmall),
                          const SizedBox(height: 4),
                          Text(
                            'Run a session with a before and after check-in, or switch on the simulated '
                            'watch below to preview the chart on an emulator.',
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 22),
            const SectionTitle('Opt-in sensors'),
            Text(
              'Each sensor is off until you allow it. Raw streams never leave your phone; only rounded '
              'numeric summaries can be shared with your local server while a sensor is enabled.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),

            // ---------------------------------------------- face expression
            _SensorCard(
              icon: Icons.face_retouching_natural_rounded,
              title: 'Face expression',
              subtitle: 'Front camera · on-device smile, eye openness, head steadiness',
              status: faceState,
              statusColor: _statusColor(context, faceState),
              consented: settings.faceConsent,
              onConsentChanged: controller.setFaceConsent,
              note: 'Runs only while this tab is open, about 1 frame per second. Frames are analyzed '
                  'on-device and discarded immediately.',
              child: sensors.faceReading.status == FaceStatus.active
                  ? _MetricGrid(
                      metrics: [
                        ('Smile estimate', _percent(sensors.faceReading.smileProbability)),
                        ('Eye openness', _percent(sensors.faceReading.eyeOpenness)),
                        ('Head steadiness', _percent(sensors.faceReading.headStability)),
                      ],
                    )
                  : null,
              message: sensors.faceReading.message,
            ),
            const SizedBox(height: 12),

            // ---------------------------------------------- motion & stillness
            _SensorCard(
              icon: Icons.directions_walk_rounded,
              title: 'Motion & stillness',
              subtitle: 'Accelerometer + gyroscope · restlessness vs calm movement',
              status: motionState,
              statusColor: _statusColor(context, motionState),
              consented: settings.motionConsent,
              onConsentChanged: controller.setMotionConsent,
              note: 'Low-rate sampling. Raw motion values stay in memory; only summary scores are kept.',
              child: sensors.motionReading.status == MotionStatus.active
                  ? _MetricGrid(
                      metrics: [
                        ('Calm index', _percent(sensors.motionReading.calmIndex)),
                        ('Restlessness', _percent(sensors.motionReading.restlessness)),
                        ('Movement', _percent(sensors.motionReading.motionIndex)),
                      ],
                    )
                  : null,
              message: sensors.motionReading.message,
            ),
            const SizedBox(height: 12),

            // ---------------------------------------------- ambient light
            _SensorCard(
              icon: Icons.light_mode_outlined,
              title: 'Ambient light',
              subtitle: 'Optional room brightness cue',
              status: ambientStatus,
              statusColor: _statusColor(context, ambientStatus),
              consented: settings.ambientLightConsent,
              onConsentChanged: controller.setAmbientConsent,
              note: 'Reads the device light sensor when present. Emulators usually have none.',
              child: settings.ambientLightConsent && sensors.ambientAvailable
                  ? _MetricGrid(
                      metrics: [
                        (
                          'Room light',
                          sensors.ambientLight == null ? '—' : '${sensors.ambientLight!.round()} lux',
                        ),
                        ('Cue', _lightCue(sensors.ambientLight)),
                      ],
                    )
                  : null,
              message: settings.ambientLightConsent && !sensors.ambientAvailable
                  ? 'No ambient light sensor found on this device.'
                  : '',
            ),
            const SizedBox(height: 12),

            // ---------------------------------------------- watch / health connect
            _SensorCard(
              icon: Icons.watch_outlined,
              title: 'Smartwatch / Health Connect',
              subtitle: 'Heart rate, HRV, resting HR, sleep',
              status: watchState,
              statusColor: _statusColor(context, watchState),
              consented: settings.watchConsent,
              onConsentChanged: controller.setWatchConsent,
              badges: watchIsSimulated ? const [SimulatedBadge()] : null,
              note: settings.useMockWatch
                  ? 'Using the simulated watch stream so you can test on an emulator. Real Health Connect '
                        'data works on a physical phone when simulated mode is turned off.'
                  : 'Reading from Android Health Connect (Wear OS, Samsung Health, Fitbit, Garmin). Falls back '
                        'to simulated data when unavailable or empty.',
              child: settings.watchConsent && watchReading != null && watchReading.status != WearableStatus.unavailable
                  ? _MetricGrid(
                      metrics: [
                        ('Heart rate', '${watchReading.heartRate.toStringAsFixed(0)} bpm'),
                        ('HRV', '${watchReading.hrv.toStringAsFixed(0)} ms'),
                        ('Resting HR', '${watchReading.restingHr.toStringAsFixed(0)} bpm'),
                        ('Sleep', '${watchReading.sleepHours.toStringAsFixed(1)} h'),
                      ],
                    )
                  : null,
              message: settings.watchConsent ? (watchReading?.message ?? '') : '',
              footer: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Divider(),
                  const SizedBox(height: 6),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text('Demo / Simulated watch data'),
                    subtitle: const Text(
                      'Turn off to try real Android Health Connect on a physical phone.',
                      style: TextStyle(fontSize: 11.5),
                    ),
                    value: settings.useMockWatch,
                    onChanged: controller.setUseMockWatch,
                  ),
                  if (!settings.useMockWatch) ...[
                    const SizedBox(height: 4),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final granted = await controller.requestHealthConnectAccess();
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              granted
                                  ? 'Health Connect access granted. Reading watch data…'
                                  : 'Health Connect is unavailable or permission was not granted. Using simulated data.',
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.health_and_safety_outlined, size: 18),
                      label: const Text('Connect Health Connect'),
                    ),
                  ],
                  if (kDebugMode && settings.useMockWatch) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Icon(Icons.bug_report_outlined, size: 15, color: theme.colorScheme.onSurfaceVariant),
                        const SizedBox(width: 6),
                        Text(
                          'Debug: simulate watch state',
                          style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 7,
                      runSpacing: 7,
                      children: [
                        for (final option in const [
                          ('stressed', 'Stressed baseline'),
                          ('calm', 'Calm baseline'),
                          ('disconnected', 'Disconnected'),
                        ])
                          ChoiceChip(
                            label: Text(option.$2),
                            selected: settings.debugWatchMode == option.$1,
                            onSelected: (_) => controller.setDebugWatchMode(option.$1),
                            visualDensity: VisualDensity.compact,
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _SimulatedPreview(mode: settings.debugWatchMode),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 18),
            const WellnessDisclaimer(),
          ],
        ),
      ),
    );
  }
}

String _signed(int value) => value > 0 ? '+$value' : '$value';

String _lightCue(double? lux) {
  if (lux == null) return 'Waiting…';
  if (lux < 50) return 'Dim room';
  if (lux < 300) return 'Soft indoor light';
  return 'Bright room';
}

class _SensorCard extends StatelessWidget {
  const _SensorCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.status,
    required this.statusColor,
    required this.consented,
    required this.onConsentChanged,
    required this.note,
    this.child,
    this.message = '',
    this.badges,
    this.footer,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final SensorStatus status;
  final Color statusColor;
  final bool consented;
  final ValueChanged<bool> onConsentChanged;
  final String note;
  final Widget? child;
  final String message;
  final List<Widget>? badges;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlaapCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 10, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, size: 20, color: theme.colorScheme.primary),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            style: theme.textTheme.titleSmall?.copyWith(fontSize: 14.5),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(subtitle, style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5)),
                  ],
                ),
              ),
              Switch.adaptive(value: consented, onChanged: onConsentChanged),
            ],
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Wrap(
              spacing: 7,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                StatusPill(
                  label: sensorStatusLabel(status),
                  color: statusColor,
                  icon: status == SensorStatus.active
                      ? Icons.check_circle_outline_rounded
                      : (status == SensorStatus.simulated
                          ? Icons.science_outlined
                          : (status == SensorStatus.permissionNeeded
                              ? Icons.lock_outline_rounded
                              : (status == SensorStatus.off
                                  ? Icons.power_settings_new_rounded
                                  : Icons.error_outline_rounded))),
                ),
                ...?badges,
              ],
            ),
          ),
          if (child != null) ...[const SizedBox(height: 12), child!],
          if (message.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(message, style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5)),
          ],
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Text(
              note,
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 11, height: 1.4),
            ),
          ),
          if (footer != null) Padding(padding: const EdgeInsets.only(right: 6, top: 8), child: footer!),
        ],
      ),
    );
  }
}

class _MetricGrid extends StatelessWidget {
  const _MetricGrid({required this.metrics});

  final List<(String, String)> metrics;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final metric in metrics)
          Container(
            constraints: const BoxConstraints(minWidth: 96),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainer,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(metric.$1, style: theme.textTheme.bodySmall?.copyWith(fontSize: 10.5)),
                const SizedBox(height: 2),
                Text(
                  metric.$2,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontSize: 14,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Debug-only visual preview of the simulated watch stream across phases.
class _SimulatedPreview extends StatelessWidget {
  const _SimulatedPreview({required this.mode});

  final String mode;

  Future<List<double>> _load() async {
    if (mode == 'disconnected') return const [];
    final source = MockWatchDataSource(baselineMode: mode);
    final points = <double>[];
    for (final phase in const ['pre', 'during', 'post']) {
      final reading = await source.read(phase: phase);
      if (reading != null && reading.status != WearableStatus.unavailable) {
        points.add(reading.calmIndex);
      }
    }
    return points;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Simulated preview · calm trend (pre → during → post)',
            style: theme.textTheme.bodySmall?.copyWith(fontSize: 11, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          FutureBuilder<List<double>>(
            key: ValueKey(mode),
            future: _load(),
            builder: (context, snapshot) {
              if (mode == 'disconnected') {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    'Disconnected — no readings will be recorded for this simulated state.',
                    style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
                  ),
                );
              }
              final points = snapshot.data ?? const <double>[];
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  MiniTrendChart(
                    points: points,
                    color: theme.colorScheme.primary,
                    height: 64,
                    simulated: true,
                  ),
                  if (points.length == 3)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          for (final entry in [
                            ('Pre', points[0]),
                            ('During', points[1]),
                            ('Post', points[2]),
                          ])
                            Text(
                              '${entry.$1} ${(entry.$2 * 100).round()}%',
                              style: theme.textTheme.bodySmall?.copyWith(fontSize: 10.5),
                            ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
