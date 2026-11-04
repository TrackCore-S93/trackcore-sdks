// Drives a live gateway through the built SDK. Not a test: a probe.
import 'dart:io';

import 'package:trackcore/trackcore.dart';

Future<void> main() async {
  final base = Platform.environment['TRACKCORE_BASE_URL']!;
  final secret = Platform.environment['SK']!;
  final publishable = Platform.environment['PK']!;

  final server = TrackCoreClient.serverSideSecret(
    secretKey: secret,
    baseUrl: Uri.parse(base),
    iUnderstandThisKeyMustNeverShipInAnAppBinary: true,
  );
  server.setUser('dartuser');

  final logged = await server.diary.log(
    externalId: 'dartuser',
    foodId: 'tc_food_0H0MSKADSH7000000000000000',
    selectedServingId: 'fs:35718:32915',
    consumedQuantity: TcDecimal.parse('2.50'),
    eatenAt: '2026-11-16T08:00:00Z',
    localDate: '2026-11-16',
    timezone: 'Europe/London',
    mealName: 'Breakfast',
    source: 'search',
  );
  stdout.writeln('  log        -> ${logged.entryId.substring(0, 18)}… '
      '| ${logged.foodSnapshot.name} | qty ${logged.consumedQuantity} '
      '| kcal ${logged.nutrition['energy']?.value} '
      '| snapshot servings ${logged.foodSnapshot.servings.length}');

  final day = await server.diary.day('2026-11-16', timezone: 'Europe/London');
  stdout.writeln('  day        -> entries ${day.entries} | energy '
      '${day.consumed['energy']?.value} | partial ${day.partialSum} '
      '| goal ${day.goalSnapshotReason}');

  final meals = await server.diary.meals('2026-11-16', timezone: 'Europe/London');
  for (final meal in meals.meals) {
    stdout.writeln('  meal       -> ${meal.mealName} | total '
        '${meal.nutritionTotal?['energy']?.value} | entries ${meal.entries.length} '
        '| qty ${meal.entries.first.consumedQuantity}');
  }

  final range = await server.diary.range('2026-11-15', '2026-11-17',
      timezone: 'Europe/London');
  stdout.writeln('  range      -> ${range.days.map((d) =>
      '${d.localDate}:${d.consumed['energy']?.value}').join(', ')}');

  final meal = await server.diary.createMeal(
    mealName: 'Supper',
    eatenAt: '2026-11-16T19:00:00Z',
    localDate: '2026-11-16',
    timezone: 'Europe/London',
    flags: const MealFlags(eaten: true, treat: true),
  );
  stdout.writeln('  createMeal -> ${meal.mealId} | merged ${meal.merged} '
      '| treat ${meal.flags.treat}');

  final again = await server.diary.createMeal(
    mealName: 'Supper',
    eatenAt: '2026-11-16T19:00:30Z',
    localDate: '2026-11-16',
    timezone: 'Europe/London',
  );
  stdout.writeln('  same minute-> merged ${again.merged} '
      '| same meal ${again.mealId == meal.mealId}');

  final recents = await server.diary.recents();
  stdout.writeln('  recents    -> ${recents.cards.map((c) =>
      '${c.name} x${c.useCount}').join(', ')}');

  final session = await server.auth.createSession(externalId: 'dartuser');
  stdout.writeln('  session    -> ${session.sessionToken.substring(0, 14)}… '
      '| ttl ${session.ttlSeconds} | type ${session.tokenType}');

  final device = TrackCoreClient.publishable(
    publishableKey: publishable,
    baseUrl: Uri.parse(base),
  );
  device.setSession(session.sessionToken);
  final deviceDay = await device.diary.day('2026-11-16', timezone: 'Europe/London');
  stdout.writeln('  device day -> app_user ${deviceDay.appUser} '
      '| energy ${deviceDay.consumed['energy']?.value}');

  server.close();
  device.close();
}
