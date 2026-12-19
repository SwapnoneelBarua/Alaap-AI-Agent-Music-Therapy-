import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// First-launch welcome: clear framing, non-clinical disclaimer, and strictly
/// opt-in per-sensor consent toggles (everything defaults to off).
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  bool _face = false;
  bool _motion = false;
  bool _ambient = false;
  bool _watch = false;
  bool _saving = false;

  Future<void> _finish() async {
    if (_saving) return;
    setState(() => _saving = true);
    await AlaapScope.read(context).completeOnboarding(
      face: _face,
      motion: _motion,
      ambient: _ambient,
      watch: _watch,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 26, 22, 30),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Icon(Icons.spa_rounded, color: scheme.primary, size: 29),
              ),
              const SizedBox(height: 18),
              Text('Welcome to Alaap', style: theme.textTheme.headlineMedium),
              const SizedBox(height: 8),
              Text(
                'A quiet music-and-conversation companion. Meet how you feel, listen to something '
                'that meets you there, and notice any small shift in your own words.',
                style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 20),
              AlaapCard(
                color: scheme.tertiary.withValues(alpha: 0.1),
                borderColor: scheme.tertiary.withValues(alpha: 0.35),
                padding: const EdgeInsets.all(15),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline_rounded, size: 19, color: scheme.tertiary),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Text(
                        'Alaap is a non-clinical wellness tool, not medical care. It does not diagnose, '
                        'treat, or replace a professional. If you are in crisis, use Support resources '
                        'or contact local emergency services.',
                        style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurface, height: 1.45),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              Text('Optional sensors', style: theme.textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(
                'Everything is off unless you choose it. Raw camera frames, audio, and motion streams '
                'stay on your phone; only small numeric summaries can be sent to your local server.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              _ConsentTile(
                icon: Icons.face_retouching_natural_rounded,
                title: 'Face expression (front camera)',
                detail: 'Estimates smile and eye openness on-device at about 1 frame per second.',
                value: _face,
                onChanged: (value) => setState(() => _face = value),
              ),
              _ConsentTile(
                icon: Icons.directions_walk_rounded,
                title: 'Motion & stillness',
                detail: 'Uses motion sensors for a calm-versus-restless estimate during sessions.',
                value: _motion,
                onChanged: (value) => setState(() => _motion = value),
              ),
              _ConsentTile(
                icon: Icons.light_mode_outlined,
                title: 'Ambient light',
                detail: 'Optional room-brightness cue. Does nothing if your phone has no light sensor.',
                value: _ambient,
                onChanged: (value) => setState(() => _ambient = value),
              ),
              _ConsentTile(
                icon: Icons.watch_outlined,
                title: 'Watch / Health Connect',
                detail: 'Heart rate, HRV, resting heart rate, and sleep. Falls back to clearly labeled simulated data.',
                value: _watch,
                onChanged: (value) => setState(() => _watch = value),
              ),
              const SizedBox(height: 10),
              Text(
                'You can change any of these later in Settings & Privacy. Alaap starts pointed at your '
                'laptop server; change the URL there when testing on a physical phone.',
                style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5),
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _saving ? null : _finish,
                  child: Text(_saving ? 'Getting ready…' : 'Continue to Alaap'),
                ),
              ),
              const SizedBox(height: 12),
              const Center(child: WellnessDisclaimer(compact: true)),
            ],
          ),
        ),
      ),
    );
  }
}

class _ConsentTile extends StatelessWidget {
  const _ConsentTile({
    required this.icon,
    required this.title,
    required this.detail,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String detail;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AlaapCard(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        child: Row(
          children: [
            Icon(icon, size: 21, color: theme.colorScheme.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: theme.textTheme.titleSmall?.copyWith(fontSize: 14)),
                  const SizedBox(height: 2),
                  Text(detail, style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5)),
                ],
              ),
            ),
            Switch(value: value, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}
