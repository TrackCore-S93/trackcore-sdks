// Runs every check headlessly, so the catalogue can be verified without
// driving a UI. The app runs the same list.
import 'dart:io';

import 'package:trackcore_feature_tour/checks.dart';
import 'package:trackcore_feature_tour/config.dart';

Future<void> main() async {
  final config = Config.initial().copyWith(
    baseUrl: Platform.environment['TRACKCORE_BASE_URL'],
    secretKey: Platform.environment['SK'],
    externalId: 'tour_user',
  );
  final blocker = config.blocker;
  if (blocker != null) {
    stderr.writeln('cannot run: $blocker');
    exit(2);
  }

  final created = <String, String>{};
  var passed = 0;
  var failed = 0;

  for (final check in buildChecks()) {
    final client = config.buildClient();
    final ctx = Ctx(
      client: client,
      externalId: config.externalId,
      timezone: config.timezone,
    )..created.addAll(created);
    try {
      final lines = await check.run(ctx);
      created.addAll(ctx.created);
      passed++;
      stdout.writeln('  PASS  ${check.group} / ${check.name}');
      for (final line in lines) {
        stdout.writeln('          $line');
      }
    } catch (error) {
      failed++;
      stdout.writeln('  FAIL  ${check.group} / ${check.name}');
      stdout.writeln('          $error');
    } finally {
      client.close();
    }
  }

  stdout.writeln('\n  $passed passed, $failed failed');
  exit(failed == 0 ? 0 : 1);
}
