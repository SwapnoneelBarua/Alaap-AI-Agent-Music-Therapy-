import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../theme.dart';
import 'common.dart';
import 'mood_picker.dart';

const _sensorLabels = <String, String>{
  'heart_rate': 'Heart rate',
  'hrv': 'HRV',
  'resting_hr': 'Resting heart rate',
  'sleep_hours': 'Sleep',
  'stress_index': 'Stress index',
  'calm_index': 'Calm index',
  'restlessness': 'Restlessness',
  'motion_index': 'Movement',
  'smile_probability': 'Smile estimate',
  'eye_openness': 'Eye openness',
  'head_stability': 'Head steadiness',
  'ambient_light_lux': 'Ambient light',
};

const _sensorUnits = <String, String>{
  'heart_rate': ' bpm',
  'hrv': ' ms',
  'resting_hr': ' bpm',
  'sleep_hours': ' h',
  'ambient_light_lux': ' lux',
};

String _plain(double value) {
  if (value == value.roundToDouble()) return value.toStringAsFixed(0);
  return value.toStringAsFixed(value.abs() >= 10 ? 1 : 2);
}

String _signed(double value) {
  final rounded = value.abs() < 0.005 ? 0.0 : value;
  final text = _plain(rounded.abs());
  if (rounded > 0) return '+$text';
  if (rounded < 0) return '-$text';
  return text;
}

/// Before/after comparison card with a simple bar chart and optional sensor trends.
class ShiftSummaryCard extends StatelessWidget {
  const ShiftSummaryCard({
    super.key,
    required this.shift,
    this.title = 'Before and after',
    this.showSensorTrends = true,
  });

  final ShiftResult shift;
  final String title;
  final bool showSensorTrends;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final before = shift.before;
    final after = shift.after;
    final selfReport = shift.selfReport;
    return AlaapCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(title, style: theme.textTheme.titleMedium)),
              const StatusPill(
                label: 'Wellness estimate',
                color: AlaapColors.lightAmber,
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (before != null && after != null) ...[
            Row(
              children: [
                Expanded(
                  child: _MoodColumn(
                    label: 'Before',
                    mood: before.mood,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Icon(Icons.arrow_forward_rounded, color: theme.colorScheme.primary, size: 20),
                ),
                Expanded(
                  child: _MoodColumn(
                    label: 'After',
                    mood: after.mood,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            MoodCompareBars(before: before.mood, after: after.mood),
            if (selfReport != null) ...[
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _DeltaTile(
                      label: 'Pleasantness',
                      value: selfReport.valenceDelta,
                      direction: selfReport.valenceDirection,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _DeltaTile(
                      label: 'Energy',
                      value: selfReport.arousalDelta,
                      direction: selfReport.arousalDirection,
                    ),
                  ),
                ],
              ),
            ],
          ] else ...[
            Text(
              'Add both a before and an after check-in to compare your mood.',
              style: theme.textTheme.bodySmall,
            ),
          ],
          if (showSensorTrends && shift.sensorTrends.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Divider(),
            const SizedBox(height: 12),
            Text('Sensor trends', style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            Text(
              'Optional on-device estimates. Only numeric summaries are shared.',
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
            ),
            const SizedBox(height: 8),
            for (final entry in shift.sensorTrends.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: _TrendRow(
                  label: _sensorLabels[entry.key] ?? entry.key.replaceAll('_', ' '),
                  trend: entry.value,
                  unit: _sensorUnits[entry.key] ?? '',
                ),
              ),
          ],
          if (shift.summary.trim().isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainer,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text(shift.summary, style: theme.textTheme.bodySmall?.copyWith(height: 1.45)),
            ),
          ],
          if (shift.sensorNotes.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final note in shift.sensorNotes)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 5),
                      child: Icon(Icons.circle, size: 5, color: theme.colorScheme.primary),
                    ),
                    const SizedBox(width: 8),
                    Expanded(child: Text(note, style: theme.textTheme.bodySmall)),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 12),
          Text(
            shift.disclaimer.isNotEmpty ? shift.disclaimer : 'Non-clinical wellness estimate. Not a diagnosis or treatment.',
            style: theme.textTheme.bodySmall?.copyWith(fontSize: 10.5, fontStyle: FontStyle.italic),
          ),
        ],
      ),
    );
  }
}

class _MoodColumn extends StatelessWidget {
  const _MoodColumn({required this.label, required this.mood, required this.color});

  final String label;
  final MoodPoint mood;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.textTheme.bodySmall?.copyWith(fontSize: 11)),
        const SizedBox(height: 2),
        Text(mood.emotion, style: theme.textTheme.titleMedium?.copyWith(color: color)),
        Text(mood.quadrantLabel, style: theme.textTheme.bodySmall?.copyWith(fontSize: 10.5)),
      ],
    );
  }
}

class _DeltaTile extends StatelessWidget {
  const _DeltaTile({required this.label, required this.value, required this.direction});

  final String label;
  final int value;
  final String direction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.bodySmall?.copyWith(fontSize: 11)),
          const SizedBox(height: 3),
          SignedValue(value),
          Text(direction, style: theme.textTheme.bodySmall?.copyWith(fontSize: 11)),
        ],
      ),
    );
  }
}

class _TrendRow extends StatelessWidget {
  const _TrendRow({required this.label, required this.trend, required this.unit});

  final String label;
  final SensorTrend trend;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final delta = trend.delta.abs() < 0.005 ? 0.0 : trend.delta;
    final positive = delta > 0;
    final negative = delta < 0;
    final color = positive
        ? theme.colorScheme.primary
        : (negative ? theme.colorScheme.tertiary : theme.colorScheme.onSurfaceVariant);
    return Row(
      children: [
        Expanded(child: Text(label, style: theme.textTheme.bodySmall?.copyWith(fontSize: 12))),
        Text(
          '${_plain(trend.before)}$unit → ${_plain(trend.after)}$unit',
          style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 58,
          child: Text(
            '${_signed(delta)}$unit',
            textAlign: TextAlign.right,
            style: theme.textTheme.bodySmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
              fontSize: 11.5,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}
