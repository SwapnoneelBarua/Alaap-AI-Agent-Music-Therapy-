import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../services/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/mood_picker.dart';

const _goals = <({String id, String label, String hint})>[
  (id: 'settle', label: 'Settle', hint: 'Meet restless energy and slow down'),
  (id: 'process', label: 'Process', hint: 'Make room for what you are feeling'),
  (id: 'lift', label: 'Lift', hint: 'Gently brighten a low mood'),
];

class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.onStartTherapy,
    required this.onOpenSettings,
  });

  final VoidCallback onStartTherapy;
  final VoidCallback onOpenSettings;

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 5) return 'Still awake?';
    if (hour < 12) return 'Good morning.';
    if (hour < 17) return 'Good afternoon.';
    return 'Good evening.';
  }

  @override
  Widget build(BuildContext context) {
    final controller = AlaapScope.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final health = controller.health;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    Icons.spa_rounded,
                    color: scheme.primary,
                    size: 21,
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Alaap',
                      style: theme.textTheme.titleLarge?.copyWith(fontSize: 22),
                    ),
                    Text(
                      'Music-led moments of calm',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                _ConnectionPill(controller: controller, online: health.online),
              ],
            ),
            const SizedBox(height: 26),
            Text(_greeting(), style: theme.textTheme.headlineMedium),
            const SizedBox(height: 6),
            Text(
              'There is no right way to feel today. We can start wherever you are.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 20),
            _StartCard(
              selectedGoal: controller.goal,
              onSelectGoal: controller.setGoal,
              onStart: onStartTherapy,
              online: health.online,
            ),
            if (!health.online) ...[
              const SizedBox(height: 14),
              AlaapCard(
                padding: const EdgeInsets.all(14),
                borderColor: scheme.tertiary.withValues(alpha: 0.45),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.wifi_off_rounded,
                      size: 19,
                      color: scheme.tertiary,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Local server is offline',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            controller.checkingHealth
                                ? 'Checking ${controller.settings.serverUrl}…'
                                : 'Start FastAPI on your laptop, then check the server URL in Settings.',
                            style: theme.textTheme.bodySmall,
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            children: [
                              TextButton(
                                onPressed: controller.checkingHealth
                                    ? null
                                    : controller.refreshHealth,
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                  visualDensity: VisualDensity.compact,
                                ),
                                child: const Text('Retry'),
                              ),
                              TextButton(
                                onPressed: onOpenSettings,
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                  visualDensity: VisualDensity.compact,
                                ),
                                child: const Text('Open settings'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (health.online) ...[
              const SizedBox(height: 14),
              const SectionTitle('Local features'),
              AlaapCard(
                padding: const EdgeInsets.all(14),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    StatusPill(
                      label: health.jamendoConfigured
                          ? 'Jamendo ready'
                          : 'Demo music',
                      color: health.jamendoConfigured
                          ? scheme.primary
                          : scheme.outline,
                    ),
                    StatusPill(
                      label: health.ragAvailable
                          ? 'Reference library ready'
                          : 'No reference index',
                      color: health.ragAvailable
                          ? scheme.primary
                          : scheme.outline,
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 26),
            const SectionTitle('Your last shift'),
            _LastShiftCard(controller: controller),
            const SizedBox(height: 22),
            const WellnessDisclaimer(),
          ],
        ),
      ),
    );
  }
}

class _ConnectionPill extends StatelessWidget {
  const _ConnectionPill({required this.controller, required this.online});

  final AlaapController controller;
  final bool online;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final connectedColor = theme.brightness == Brightness.dark
        ? AlaapColors.darkTeal
        : AlaapColors.lightTeal;
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: controller.checkingHealth ? null : controller.refreshHealth,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: controller.checkingHealth
            ? const Padding(
                padding: EdgeInsets.all(8),
                child: SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            : StatusPill(
                label: online ? 'Connected' : 'Offline',
                color: online ? connectedColor : theme.colorScheme.error,
                icon: online
                    ? Icons.cloud_done_outlined
                    : Icons.cloud_off_outlined,
              ),
      ),
    );
  }
}

class _StartCard extends StatelessWidget {
  const _StartCard({
    required this.selectedGoal,
    required this.onSelectGoal,
    required this.onStart,
    required this.online,
  });

  final String selectedGoal;
  final ValueChanged<String> onSelectGoal;
  final VoidCallback onStart;
  final bool online;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: scheme.outlineVariant),
      ),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.music_note_rounded, color: scheme.tertiary, size: 20),
              const SizedBox(width: 8),
              Text('Begin a session', style: theme.textTheme.titleMedium),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'A short conversation with Alaap, mood-matched music, and an optional before/after check-in.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          Text(
            'What would help most right now?',
            style: theme.textTheme.labelLarge,
          ),
          const SizedBox(height: 8),
          for (final goal in _goals)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _GoalOption(
                label: goal.label,
                hint: goal.hint,
                selected: selectedGoal == goal.id,
                onTap: () => onSelectGoal(goal.id),
              ),
            ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: onStart,
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Start music therapy'),
            ),
          ),
          if (!online) ...[
            const SizedBox(height: 8),
            Text(
              'You can set up your check-in now; Alaap will connect when the server is online.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
            ),
          ],
        ],
      ),
    );
  }
}

class _GoalOption extends StatelessWidget {
  const _GoalOption({
    required this.label,
    required this.hint,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String hint;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: selected
          ? scheme.primary.withValues(alpha: 0.1)
          : scheme.surfaceContainer,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? scheme.primary : Colors.transparent,
              width: 1.4,
            ),
          ),
          child: Row(
            children: [
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                size: 19,
                color: selected ? scheme.primary : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: theme.textTheme.titleSmall?.copyWith(fontSize: 14),
                    ),
                    Text(
                      hint,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LastShiftCard extends StatelessWidget {
  const _LastShiftCard({required this.controller});

  final AlaapController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shift = controller.lastShift;
    if (shift != null &&
        shift.available &&
        shift.before != null &&
        shift.after != null) {
      return AlaapCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${shift.before!.mood.emotion} to ${shift.after!.mood.emotion}',
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                if (shift.selfReport != null)
                  Row(
                    children: [
                      SignedValue(shift.selfReport!.valenceDelta),
                      const SizedBox(width: 4),
                      Text(
                        'pleasantness',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 10.5,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 14),
            MoodCompareBars(
              before: shift.before!.mood,
              after: shift.after!.mood,
            ),
            const SizedBox(height: 12),
            Text(shift.summary, style: theme.textTheme.bodySmall),
            const SizedBox(height: 8),
            Text(
              'Non-clinical wellness reflection. Not a diagnosis or treatment.',
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 10.5,
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
        ),
      );
    }
    final completed = controller.history
        .where((item) => item.after != null && item.baseline != null)
        .toList();
    if (completed.isNotEmpty) {
      final latest = completed.first;
      final before = latest.baseline!;
      final after = latest.after!;
      return AlaapCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${before.emotion} to ${after.emotion}',
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                Text(
                  _shortDate(latest.createdAt),
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
            const SizedBox(height: 14),
            MoodCompareBars(before: before, after: after),
            const SizedBox(height: 12),
            Text(
              'Pleasantness ${_signedText(latest.valenceDelta ?? 0)} and energy '
              '${_signedText(latest.arousalDelta ?? 0)} from your last recorded session.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Text(
              'Non-clinical wellness reflection. Not a diagnosis or treatment.',
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 10.5,
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
        ),
      );
    }
    return AlaapCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.insights_rounded,
            color: theme.colorScheme.primary,
            size: 22,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'No shift recorded yet',
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 4),
                Text(
                  'Finish a session with a before and after check-in to see how your mood moved. '
                  'Your shift stays only as long as the session does.',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _signedText(int value) => value > 0 ? '+$value' : '$value';

String _shortDate(String iso) {
  final parsed = DateTime.tryParse(iso);
  if (parsed == null) return '';
  final local = parsed.toLocal();
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final minute = local.minute.toString().padLeft(2, '0');
  final suffix = local.hour >= 12 ? 'pm' : 'am';
  return '${local.day} ${months[local.month - 1]}, $hour:$minute $suffix';
}
