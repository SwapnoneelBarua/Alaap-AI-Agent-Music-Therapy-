import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../theme.dart';
import 'common.dart';

const kEmotions = ['Calm', 'Hopeful', 'Joyful', 'Tender', 'Tired', 'Anxious', 'Heavy', 'Frustrated'];

/// Gentle valence/arousal check-in used before and after a session.
class MoodPicker extends StatefulWidget {
  const MoodPicker({
    super.key,
    required this.onContinue,
    this.initialMood,
    this.continueLabel = 'Continue gently',
    this.busy = false,
  });

  final ValueChanged<MoodPoint> onContinue;
  final MoodPoint? initialMood;
  final String continueLabel;
  final bool busy;

  @override
  State<MoodPicker> createState() => _MoodPickerState();
}

class _MoodPickerState extends State<MoodPicker> {
  late double _valence = (widget.initialMood?.valence ?? 8).toDouble();
  late double _arousal = (widget.initialMood?.arousal ?? -10).toDouble();
  late String _emotion = widget.initialMood?.emotion ?? 'Calm';

  String get _description {
    if (_valence >= 0 && _arousal >= 0) return 'Energized & positive';
    if (_valence >= 0) return 'Calm & at ease';
    if (_arousal >= 0) return 'Tense or activated';
    return 'Low energy or heavy';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlaapCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Any word feel close?', style: theme.textTheme.titleSmall),
          const SizedBox(height: 10),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              for (final emotion in kEmotions)
                ChoiceChip(
                  label: Text(emotion),
                  selected: emotion == _emotion,
                  onSelected: (_) => setState(() => _emotion = emotion),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
          const SizedBox(height: 18),
          const Divider(),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(child: Text('How pleasant does it feel?', style: theme.textTheme.titleSmall)),
              Text(
                '${_valence.round()}',
                style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary),
              ),
            ],
          ),
          Row(
            children: [
              Text('Unpleasant', style: theme.textTheme.bodySmall),
              Expanded(
                child: Slider(
                  min: -100,
                  max: 100,
                  divisions: 100,
                  value: _valence,
                  label: '${_valence.round()}',
                  onChanged: (value) => setState(() => _valence = value),
                ),
              ),
              Text('Pleasant', style: theme.textTheme.bodySmall),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(child: Text('How activated do you feel?', style: theme.textTheme.titleSmall)),
              Text(
                '${_arousal.round()}',
                style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary),
              ),
            ],
          ),
          Row(
            children: [
              Text('Low', style: theme.textTheme.bodySmall),
              Expanded(
                child: Slider(
                  min: -100,
                  max: 100,
                  divisions: 100,
                  value: _arousal,
                  label: '${_arousal.round()}',
                  onChanged: (value) => setState(() => _arousal = value),
                ),
              ),
              Text('High', style: theme.textTheme.bodySmall),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainer,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Icon(Icons.self_improvement_rounded, color: theme.colorScheme.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    '$_emotion · $_description\nValence ${_valence.round()}  ·  Energy ${_arousal.round()}',
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: widget.busy
                  ? null
                  : () => widget.onContinue(
                      MoodPoint(
                        valence: _valence.round(),
                        arousal: _arousal.round(),
                        emotion: _emotion,
                      ),
                    ),
              child: Text(widget.continueLabel),
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact before/after comparison bar card used in Home and Sensors tabs.
class MoodCompareBars extends StatelessWidget {
  const MoodCompareBars({super.key, required this.before, required this.after});

  final MoodPoint before;
  final MoodPoint after;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _barRow(
          context,
          label: 'Pleasantness',
          beforeValue: before.valence,
          afterValue: after.valence,
          beforeColor: scheme.outline,
          afterColor: scheme.primary,
        ),
        const SizedBox(height: 14),
        _barRow(
          context,
          label: 'Energy',
          beforeValue: before.arousal,
          afterValue: after.arousal,
          beforeColor: scheme.outline,
          afterColor: scheme.tertiary,
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            _legendDot(context, scheme.outline, 'Before'),
            const SizedBox(width: 14),
            _legendDot(context, scheme.primary, 'After (pleasantness)'),
            const SizedBox(width: 14),
            _legendDot(context, scheme.tertiary, 'After (energy)'),
          ],
        ),
      ],
    );
  }

  Widget _legendDot(BuildContext context, Color color, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 9,
        height: 9,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 5),
      Text(label, style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 10.5)),
    ],
  );

  Widget _barRow(
    BuildContext context, {
    required String label,
    required int beforeValue,
    required int afterValue,
    required Color beforeColor,
    required Color afterColor,
  }) {
    final theme = Theme.of(context);
    double norm(int v) => ((v + 100) / 200).clamp(0.02, 1.0).toDouble();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        _bar(context, norm(beforeValue), beforeColor, '${beforeValue > 0 ? '+' : ''}$beforeValue'),
        const SizedBox(height: 5),
        _bar(context, norm(afterValue), afterColor, '${afterValue > 0 ? '+' : ''}$afterValue'),
      ],
    );
  }

  Widget _bar(BuildContext context, double fraction, Color color, String valueLabel) {
    return Row(
      children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: fraction,
              minHeight: 10,
              color: color,
              backgroundColor: color.withValues(alpha: 0.14),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 36,
          child: Text(
            valueLabel,
            textAlign: TextAlign.right,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}

/// Tiny sparkline-style chart of sensor estimates across phases.
class MiniTrendChart extends StatelessWidget {
  const MiniTrendChart({
    super.key,
    required this.points,
    required this.color,
    this.height = 72,
    this.simulated = false,
  });

  final List<double> points;
  final Color color;
  final double height;
  final bool simulated;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (points.length < 2) {
      return SizedBox(
        height: height,
        child: Center(
          child: Text('Waiting for readings…', style: theme.textTheme.bodySmall),
        ),
      );
    }
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _SparklinePainter(points: points, color: color, gridColor: theme.colorScheme.outlineVariant),
      ),
    );
  }
}

class _SparklinePainter extends CustomPainter {
  _SparklinePainter({required this.points, required this.color, required this.gridColor});

  final List<double> points;
  final Color color;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (var i = 1; i < 3; i++) {
      final y = size.height * i / 3;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    final path = Path();
    final fill = Path();
    final stepX = points.length <= 1 ? size.width : size.width / (points.length - 1);
    for (var i = 0; i < points.length; i++) {
      final x = stepX * i;
      final y = size.height - (points[i].clamp(0.0, 1.0).toDouble() * (size.height - 6)) - 3;
      if (i == 0) {
        path.moveTo(x, y);
        fill.moveTo(x, size.height);
        fill.lineTo(x, y);
      } else {
        path.lineTo(x, y);
        fill.lineTo(x, y);
      }
    }
    fill.lineTo(size.width, size.height);
    fill.close();
    final fillPaint = Paint()..color = color.withValues(alpha: 0.14);
    canvas.drawPath(fill, fillPaint);
    final stroke = Paint()
      ..color = color
      ..strokeWidth = 2.4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, stroke);
    final lastX = stepX * (points.length - 1);
    final lastY = size.height - (points.last.clamp(0.0, 1.0).toDouble() * (size.height - 6)) - 3;
    canvas.drawCircle(Offset(lastX, lastY), 4.2, Paint()..color = color);
    canvas.drawCircle(Offset(lastX, lastY), 2.0, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter oldDelegate) =>
      oldDelegate.points != points || oldDelegate.color != color;
}

/// Small simulated badge used for mock watch readings.
class SimulatedBadge extends StatelessWidget {
  const SimulatedBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return const StatusPill(
      label: 'Simulated',
      color: AlaapColors.lightAmber,
      icon: Icons.science_outlined,
    );
  }
}
