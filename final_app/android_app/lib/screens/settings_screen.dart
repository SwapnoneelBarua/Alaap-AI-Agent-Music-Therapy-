import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../services/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final TextEditingController _urlController = TextEditingController();
  final TextEditingController _tokenController = TextEditingController();
  bool _seeded = false;
  bool _testing = false;
  bool _busyData = false;
  bool _obscureToken = true;
  String? _testMessage;
  bool? _testOk;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_seeded) {
      final settings = AlaapScope.read(context).settings;
      _urlController.text = settings.serverUrl;
      _tokenController.text = settings.appToken;
      _seeded = true;
    }
  }

  @override
  void dispose() {
    _urlController.dispose();
    _tokenController.dispose();
    super.dispose();
  }

  Future<void> _save(AlaapController controller, {bool announce = true}) async {
    final url = _urlController.text.trim();
    final token = _tokenController.text.trim();
    if (url.isEmpty || (!url.startsWith('http://') && !url.startsWith('https://'))) {
      setState(() {
        _testMessage = 'Enter a full URL starting with http:// or https://';
        _testOk = false;
      });
      return;
    }
    await controller.updateSettings(
      controller.settings.copyWith(serverUrl: url, appToken: token.isEmpty ? 'alaap-local-dev-token' : token),
    );
    if (!mounted) return;
    if (announce) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Server settings saved.')),
      );
    }
  }

  Future<void> _test(AlaapController controller) async {
    if (_testing) return;
    setState(() {
      _testing = true;
      _testMessage = null;
      _testOk = null;
    });
    final ok = await controller.testConnection(
      _urlController.text.trim(),
      _tokenController.text.trim(),
    );
    if (!mounted) return;
    setState(() {
      _testing = false;
      _testOk = ok;
      _testMessage = ok
          ? 'Connected. Alaap local server responded.'
          : 'Could not reach the server. Check FastAPI, the URL, and Wi-Fi.';
    });
  }

  Future<void> _export(AlaapController controller) async {
    if (_busyData) return;
    setState(() => _busyData = true);
    try {
      final path = await controller.exportToFile();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Exported to $path')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not write the export file on this device.')),
      );
    } finally {
      if (mounted) setState(() => _busyData = false);
    }
  }

  Future<void> _deleteAll(AlaapController controller) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete all session history?'),
        content: const Text(
          'This removes every saved session, conversation, and check-in from your local server. '
          'It cannot be undone. Settings and consent choices are kept.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete everything'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _busyData = true);
    try {
      await controller.deleteAllHistory();
      if (!mounted) return;
      controller.clearError();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('All session history deleted.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not delete history: $error')),
      );
    } finally {
      if (mounted) setState(() => _busyData = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = AlaapScope.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final settings = controller.settings;
    final health = controller.health;
    final connectedColor = theme.brightness == Brightness.dark
        ? AlaapColors.darkTeal
        : AlaapColors.lightTeal;

    return SafeArea(
      bottom: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Settings & privacy', style: theme.textTheme.titleLarge),
            const SizedBox(height: 1),
            Text('Connection, consent, and your data', style: theme.textTheme.bodySmall),
            const SizedBox(height: 18),

            // ------------------------------------------------------ server
            const SectionTitle('Laptop server'),
            AlaapCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        health.online ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
                        size: 18,
                        color: health.online ? connectedColor : scheme.error,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          health.online
                              ? 'Connected${health.ollamaAvailable ? ' · ${health.model}' : ' · local AI offline'}'
                              : 'Offline',
                          style: theme.textTheme.titleSmall?.copyWith(fontSize: 13.5),
                        ),
                      ),
                      StatusPill(
                        label: health.online ? 'Connected' : 'Offline',
                        color: health.online ? connectedColor : scheme.error,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _urlController,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    decoration: const InputDecoration(
                      labelText: 'Server URL',
                      hintText: 'http://10.0.2.2:8000',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      ActionChip(
                        label: const Text('Emulator (http://10.0.2.2:8000)'),
                        visualDensity: VisualDensity.compact,
                        onPressed: () => setState(() {
                          _urlController.text = 'http://10.0.2.2:8000';
                          _testMessage = null;
                        }),
                      ),
                      ActionChip(
                        label: const Text('LAN / Phone'),
                        visualDensity: VisualDensity.compact,
                        onPressed: () => setState(() {
                          _urlController.text = 'http://192.168.1.100:8000';
                          _testMessage = null;
                        }),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Emulator reaches your laptop at 10.0.2.2. On a physical phone, replace '
                    '192.168.1.100 with your laptop Wi-Fi IP (run ipconfig), keep both on the same Wi-Fi, '
                    'and allow port 8000 through Windows Firewall.',
                    style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _tokenController,
                    obscureText: _obscureToken,
                    autocorrect: false,
                    decoration: InputDecoration(
                      labelText: 'App token (X-App-Token)',
                      helperText: 'Must match ALAAP_APP_TOKEN in final_app/backend/.env',
                      helperStyle: const TextStyle(fontSize: 11),
                      suffixIcon: IconButton(
                        tooltip: _obscureToken ? 'Show token' : 'Hide token',
                        onPressed: () => setState(() => _obscureToken = !_obscureToken),
                        icon: Icon(
                          _obscureToken ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                          size: 19,
                        ),
                      ),
                    ),
                  ),
                  if (_testMessage != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _testMessage!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: _testOk == true ? connectedColor : scheme.error,
                        fontSize: 12,
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton(
                          onPressed: () => _save(controller),
                          child: const Text('Save'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _testing ? null : () => _test(controller),
                          child: _testing
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Text('Test connection'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),

            // ---------------------------------------------------- appearance
            const SectionTitle('Appearance'),
            AlaapCard(
              padding: const EdgeInsets.all(14),
              child: Wrap(
                spacing: 8,
                children: [
                  for (final option in const [
                    ('system', 'System'),
                    ('light', 'Light'),
                    ('dark', 'Dark'),
                  ])
                    ChoiceChip(
                      label: Text(option.$2),
                      selected: settings.themeMode == option.$1,
                      onSelected: (_) => controller.setThemeMode(option.$1),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
            ),
            const SizedBox(height: 22),

            // ------------------------------------------------------ consent
            const SectionTitle('Sensor consent & privacy'),
            Text(
              'Toggle each sensor on or off at any time. Sensors never run without your consent. '
              'Camera frames, audio, and raw motion values stay on this phone; only rounded numeric '
              'summaries are sent to your local server while a sensor is enabled.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            AlaapCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Column(
                children: [
                  _ConsentSwitch(
                    icon: Icons.face_retouching_natural_rounded,
                    title: 'Face expression (front camera)',
                    detail: 'On-device analysis, ~1 FPS, only while the Sensors tab is open.',
                    value: settings.faceConsent,
                    onChanged: controller.setFaceConsent,
                  ),
                  const Divider(),
                  _ConsentSwitch(
                    icon: Icons.directions_walk_rounded,
                    title: 'Motion & stillness',
                    detail: 'Accelerometer and gyroscope summary scores.',
                    value: settings.motionConsent,
                    onChanged: controller.setMotionConsent,
                  ),
                  const Divider(),
                  _ConsentSwitch(
                    icon: Icons.light_mode_outlined,
                    title: 'Ambient light',
                    detail: 'Optional room brightness cue when hardware is present.',
                    value: settings.ambientLightConsent,
                    onChanged: controller.setAmbientConsent,
                  ),
                  const Divider(),
                  _ConsentSwitch(
                    icon: Icons.watch_outlined,
                    title: 'Smartwatch / Health Connect',
                    detail: 'Heart rate, HRV, resting HR, and sleep summary values.',
                    value: settings.watchConsent,
                    onChanged: controller.setWatchConsent,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _InfoNote(
              icon: Icons.privacy_tip_outlined,
              text: 'No microphone audio is recorded by Alaap. Raw camera frames, raw motion streams, and '
                  'any health samples never leave your device. Requests to your local server carry an '
                  'X-App-Token header and a per-session bearer token.',
            ),
            const SizedBox(height: 22),

            // --------------------------------------------------------- data
            const SectionTitle('Your data'),
            AlaapCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${controller.history.length} saved session${controller.history.length == 1 ? '' : 's'} on your local server.',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _busyData ? null : () => _export(controller),
                      icon: const Icon(Icons.file_download_outlined, size: 18),
                      label: Text(_busyData ? 'Working…' : 'Export my data (JSON)'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(foregroundColor: scheme.error),
                      onPressed: _busyData ? null : () => _deleteAll(controller),
                      icon: const Icon(Icons.delete_outline_rounded, size: 18),
                      label: const Text('Delete all session history'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Export writes a JSON file with your session summaries to the app documents folder on this phone. '
                    'Deleting history clears sessions, messages, and check-ins from your local server.',
                    style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),

            // ---------------------------------------------------- disclaimer
            const SectionTitle('Non-clinical wellness notice'),
            const AlaapCard(
              child: WellnessDisclaimer(),
            ),
            const SizedBox(height: 16),
            Center(
              child: Text(
                'Alaap · local-first music therapy companion',
                style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ConsentSwitch extends StatelessWidget {
  const _ConsentSwitch({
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
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Icon(icon, size: 20, color: theme.colorScheme.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleSmall?.copyWith(fontSize: 13.5)),
                const SizedBox(height: 2),
                Text(detail, style: theme.textTheme.bodySmall?.copyWith(fontSize: 11)),
              ],
            ),
          ),
          Switch.adaptive(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

class _InfoNote extends StatelessWidget {
  const _InfoNote({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodySmall?.copyWith(fontSize: 11, height: 1.4),
          ),
        ),
      ],
    );
  }
}
