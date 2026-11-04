import 'package:trackcore/trackcore.dart';

/// One runnable check against a live gateway.
class Check {
  /// Creates a check.
  const Check({
    required this.group,
    required this.name,
    required this.what,
    required this.run,
    this.needsBackend = false,
  });

  /// The capability this belongs to, used to group the list.
  final String group;

  /// A short name.
  final String name;

  /// What it proves, in one line. Shown under the name so the list reads as a
  /// description of the product rather than a list of endpoints.
  final String what;

  /// Runs it and returns lines to display. Throwing is a failure.
  final Future<List<String>> Function(Ctx ctx) run;

  /// Whether it needs a secret key — minting a session token does.
  final bool needsBackend;
}

/// What a check is handed: a client, the end user, and scratch state shared
/// between checks so a later one can use what an earlier one created.
class Ctx {
  /// Creates a context.
  Ctx({required this.client, required this.externalId, required this.timezone});

  /// A configured client.
  final TrackCoreClient client;

  /// The end user every call is for.
  final String externalId;

  /// The zone that decides what "today" means.
  final String timezone;

  /// Today in [timezone], as the API wants it.
  ///
  /// Computed from the device clock, which is what a real app does. The gateway
  /// matches this against the local date recorded when each entry was logged,
  /// so a 23:50 entry stays on the right day (DM-D5).
  String get today {
    final now = DateTime.now().toUtc();
    return '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
  }

  /// An RFC 3339 instant for "now".
  String get nowIso => '${DateTime.now().toUtc().toIso8601String().split('.').first}Z';

  /// The apple every food check uses — a real id from the captured fixtures.
  static const String appleId = 'tc_food_0H0MSKADSH7000000000000000';

  /// Its medium serving.
  static const String appleServing = 'fs:35718:32915';

  /// Scratch state: ids created by earlier checks.
  final Map<String, String> created = <String, String>{};
}

/// Every check, in the order a person would want to run them.
///
/// The order matters: a check that logs a food runs before the one that reads
/// the day back, and the one that creates a custom food runs before the recipe
/// that uses it. Running the list top to bottom is a tour of the product.
List<Check> buildChecks() => <Check>[
      // ---------------------------------------------------------------------
      Check(
        group: 'Connection',
        name: 'Health probe',
        what: 'The gateway is up and reachable from this device.',
        run: (ctx) async {
          final probe = await ctx.client.health();
          return ['status ${probe.status}', 'version ${probe.version}'];
        },
      ),
      Check(
        group: 'Connection',
        name: 'Capabilities',
        what: 'What this key may call, and which are coming soon.',
        run: (ctx) async {
          final catalogue = await ctx.client.capabilities.list();
          final v1 = catalogue.capabilities
              .where((c) => c.availability == CapabilityAvailability.v1)
              .length;
          return [
            'environment ${catalogue.environment.wireName}',
            '${catalogue.capabilities.length} capabilities, $v1 available in v1',
          ];
        },
      ),

      // ---------------------------------------------------------------------
      Check(
        group: 'Food database',
        name: 'Search',
        what: 'Keyword search. No matches is an empty page, never an error.',
        run: (ctx) async {
          final results = await ctx.client.foods.search('apple', pageSize: 5);
          return [
            '${results.results.length} of ${results.totalResults ?? '?'} results',
            'page ${results.page}, clamped ${results.pageSizeClamped}',
            if (results.results.isNotEmpty) 'first: ${results.results.first.name}',
          ];
        },
      ),
      Check(
        group: 'Food database',
        name: 'Read one food',
        what: 'Every serving comes back, with the provider’s exact decimals.',
        run: (ctx) async {
          final food = await ctx.client.foods.get(Ctx.appleId);
          final serving = food.servings.first;
          return [
            '${food.name} — ${food.servings.length} servings',
            'serving: ${serving.description}',
            'metric_amount ${serving.metricAmount} (scale preserved)',
            'energy ${serving.nutrition['energy']?.value} kcal',
          ];
        },
      ),
      Check(
        group: 'Food database',
        name: 'Three nutrient states',
        what: 'Absent, null and zero stay distinguishable (DM-N2).',
        run: (ctx) async {
          final food = await ctx.client.foods.get(Ctx.appleId);
          final n = food.servings.first.nutrition;
          return [
            'magnesium absent: ${!n.contains('magnesium')}',
            'vitamin_d present and null: '
                '${n.contains('vitamin_d') && n['vitamin_d'] == null}',
            'cholesterol literal zero: ${n['cholesterol']?.value}',
            '${n.length} nutrients modelled',
          ];
        },
      ),
      Check(
        group: 'Food database',
        name: 'Batch read',
        what: 'Many ids at once; unresolvable ones are listed, not dropped.',
        run: (ctx) async {
          final batch = await ctx.client.foods.batch([Ctx.appleId, 'tc_food_nope']);
          return [
            'found ${batch.found.length}',
            'missing ${batch.missing.length}: ${batch.missing.join(', ')}',
          ];
        },
      ),
      Check(
        group: 'Food database',
        name: 'Barcode',
        what: 'A miss resolves with status not_found; it does not throw.',
        run: (ctx) async {
          final hit = await ctx.client.barcode.lookup('3017624010701');
          return [
            'status ${hit.status.wireName}',
            'format ${hit.barcodeFormat.wireName}',
            if (hit.food != null) 'food ${hit.food!.name}',
          ];
        },
      ),

      // ---------------------------------------------------------------------
      Check(
        group: 'Diary',
        name: 'Log a food',
        what: 'Stores a full copy of the food, every serving (P-002).',
        run: (ctx) async {
          final entry = await ctx.client.diary.log(
            externalId: ctx.externalId,
            foodId: Ctx.appleId,
            selectedServingId: Ctx.appleServing,
            consumedQuantity: TcDecimal.parse('2'),
            eatenAt: ctx.nowIso,
            localDate: ctx.today,
            timezone: ctx.timezone,
            mealName: 'Feature tour',
            source: 'search',
          );
          ctx.created['entry'] = entry.entryId;
          ctx.created['meal'] = entry.mealId;
          return [
            'entry ${entry.entryId}',
            'energy ${entry.nutrition['energy']?.value} kcal for qty '
                '${entry.consumedQuantity}',
            'snapshot carries ${entry.foodSnapshot.servings.length} servings',
          ];
        },
      ),
      Check(
        group: 'Diary',
        name: 'Edit the portion',
        what: 'Resolved from the stored snapshot — no refetch of the food.',
        run: (ctx) async {
          final id = ctx.created['entry'];
          if (id == null) throw StateError('Run "Log a food" first.');
          final entry = await ctx.client.diary.editPortion(
            id,
            consumedQuantity: TcDecimal.parse('0.5'),
          );
          return [
            'quantity now ${entry.consumedQuantity}',
            'energy ${entry.nutrition['energy']?.value} kcal',
            'snapshot still ${entry.foodSnapshot.servings.length} servings',
          ];
        },
      ),
      Check(
        group: 'Diary',
        name: 'Read the day',
        what: 'Totals, and whether anything was left out of them.',
        run: (ctx) async {
          final day = await ctx.client.diary.day(ctx.today, timezone: ctx.timezone);
          return [
            '${day.entries} entries',
            'energy ${day.consumed['energy']?.value} kcal',
            'partial_sum ${day.partialSum}',
            'goal: ${day.goalSnapshotReason ?? 'in force'}',
          ];
        },
      ),
      Check(
        group: 'Diary',
        name: 'Read the meals',
        what: 'Each meal with its foods and its own server-computed total.',
        run: (ctx) async {
          final meals = await ctx.client.diary.meals(ctx.today, timezone: ctx.timezone);
          return [
            for (final meal in meals.meals)
              '${meal.mealName}: ${meal.entries.length} foods, '
                  '${meal.nutritionTotal?['energy']?.value} kcal',
            if (meals.meals.isEmpty) 'no meals on this day',
          ];
        },
      ),
      Check(
        group: 'Diary',
        name: 'Read a range',
        what: 'One total per day; days with nothing logged are zeroed, not missing.',
        run: (ctx) async {
          final range = await ctx.client.diary.range(
            ctx.today,
            ctx.today,
            timezone: ctx.timezone,
          );
          return [
            for (final day in range.days)
              '${day.localDate}: ${day.entries} entries, '
                  '${day.consumed['energy']?.value} kcal',
          ];
        },
      ),

      // ---------------------------------------------------------------------
      Check(
        group: 'Meals',
        name: 'Create a meal',
        what: 'A meal is a name plus a timestamp, not a fixed daypart.',
        run: (ctx) async {
          final meal = await ctx.client.diary.createMeal(
            mealName: 'Tour supper',
            eatenAt: ctx.nowIso,
            localDate: ctx.today,
            timezone: ctx.timezone,
            flags: const MealFlags(eaten: true, treat: true),
          );
          ctx.created['supper'] = meal.mealId;
          return [
            'meal ${meal.mealId}',
            'merged ${meal.merged}',
            'flags treat=${meal.flags.treat} eaten=${meal.flags.eaten}',
          ];
        },
      ),
      Check(
        group: 'Meals',
        name: 'Same minute merges',
        what: 'Creating twice in one minute returns the first meal (DM-M1).',
        run: (ctx) async {
          final meal = await ctx.client.diary.createMeal(
            mealName: 'Tour supper',
            eatenAt: ctx.nowIso,
            localDate: ctx.today,
            timezone: ctx.timezone,
          );
          final first = ctx.created['supper'];
          return [
            'merged ${meal.merged}',
            'same meal as before: ${meal.mealId == first}',
          ];
        },
      ),
      Check(
        group: 'Meals',
        name: 'Rename a meal',
        what: 'Moves the label, never the entries inside it.',
        run: (ctx) async {
          final id = ctx.created['supper'];
          if (id == null) throw StateError('Run "Create a meal" first.');
          final meal = await ctx.client.diary.editMeal(id, mealName: 'Tour dinner');
          return ['name now ${meal.mealName}'];
        },
      ),
      Check(
        group: 'Meals',
        name: 'Copy a meal forward',
        what: 'Copies share the original’s snapshot — history stays immutable.',
        run: (ctx) async {
          final id = ctx.created['meal'];
          if (id == null) throw StateError('Run "Log a food" first.');
          final meals = await ctx.client.diary.copyMeal(
            id,
            targetDates: [_tomorrow(ctx.today)],
            timezone: ctx.timezone,
          );
          return [
            '${meals.length} meal(s) created on ${_tomorrow(ctx.today)}',
            for (final meal in meals) '  ${meal.mealName} @ ${meal.localDate}',
          ];
        },
      ),
      Check(
        group: 'Meals',
        name: 'Clear tomorrow',
        what: 'Clearing an empty day is fine and reports zero removed.',
        run: (ctx) async {
          final receipt = await ctx.client.diary.clearDay(_tomorrow(ctx.today));
          return ['removed ${receipt.entriesRemoved} entries'];
        },
      ),

      // ---------------------------------------------------------------------
      Check(
        group: 'Shortcuts',
        name: 'Recents',
        what: 'Written by logging. Deduplicated, with a use count.',
        run: (ctx) async {
          final cards = await ctx.client.diary.recents();
          return [
            for (final card in cards.cards)
              '${card.name} — used ${card.useCount}x, '
                  '${card.nutrition?['energy']?.value} kcal',
            if (cards.cards.isEmpty) 'nothing logged yet',
          ];
        },
      ),
      Check(
        group: 'Shortcuts',
        name: 'Star a food',
        what: 'Starring twice is not an error.',
        run: (ctx) async {
          await ctx.client.diary.addFavourite(Ctx.appleId);
          await ctx.client.diary.addFavourite(Ctx.appleId);
          final cards = await ctx.client.diary.favourites();
          return [
            '${cards.cards.length} favourite(s)',
            for (final card in cards.cards)
              '${card.name} — ${card.servingDescription}',
          ];
        },
      ),
      Check(
        group: 'Shortcuts',
        name: 'Unstar it',
        what: 'A favourite is a preference, so this really deletes.',
        run: (ctx) async {
          final receipt = await ctx.client.diary.removeFavourite(Ctx.appleId);
          return ['deleted ${receipt.deleted}'];
        },
      ),

      // ---------------------------------------------------------------------
      Check(
        group: 'Own foods',
        name: 'Create a custom food',
        what: 'Your numbers, held to the provider’s standard.',
        run: (ctx) async {
          final food = await ctx.client.ownFoods.createCustom(
            name: 'Tour oat bar',
            servings: [
              CustomServing(
                description: '1 bar',
                baseQuantity: TcDecimal.parse('1'),
                metricAmount: TcDecimal.parse('55.0'),
                metricUnit: 'g',
                nutrition: {
                  'energy': {'value': TcDecimal.parse('210'), 'unit': 'kcal'},
                  'protein': {'value': TcDecimal.parse('4.250'), 'unit': 'g'},
                  'vitamin_d': null,
                },
              ),
            ],
          );
          ctx.created['custom'] = food.foodId;
          ctx.created['customServing'] = food.servings.first.servingId;
          final n = food.servings.first.nutrition;
          return [
            'food ${food.foodId}',
            'protein ${n['protein']?.value} (sent 4.250 — scale kept)',
            'vitamin_d null, not zero: '
                '${n.contains('vitamin_d') && n['vitamin_d'] == null}',
            'same shape as a provider food: ${food.servings.first.description}',
          ];
        },
      ),
      Check(
        group: 'Own foods',
        name: 'Build a recipe from it',
        what: 'Summed server-side. No nutrient is lost, whatever the mix.',
        run: (ctx) async {
          final foodId = ctx.created['custom'];
          final servingId = ctx.created['customServing'];
          if (foodId == null || servingId == null) {
            throw StateError('Run "Create a custom food" first.');
          }
          final recipe = await ctx.client.ownFoods.createRecipe(
            name: 'Tour tray',
            recipeServings: TcDecimal.parse('2'),
            directions: const ['Mix', 'Bake'],
            ingredients: [
              RecipeIngredient(
                foodId: foodId,
                servingId: servingId,
                quantity: TcDecimal.parse('4'),
              ),
              RecipeIngredient(
                foodId: Ctx.appleId,
                servingId: Ctx.appleServing,
                quantity: TcDecimal.parse('1'),
              ),
            ],
          );
          final n = recipe.servings.first.nutrition;
          return [
            'recipe ${recipe.foodId}, yields ${recipe.recipeServings}',
            'per serving ${n['energy']?.value} kcal — (210*4 + 72)/2',
            '${n.length} nutrients carried (the bar models 3, the apple 17)',
            'data_quality ${recipe.dataQuality.wireName}',
          ];
        },
      ),
      Check(
        group: 'Own foods',
        name: 'Search your own foods',
        what: 'Only yours. The provider’s catalogue is a different call.',
        run: (ctx) async {
          final found = await ctx.client.diary.searchOwnFoods('tour');
          final results = found['results'] as List<Object?>? ?? const <Object?>[];
          return [
            '${results.length} result(s)',
            for (final row in results.whereType<Map<String, Object?>>())
              '${row['food_type']}: ${row['name']}',
          ];
        },
      ),
      Check(
        group: 'Own foods',
        name: 'Delete the custom food',
        what: 'Entries that already used it keep working.',
        run: (ctx) async {
          final id = ctx.created['custom'];
          if (id == null) throw StateError('Run "Create a custom food" first.');
          final receipt = await ctx.client.ownFoods.deleteCustom(id);
          return ['deleted ${receipt.deleted}'];
        },
      ),

      // ---------------------------------------------------------------------
      Check(
        group: 'Goals',
        name: 'Calculate BMR and TDEE',
        what: 'Published equation. The four targets are nobody’s to invent yet.',
        run: (ctx) async {
          final body = await ctx.client.nutrition.calculate(
            age: 34,
            heightCm: TcDecimal.parse('178'),
            weightKg: TcDecimal.parse('82'),
            sex: 'male',
            activityLevel: 'moderate',
          );
          // bmr and tdee are {"value": …, "unit": …} objects, like every
          // other nutrient figure in this API.
          String figure(String key) {
            final node = body[key] as Map<String, Object?>?;
            return '${node?['value']} ${node?['unit']}';
          }

          final undecided = (body['undecided_fields'] as List<Object?>? ?? const [])
              .join(', ');
          return [
            'bmr ${figure('bmr')}',
            'tdee ${figure('tdee')}',
            'multiplier ${body['activity_multiplier']}',
            'formula ${body['formula_version']}',
            'null until decided: ${undecided.isEmpty ? 'none' : undecided}',
          ];
        },
      ),
      Check(
        group: 'Goals',
        name: 'Set a daily target',
        what: 'Applies from today forward. A past day can never be rewritten.',
        run: (ctx) async {
          final goal = await ctx.client.diary.setGoal(
            timezone: ctx.timezone,
            targets: {
              'energy': {'value': TcDecimal.parse('2200'), 'unit': 'kcal'},
              'protein': {'value': TcDecimal.parse('160'), 'unit': 'g'},
            },
          );
          return [
            'effective from ${goal.effectiveFrom}',
            'formula ${goal.formulaVersion}',
          ];
        },
      ),
      Check(
        group: 'Goals',
        name: 'The day now shows it',
        what: 'Goal, consumed and what remains — an exact subtraction.',
        run: (ctx) async {
          final day = await ctx.client.diary.day(ctx.today, timezone: ctx.timezone);
          return [
            'goal energy ${day.goalSnapshot?['energy']}',
            'consumed ${day.consumed['energy']?.value}',
            'remaining ${day.remaining?['energy']}',
          ];
        },
      ),

      // ---------------------------------------------------------------------
      Check(
        group: 'Session',
        name: 'Mint a device token',
        what: 'What your backend does so a phone can reach one user’s data.',
        needsBackend: true,
        run: (ctx) async {
          final session = await ctx.client.auth.createSession(
            externalId: ctx.externalId,
          );
          ctx.created['session'] = session.sessionToken;
          return [
            'token ${session.sessionToken.substring(0, 16)}…',
            'for ${session.externalId}, ${session.ttlSeconds}s',
            'type ${session.tokenType} — nothing in it to decode',
            'Copy it into Settings to try Device mode.',
          ];
        },
      ),
    ];

/// The day after a `YYYY-MM-DD` string.
String _tomorrow(String date) {
  final parsed = DateTime.parse(date).add(const Duration(days: 1));
  return '${parsed.year.toString().padLeft(4, '0')}-'
      '${parsed.month.toString().padLeft(2, '0')}-'
      '${parsed.day.toString().padLeft(2, '0')}';
}
