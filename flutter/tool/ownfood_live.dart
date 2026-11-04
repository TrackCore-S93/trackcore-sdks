// Probes the own-food surface against a live gateway. Not a test: a probe.
import 'dart:io';

import 'package:trackcore/trackcore.dart';

Future<void> main() async {
  final client = TrackCoreClient.serverSideSecret(
    secretKey: Platform.environment['SK']!,
    baseUrl: Uri.parse(Platform.environment['TRACKCORE_BASE_URL']!),
    iUnderstandThisKeyMustNeverShipInAnAppBinary: true,
  );
  client.setUser('dartown');

  final custom = await client.ownFoods.createCustom(
    name: "Dart oat bar",
    servings: [
      CustomServing(
        description: '1 bar',
        baseQuantity: TcDecimal.parse('1'),
        metricAmount: TcDecimal.parse('55.0'),
        metricUnit: 'g',
        nutrition: {
          'energy': {'value': TcDecimal.parse('210'), 'unit': 'kcal'},
          'protein': {'value': TcDecimal.parse('4.250'), 'unit': 'g'},
          'carbohydrate': {
            'value': TcDecimal.parse('28.50'),
            'unit': 'g',
            'basis': 'total',
          },
          'vitamin_d': null,
        },
      ),
    ],
  );
  stdout.writeln('  custom   -> ${custom.foodId} | ${custom.name}');
  final serving = custom.servings.first;
  stdout.writeln('    protein ${serving.nutrition['protein']?.value} '
      '(sent 4.250) | vitamin_d null: '
      '${serving.nutrition.contains('vitamin_d') && serving.nutrition['vitamin_d'] == null}');

  final recipe = await client.ownFoods.createRecipe(
    name: 'Dart flapjack tray',
    recipeServings: TcDecimal.parse('2'),
    ingredients: [
      RecipeIngredient(
        foodId: custom.foodId,
        servingId: serving.servingId,
        quantity: TcDecimal.parse('4'),
      ),
    ],
  );
  final perServing = recipe.servings.first.nutrition;
  stdout.writeln('  recipe   -> ${recipe.foodId} | energy '
      '${perServing['energy']?.value} (expected 210*4/2 = 420) '
      '| nutrients ${perServing.length} | quality ${recipe.dataQuality}');

  final gone = await client.ownFoods.deleteCustom(custom.foodId);
  stdout.writeln('  delete   -> ${gone.deleted}');

  client.close();
}
