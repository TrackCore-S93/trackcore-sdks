import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:trackcore_service_probe/main.dart';

void main() {
  testWidgets('home lists every service', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const TrackCoreTestApp());

    expect(find.text('API key'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));
    for (final name in [
      'Search',
      'Barcode',
      'Food',
      'NLP',
      'Label',
      'Food scan',
      'Fridge',
    ]) {
      expect(find.text(name), findsOneWidget);
    }
  });
}
