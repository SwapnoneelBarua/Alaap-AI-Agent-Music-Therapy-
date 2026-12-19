import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../models.dart';
import '../services/app_state.dart';
import '../widgets/common.dart';
import '../widgets/mood_picker.dart';
import '../widgets/shift_summary.dart';
import '../widgets/support_sheet.dart';
import '../widgets/track_card.dart';

const _goalLabels = <String, String>{
  'settle': 'Settle',
  'process': 'Process',
  'lift': 'Lift',
};

class TherapyScreen extends StatefulWidget {
  const TherapyScreen({super.key});

  @override
  State<TherapyScreen> createState() => _TherapyScreenState();
}

class _TherapyScreenState extends State<TherapyScreen> {
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  int _lastMessageCount = 0;

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    if (!_scroll.hasClients) return;
    _scroll.animateTo(
      _scroll.position.maxScrollExtent,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  void _send(AlaapController controller) {
    final text = _input.text.trim();
    if (text.isEmpty || controller.busy) return;
    _input.clear();
    controller.sendMessage(text);
  }

  Future<void> _confirmEnd(
    BuildContext context,
    AlaapController controller,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('End this session?'),
        content: const Text(
          'This clears the current conversation and its check-ins from your local server. '
          'Your privacy settings stay as they are.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep going'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('End session'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await controller.endSession();
    }
  }

  String _subtitle(AlaapController controller) {
    return switch (controller.phase) {
      SessionPhase.idle ||
      SessionPhase.preCheckin => 'A short check-in before we begin',
      SessionPhase.inSession =>
        '${_goalLabels[controller.goal] ?? 'Settle'} · '
            '${controller.intervention == 'songwriting' ? 'Songwriting' : 'Guided listening'}',
      SessionPhase.postCheckin => 'Notice the small shifts, without judgment',
      SessionPhase.complete => 'A reflection on the last few minutes',
    };
  }

  String _title(AlaapController controller) {
    return switch (controller.phase) {
      SessionPhase.idle || SessionPhase.preCheckin => 'Prepare gently',
      SessionPhase.inSession => 'Therapy session',
      SessionPhase.postCheckin => 'How are you now?',
      SessionPhase.complete => 'Your shift',
    };
  }

  @override
  Widget build(BuildContext context) {
    final controller = AlaapScope.of(context);
    final theme = Theme.of(context);
    if (controller.phase == SessionPhase.inSession &&
        controller.messages.length != _lastMessageCount) {
      _lastMessageCount = controller.messages.length;
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
    }
    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 10, 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _title(controller),
                        style: theme.textTheme.titleLarge,
                      ),
                      const SizedBox(height: 1),
                      Text(
                        _subtitle(controller),
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Support resources',
                  onPressed: () => showSupportSheet(context),
                  icon: Icon(
                    Icons.favorite_outline_rounded,
                    color: controller.safetyVisible
                        ? theme.colorScheme.tertiary
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                if (controller.session != null)
                  IconButton(
                    tooltip: 'End session',
                    onPressed: controller.busy
                        ? null
                        : () => _confirmEnd(context, controller),
                    icon: const Icon(Icons.power_settings_new_rounded),
                  ),
              ],
            ),
          ),
          if (controller.error.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: ErrorBanner(
                controller.error,
                onDismiss: controller.clearError,
              ),
            ),
          Expanded(
            child: switch (controller.phase) {
              SessionPhase.idle ||
              SessionPhase.preCheckin => _buildSetup(context, controller),
              SessionPhase.inSession => _buildChat(context, controller),
              SessionPhase.postCheckin => _buildPostCheckin(
                context,
                controller,
              ),
              SessionPhase.complete => _buildComplete(context, controller),
            },
          ),
        ],
      ),
    );
  }

  Widget _buildSetup(BuildContext context, AlaapController controller) {
    final theme = Theme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'A moment for you',
            style: theme.textTheme.titleMedium?.copyWith(fontSize: 15),
          ),
          const SizedBox(height: 4),
          Text(
            'Check in with yourself first. Alaap will meet your mood with a matching sound, '
            'then gently move toward what you chose.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 14),
          Text('What would help most?', style: theme.textTheme.labelLarge),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final entry in _goalLabels.entries)
                ChoiceChip(
                  label: Text(entry.value),
                  selected: controller.goal == entry.key,
                  onSelected: (_) => controller.setGoal(entry.key),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            'How would you like to work with music?',
            style: theme.textTheme.labelLarge,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: const Text('Guided listening'),
                selected: controller.intervention == 'guided_listening',
                onSelected: (_) =>
                    controller.setIntervention('guided_listening'),
                visualDensity: VisualDensity.compact,
              ),
              ChoiceChip(
                label: const Text('Songwriting reflection'),
                selected: controller.intervention == 'songwriting',
                onSelected: (_) => controller.setIntervention('songwriting'),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          const SizedBox(height: 16),
          MoodPicker(
            initialMood: controller.baseline,
            busy: controller.busy,
            continueLabel: controller.busy
                ? 'Opening a quiet space…'
                : 'Begin session',
            onContinue: (mood) => controller.startSession(
              mood: mood,
              selectedGoal: controller.goal,
              selectedIntervention: controller.intervention,
            ),
          ),
          const SizedBox(height: 14),
          const WellnessDisclaimer(compact: true),
        ],
      ),
    );
  }

  Widget _buildChat(BuildContext context, AlaapController controller) {
    final theme = Theme.of(context);
    return Column(
      children: [
        Expanded(
          child: ListView(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
            children: [
              if (controller.safetyVisible)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _SupportBanner(onTap: () => showSupportSheet(context)),
                ),
              MusicTherapyCard(
                tracks: controller.tracks,
                findingMusic: controller.findingMusic,
                onRefresh: () => controller.fetchRecommendations(),
              ),
              const SizedBox(height: 14),
              for (final message in controller.messages)
                _MessageBubble(
                  message: message,
                  onSupport: () => showSupportSheet(context),
                ),
              if (controller.busy) const _TypingBubble(),
            ],
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            border: Border(
              top: BorderSide(color: theme.colorScheme.outlineVariant),
            ),
          ),
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _input,
                        minLines: 1,
                        maxLines: 4,
                        maxLength: 2000,
                        enabled: !controller.busy,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _send(controller),
                        decoration: const InputDecoration(
                          hintText: 'Share what is on your mind…',
                          isDense: true,
                          counterText: '',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      tooltip: 'Send message',
                      onPressed: controller.busy
                          ? null
                          : () => _send(controller),
                      icon: const Icon(Icons.arrow_upward_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Non-clinical wellness companion',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 10.5,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: controller.busy
                          ? null
                          : controller.requestPostCheckin,
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: const Icon(Icons.flag_outlined, size: 16),
                      label: const Text('Wrap up & reflect'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPostCheckin(BuildContext context, AlaapController controller) {
    final theme = Theme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Notice what has shifted',
            style: theme.textTheme.titleMedium?.copyWith(fontSize: 15),
          ),
          const SizedBox(height: 4),
          Text(
            'There is no expected direction. Whatever you notice is useful.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 14),
          MoodPicker(
            initialMood: controller.afterMood ?? controller.baseline,
            busy: controller.busy,
            continueLabel: controller.busy
                ? 'Gathering your shift…'
                : 'See my shift',
            onContinue: (mood) =>
                controller.saveCheckin(kind: 'after', mood: mood),
          ),
          const SizedBox(height: 8),
          Center(
            child: TextButton(
              onPressed: controller.busy ? null : controller.returnToChat,
              child: const Text('Back to conversation'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildComplete(BuildContext context, AlaapController controller) {
    final theme = Theme.of(context);
    final shift = controller.shift;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (shift != null &&
              (shift.available || shift.before != null || shift.after != null))
            ShiftSummaryCard(shift: shift, title: 'Before and after')
          else
            AlaapCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Shift not available yet',
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    shift?.message ??
                        shift?.summary ??
                        'Add a before and after check-in to see your shift.',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: controller.busy ? null : controller.endSession,
              child: const Text('Finish session'),
            ),
          ),
          const SizedBox(height: 4),
          Center(
            child: TextButton(
              onPressed: controller.busy ? null : controller.returnToChat,
              child: const Text('Return to conversation'),
            ),
          ),
          const SizedBox(height: 8),
          const WellnessDisclaimer(compact: true),
        ],
      ),
    );
  }
}

class _SupportBanner extends StatelessWidget {
  const _SupportBanner({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
      decoration: BoxDecoration(
        color: scheme.tertiary.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.tertiary.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(
            Icons.favorite_outline_rounded,
            size: 17,
            color: scheme.tertiary,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              'Support is here whenever you want it. You do not have to carry this alone.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurface,
                fontSize: 11.5,
              ),
            ),
          ),
          TextButton(
            onPressed: onTap,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              visualDensity: VisualDensity.compact,
            ),
            child: const Text('View'),
          ),
        ],
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.message, required this.onSupport});

  final ChatMessage message;
  final VoidCallback onSupport;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isUser = message.isUser;
    final maxWidth = MediaQuery.of(context).size.width * 0.82;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Align(
        alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
            decoration: BoxDecoration(
              color: isUser ? scheme.primary : scheme.surface,
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(18),
                topRight: const Radius.circular(18),
                bottomLeft: Radius.circular(isUser ? 18 : 5),
                bottomRight: Radius.circular(isUser ? 5 : 18),
              ),
              border: isUser
                  ? null
                  : Border.all(
                      color: message.safetyMode
                          ? scheme.tertiary.withValues(alpha: 0.6)
                          : scheme.outlineVariant,
                    ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (message.safetyMode) ...[
                  Row(
                    children: [
                      Icon(
                        Icons.volunteer_activism_outlined,
                        size: 15,
                        color: scheme.tertiary,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Support mode',
                        style: TextStyle(
                          color: scheme.tertiary,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                ],
                Text(
                  message.text,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: isUser ? scheme.onPrimary : scheme.onSurface,
                    height: 1.45,
                  ),
                ),
                if (!isUser && message.tracks.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  MusicTherapyCard(
                    tracks: message.tracks,
                    findingMusic: false,
                    onRefresh: () {},
                    compact: true,
                    showHeading: false,
                    showRefresh: false,
                  ),
                ],
                if (!isUser &&
                    !message.safetyMode &&
                    message.sources.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'Background references: ${message.sources.join(' · ')}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 10.5,
                      ),
                    ),
                  ),
                if (message.safetyMode)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: TextButton.icon(
                      onPressed: onSupport,
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: const Icon(
                        Icons.favorite_outline_rounded,
                        size: 15,
                      ),
                      label: const Text('Open support resources'),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TypingBubble extends StatelessWidget {
  const _TypingBubble();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: theme.colorScheme.outlineVariant),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 13,
              height: 13,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 10),
            Text(
              'Alaap is reflecting…',
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}
