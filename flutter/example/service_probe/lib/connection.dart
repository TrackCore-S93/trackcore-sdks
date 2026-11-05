import 'package:flutter/material.dart';

import 'probe_client.dart';

/// The gateway address and API key typed on the home screen.
class GatewayScope extends InheritedWidget {
  /// Shares [baseUrl] and [apiKey] with the service pages.
  const GatewayScope({
    required this.baseUrl,
    required this.apiKey,
    required super.child,
    super.key,
  });

  /// Gateway origin controller.
  final TextEditingController baseUrl;

  /// TrackCore token controller.
  final TextEditingController apiKey;

  /// The scope above [context].
  static GatewayScope of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<GatewayScope>();
    assert(scope != null, 'GatewayScope is missing');
    return scope!;
  }

  /// A client using whatever is in the fields right now.
  ProbeClient client() => ProbeClient(baseUrl: baseUrl.text, apiKey: apiKey.text);

  @override
  bool updateShouldNotify(GatewayScope oldWidget) =>
      oldWidget.baseUrl != baseUrl || oldWidget.apiKey != apiKey;
}

/// Status, timing, and the response body.
class ResponseView extends StatelessWidget {
  /// Creates the response panel.
  const ResponseView({required this.busy, required this.result, super.key});

  /// True while a call is in flight.
  final bool busy;

  /// The last call, if one has finished.
  final ProbeResult? result;

  @override
  Widget build(BuildContext context) {
    final shown = result;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (busy) const LinearProgressIndicator(),
        if (shown != null) ...[
          const SizedBox(height: 16),
          Text(shown.headline, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          SelectableText(shown.body),
        ],
      ],
    );
  }
}
