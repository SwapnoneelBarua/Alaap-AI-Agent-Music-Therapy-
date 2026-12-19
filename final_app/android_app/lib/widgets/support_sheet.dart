import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_scope.dart';
import '../models.dart';
import '../services/app_state.dart';
import 'common.dart';

const _fallbackResources = <SupportResource>[
  SupportResource(
    name: 'Local emergency services',
    detail: 'Call your local emergency number if you are in immediate danger.',
  ),
  SupportResource(
    name: 'India: Tele-MANAS',
    detail: 'Call 14416 or 1-800-891-4416 (24/7, free mental health support).',
  ),
  SupportResource(
    name: 'International',
    detail: 'Find a local crisis line at https://findahelpline.com',
  ),
  SupportResource(
    name: 'Trusted person',
    detail: 'Tell someone you trust that you may not be safe alone.',
  ),
];

Future<void> showSupportSheet(BuildContext context) {
  final controller = AlaapScope.read(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => SupportSheet(controller: controller),
  );
}

class SupportSheet extends StatefulWidget {
  const SupportSheet({super.key, required this.controller});

  final AlaapController controller;

  @override
  State<SupportSheet> createState() => _SupportSheetState();
}

class _SupportSheetState extends State<SupportSheet> {
  late Future<List<SupportResource>> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<List<SupportResource>> _load() async {
    try {
      final resources = await widget.controller.api.supportResources();
      return resources.isEmpty ? _fallbackResources : resources;
    } catch (_) {
      return _fallbackResources;
    }
  }

  Future<void> _open(Uri uri) async {
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not open ${uri.toString()}')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final elevated = widget.controller.lastSafety.elevated;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.82),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.tertiary.withValues(alpha: 0.18),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.favorite_outline_rounded, color: theme.colorScheme.tertiary),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Support is here', style: theme.textTheme.titleLarge),
                        Text(
                          elevated
                              ? 'You do not have to carry this alone. Reach out to someone you trust or a professional.'
                              : 'Any time you need a real person, these options are open to you.',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              FutureBuilder<List<SupportResource>>(
                future: _future,
                builder: (context, snapshot) {
                  final resources = snapshot.data ?? _fallbackResources;
                  return Column(
                    children: [
                      for (final resource in resources)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: AlaapCard(
                            padding: const EdgeInsets.all(14),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(Icons.support_agent_rounded, size: 20, color: theme.colorScheme.primary),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(resource.name, style: theme.textTheme.titleSmall),
                                      const SizedBox(height: 3),
                                      Text(resource.detail, style: theme.textTheme.bodySmall),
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
              const SizedBox(height: 6),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  FilledButton.icon(
                    onPressed: () => _open(Uri.parse('tel:14416')),
                    icon: const Icon(Icons.call_outlined, size: 18),
                    label: const Text('Call Tele-MANAS 14416'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _open(Uri.parse('tel:112')),
                    icon: const Icon(Icons.emergency_outlined, size: 18),
                    label: const Text('Emergency 112'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _open(Uri.parse('https://findahelpline.com')),
                    icon: const Icon(Icons.public_rounded, size: 18),
                    label: const Text('Find a helpline'),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const WellnessDisclaimer(compact: true),
            ],
          ),
        ),
      ),
    );
  }
}
