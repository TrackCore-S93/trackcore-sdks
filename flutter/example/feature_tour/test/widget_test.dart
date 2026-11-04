// Widget tests for the harness itself.
//
// Deliberately offline: these check that the list renders, that the groups are
// the capabilities a person expects, and that a check refuses to run before the
// app is configured. Whether the checks themselves pass is a question about a
// live gateway, and `bin/run_checks.dart` is what answers it.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trackcore_feature_tour/checks.dart';
import 'package:trackcore_feature_tour/config.dart';
import 'package:trackcore_feature_tour/main.dart';

void main() {
  testWidgets('the tour lists every capability group', (tester) async {
    await tester.pumpWidget(const FeatureTourApp());

    expect(find.text('TrackCore feature tour'), findsOneWidget);

    // Every group in the catalogue gets a heading. The test viewport is short,
    // so most are below the fold — scrolling to each is the point rather than
    // an inconvenience: it proves the whole list renders, not just the part
    // that happens to fit.
    final groups = {for (final check in buildChecks()) check.group};
    expect(groups, isNotEmpty);
    for (final group in groups) {
      await tester.scrollUntilVisible(
        find.text(group.toUpperCase()),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(group.toUpperCase()), findsOneWidget,
          reason: '$group has no heading');
    }
  });

  testWidgets('running a check before configuring says what is missing',
      (tester) async {
    await tester.pumpWidget(const FeatureTourApp());

    await tester.tap(find.text('Health probe'));
    await tester.pump();

    // The default config has no key, so nothing is called and the snack bar
    // names the reason rather than a network error.
    expect(find.textContaining('secret key'), findsOneWidget);
  });

  test('every check has a group, a name and a description', () {
    for (final check in buildChecks()) {
      expect(check.group, isNotEmpty);
      expect(check.name, isNotEmpty);
      // The description is what makes the list read as a tour of the product
      // rather than a list of endpoints, so an empty one is a defect.
      expect(check.what, isNotEmpty, reason: '${check.name} has no description');
    }
  });

  test('the default configuration refuses to build a client', () {
    // Shipping a default key would be the whole point of the harness missed.
    expect(Config.initial().blocker, isNotNull);
  });

  test('device mode needs both halves of the credential', () {
    final device = Config.initial().copyWith(
      mode: Mode.device,
      publishableKey: 'tc_pk_test_x',
    );
    expect(device.blocker, contains('session token'));

    final complete = device.copyWith(sessionToken: 'tc_st_x');
    expect(complete.blocker, isNull);
  });

  test('a secret key is refused in device mode', () {
    // A publishable key is what an app carries; a secret key pasted into the
    // publishable field should not quietly work.
    final wrong = Config.initial()
        .copyWith(mode: Mode.device, publishableKey: 'tc_sk_test_x');
    expect(wrong.blocker, contains('publishable key'));
  });
}
