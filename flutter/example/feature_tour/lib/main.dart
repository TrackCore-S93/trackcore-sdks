// A Flutter harness that exercises every TrackCore capability against a live
// gateway, one tappable check at a time.
//
//   cd example/feature_tour
//   flutter create .        # fills in ios/ android/ web/ once
//   flutter run
//
// Then open Settings and point it at a gateway. On an Android emulator the host
// machine is 10.0.2.2, not 127.0.0.1; an iOS simulator shares the host's
// loopback so 127.0.0.1 works; a physical device needs the machine's LAN
// address and a gateway bound to something other than loopback.
//
// Start in Backend mode with a secret key to run everything, use the Session
// check to mint a token, then switch to Device mode to see what a shipped app
// actually carries.

import 'package:flutter/material.dart';
import 'package:trackcore/trackcore.dart';

import 'checks.dart';
import 'config.dart';

void main() => runApp(const FeatureTourApp());

/// The harness.
class FeatureTourApp extends StatelessWidget {
  /// Creates the app.
  const FeatureTourApp({super.key});

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF2E7D32);
    return MaterialApp(
      title: 'TrackCore feature tour',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: seed),
      darkTheme: ThemeData(colorSchemeSeed: seed, brightness: Brightness.dark),
      home: const TourPage(),
    );
  }
}

/// How one check turned out.
enum Outcome {
  /// Not run yet.
  idle,

  /// Running.
  running,

  /// Returned without throwing.
  passed,

  /// Threw.
  failed,
}

/// A check plus its latest result.
class _Row {
  _Row(this.check);

  final Check check;
  Outcome outcome = Outcome.idle;
  List<String> lines = const [];
  String? error;
  String? errorCode;
  Duration? took;
}

/// The list of checks, and the controls to run them.
class TourPage extends StatefulWidget {
  /// Creates the page.
  const TourPage({super.key});

  @override
  State<TourPage> createState() => _TourPageState();
}

class _TourPageState extends State<TourPage> {
  Config _config = Config.initial();
  late final List<_Row> _rows = buildChecks().map(_Row.new).toList();
  bool _runningAll = false;

  /// Scratch state shared across checks in one session, so "edit the portion"
  /// can use the entry "log a food" created.
  final Map<String, String> _created = <String, String>{};

  Future<void> _run(_Row row) async {
    final blocker = _config.blocker;
    if (blocker != null) {
      _showBlocker(blocker);
      return;
    }
    if (row.check.needsBackend && _config.mode != Mode.backend) {
      setState(() {
        row
          ..outcome = Outcome.failed
          ..error = 'Needs a secret key. Switch to Backend mode in Settings — '
              'a device cannot mint its own session token, by design.'
          ..errorCode = null
          ..lines = const [];
      });
      return;
    }

    setState(() {
      row
        ..outcome = Outcome.running
        ..error = null
        ..errorCode = null;
    });

    final started = DateTime.now();
    TrackCoreClient? client;
    try {
      client = _config.buildClient();
      final ctx = Ctx(
        client: client,
        externalId: _config.externalId,
        timezone: _config.timezone,
      )..created.addAll(_created);
      final lines = await row.check.run(ctx);
      _created.addAll(ctx.created);
      if (!mounted) return;
      setState(() {
        row
          ..outcome = Outcome.passed
          ..lines = lines
          ..took = DateTime.now().difference(started);
      });
    } on TrackCoreApiException catch (error) {
      // The envelope's code is the thing worth showing: it is the stable part
      // of the contract, and the message is for a person.
      if (!mounted) return;
      setState(() {
        row
          ..outcome = Outcome.failed
          ..errorCode = error.code.wireName
          ..error = error.message
          ..took = DateTime.now().difference(started);
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        row
          ..outcome = Outcome.failed
          ..error = '$error'
          ..took = DateTime.now().difference(started);
      });
    } finally {
      client?.close();
    }
  }

  Future<void> _runAll() async {
    if (_config.blocker != null) {
      _showBlocker(_config.blocker!);
      return;
    }
    setState(() => _runningAll = true);
    for (final row in _rows) {
      if (row.check.needsBackend && _config.mode != Mode.backend) continue;
      await _run(row);
    }
    if (mounted) setState(() => _runningAll = false);
  }

  void _showBlocker(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        action: SnackBarAction(label: 'Settings', onPressed: _openSettings),
      ),
    );
  }

  Future<void> _openSettings() async {
    final updated = await showModalBottomSheet<Config>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SettingsSheet(config: _config),
    );
    if (updated != null) {
      setState(() {
        _config = updated;
        // A different end user or gateway invalidates what earlier checks made.
        _created.clear();
        for (final row in _rows) {
          row
            ..outcome = Outcome.idle
            ..lines = const []
            ..error = null;
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final passed = _rows.where((r) => r.outcome == Outcome.passed).length;
    final failed = _rows.where((r) => r.outcome == Outcome.failed).length;

    final groups = <String, List<_Row>>{};
    for (final row in _rows) {
      groups.putIfAbsent(row.check.group, () => <_Row>[]).add(row);
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('TrackCore feature tour'),
        actions: [
          IconButton(
            onPressed: _openSettings,
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Settings',
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(34),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Row(
              children: [
                Text(
                  '${_config.mode == Mode.backend ? 'Backend' : 'Device'}'
                  ' · ${_config.externalId}',
                  style: Theme.of(context).textTheme.labelMedium,
                ),
                const Spacer(),
                if (passed > 0)
                  Text('$passed passed',
                      style: Theme.of(context).textTheme.labelMedium),
                if (failed > 0) ...[
                  const SizedBox(width: 10),
                  Text(
                    '$failed failed',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: Theme.of(context).colorScheme.error,
                        ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _runningAll ? null : _runAll,
        icon: _runningAll
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.play_arrow),
        label: Text(_runningAll ? 'Running…' : 'Run all'),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 88),
        children: [
          for (final entry in groups.entries) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 6),
              child: Text(
                entry.key.toUpperCase(),
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      letterSpacing: 1.1,
                      color: Theme.of(context).colorScheme.primary,
                    ),
              ),
            ),
            for (final row in entry.value) _CheckTile(row: row, onRun: () => _run(row)),
          ],
        ],
      ),
    );
  }
}

class _CheckTile extends StatelessWidget {
  const _CheckTile({required this.row, required this.onRun});

  final _Row row;
  final VoidCallback onRun;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (IconData icon, Color colour) = switch (row.outcome) {
      Outcome.idle => (Icons.radio_button_unchecked, scheme.outline),
      Outcome.running => (Icons.hourglass_top, scheme.primary),
      Outcome.passed => (Icons.check_circle, Colors.green.shade600),
      Outcome.failed => (Icons.error, scheme.error),
    };

    return Card(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: row.outcome == Outcome.running ? null : onRun,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: row.outcome == Outcome.running
                    ? SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: colour),
                      )
                    : Icon(icon, color: colour, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(row.check.name,
                              style: Theme.of(context).textTheme.titleSmall),
                        ),
                        if (row.took != null)
                          Text('${row.took!.inMilliseconds} ms',
                              style: Theme.of(context).textTheme.labelSmall),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      row.check.what,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                    ),
                    if (row.lines.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      for (final line in row.lines)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: Text(line,
                              style: const TextStyle(
                                  fontFamily: 'monospace', fontSize: 12)),
                        ),
                    ],
                    if (row.error != null) ...[
                      const SizedBox(height: 10),
                      if (row.errorCode != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: scheme.errorContainer,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(row.errorCode!,
                              style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 11,
                                  color: scheme.onErrorContainer)),
                        ),
                      const SizedBox(height: 4),
                      Text(row.error!,
                          style: TextStyle(fontSize: 12, color: scheme.error)),
                    ],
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

/// Where the gateway is and which credential to carry.
class SettingsSheet extends StatefulWidget {
  /// Creates the sheet.
  const SettingsSheet({required this.config, super.key});

  /// The configuration being edited.
  final Config config;

  @override
  State<SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<SettingsSheet> {
  late Config _draft = widget.config;
  late final _baseUrl = TextEditingController(text: _draft.baseUrl);
  late final _secret = TextEditingController(text: _draft.secretKey);
  late final _publishable = TextEditingController(text: _draft.publishableKey);
  late final _session = TextEditingController(text: _draft.sessionToken);
  late final _externalId = TextEditingController(text: _draft.externalId);
  late final _timezone = TextEditingController(text: _draft.timezone);

  @override
  void dispose() {
    for (final c in [
      _baseUrl,
      _secret,
      _publishable,
      _session,
      _externalId,
      _timezone,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Settings', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 14),
            TextField(
              controller: _baseUrl,
              decoration: const InputDecoration(
                labelText: 'Gateway base URL',
                helperText: 'Android emulator: 10.0.2.2 · iOS simulator: 127.0.0.1',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 14),
            SegmentedButton<Mode>(
              segments: const [
                ButtonSegment(value: Mode.backend, label: Text('Backend')),
                ButtonSegment(value: Mode.device, label: Text('Device')),
              ],
              selected: {_draft.mode},
              onSelectionChanged: (s) =>
                  setState(() => _draft = _draft.copyWith(mode: s.first)),
            ),
            const SizedBox(height: 10),
            if (_draft.mode == Mode.backend)
              _Note(
                icon: Icons.warning_amber_rounded,
                tone: Theme.of(context).colorScheme.error,
                text: 'A secret key in an app is a key a user can extract. This '
                    'mode exists so a harness can run everything without a '
                    'backend — never ship it.',
              )
            else
              const _Note(
                icon: Icons.verified_user_outlined,
                text: 'What a shipped app carries: a publishable key plus a '
                    'session token your backend minted. Run the Session check '
                    'in Backend mode to get one.',
              ),
            const SizedBox(height: 14),
            if (_draft.mode == Mode.backend)
              TextField(
                controller: _secret,
                decoration: const InputDecoration(
                  labelText: 'Secret key',
                  hintText: 'tc_sk_test_…',
                  border: OutlineInputBorder(),
                ),
              )
            else ...[
              TextField(
                controller: _publishable,
                decoration: const InputDecoration(
                  labelText: 'Publishable key',
                  hintText: 'tc_pk_test_…',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _session,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Session token',
                  hintText: 'tc_st_…',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
            const SizedBox(height: 14),
            TextField(
              controller: _externalId,
              decoration: const InputDecoration(
                labelText: 'End-user id',
                helperText: 'Your own id for this person — a Firebase uid, a row id',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _timezone,
              decoration: const InputDecoration(
                labelText: 'Timezone',
                helperText: 'Decides which local day "today" is',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(
                _draft.copyWith(
                  baseUrl: _baseUrl.text.trim(),
                  secretKey: _secret.text.trim(),
                  publishableKey: _publishable.text.trim(),
                  sessionToken: _session.text.trim(),
                  externalId: _externalId.text.trim(),
                  timezone: _timezone.text.trim(),
                ),
              ),
              child: const Text('Apply'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.text, this.tone});

  final IconData icon;
  final String text;
  final Color? tone;

  @override
  Widget build(BuildContext context) {
    final colour = tone ?? Theme.of(context).colorScheme.onSurfaceVariant;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: colour),
        const SizedBox(width: 8),
        Expanded(
          child: Text(text, style: TextStyle(fontSize: 12, color: colour)),
        ),
      ],
    );
  }
}
