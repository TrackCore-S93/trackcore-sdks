// A one-screen Flutter app over the TrackCore SDK core.
//
//   cd example/flutter_app
//   flutter create .          # fills in the ios/ android/ web/ folders
//   flutter run --dart-define=TRACKCORE_PUBLISHABLE_KEY=tc_pk_test_… \
//                --dart-define=TRACKCORE_BASE_URL=http://127.0.0.1:9912
//
// On an Android emulator the host is 10.0.2.2, not 127.0.0.1.
//
// What it demonstrates: search with a debounce, pick a food, pick a portion
// from the food's own serving list, and read the nutrition — with no
// client-side arithmetic anywhere, which is the point.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:trackcore/trackcore.dart';

const String _publishableKey =
    String.fromEnvironment('TRACKCORE_PUBLISHABLE_KEY');
const String _baseUrl = String.fromEnvironment(
  'TRACKCORE_BASE_URL',
  defaultValue: 'https://api.trackcore.app',
);

void main() => runApp(const TrackCoreExampleApp());

/// The example application.
class TrackCoreExampleApp extends StatelessWidget {
  /// Creates the app.
  const TrackCoreExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    final seed = const Color(0xFF2E7D32);
    return MaterialApp(
      title: 'TrackCore example',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: seed),
      darkTheme: ThemeData(colorSchemeSeed: seed, brightness: Brightness.dark),
      home: const FoodSearchScreen(),
    );
  }
}

/// Search for a food, then read one.
class FoodSearchScreen extends StatefulWidget {
  /// Creates the screen.
  const FoodSearchScreen({super.key});

  @override
  State<FoodSearchScreen> createState() => _FoodSearchScreenState();
}

class _FoodSearchScreenState extends State<FoodSearchScreen> {
  // One client for the life of the screen. Rebuilding it per keystroke would
  // throw away the connection pool and the revalidating cache.
  late final TrackCoreClient _client;
  final TextEditingController _query = TextEditingController();
  Timer? _debounce;

  List<Food> _results = const [];
  String? _failure;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _client = TrackCoreClient.publishable(
      // A publishable key is the only kind this constructor accepts, and on
      // iOS, Android and web it is the only kind the SDK accepts at all.
      publishableKey: _publishableKey.isEmpty
          ? 'tc_pk_test_${'a' * 40}'
          : _publishableKey,
      baseUrl: Uri.parse(_baseUrl),
    );
    _query.addListener(_onQueryChanged);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query
      ..removeListener(_onQueryChanged)
      ..dispose();
    _client.close();
    super.dispose();
  }

  void _onQueryChanged() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), _search);
  }

  Future<void> _search() async {
    final text = _query.text.trim();
    if (text.runes.length < TrackCoreFoodsApi.minQueryLength) {
      setState(() {
        _results = const [];
        _failure = null;
        _loading = false;
      });
      return;
    }

    setState(() {
      _loading = true;
      _failure = null;
    });

    try {
      final page = await _client.foods.search(text, pageSize: 20);
      if (!mounted) return;
      setState(() {
        _results = page.results;
        _loading = false;
      });
    } on TrackCoreException catch (error) {
      if (!mounted) return;
      setState(() {
        _failure = _describe(error);
        _results = const [];
        _loading = false;
      });
    }
  }

  // Switch on the typed code, never on the message. The message is for a
  // developer; these are for a person.
  String _describe(TrackCoreException error) => switch (error) {
        TrackCoreApiException(code: TrackCoreErrorCode.capabilityMaintenance) =>
          'Food search is temporarily unavailable. Please try again shortly.',
        TrackCoreApiException(code: TrackCoreErrorCode.upstreamUnavailable) =>
          'We could not reach the food database. Please try again.',
        TrackCoreApiException(code: TrackCoreErrorCode.rateLimited) =>
          'Too many searches at once. Give it a moment.',
        TrackCoreApiException(isAuthenticationFailure: true) =>
          'This app is not configured with a valid TrackCore key.',
        TrackCoreTransportException() =>
          'No connection. TrackCore needs the network.',
        _ => 'Something went wrong. Please try again.',
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('TrackCore')),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: TextField(
                controller: _query,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  labelText: 'Search foods',
                  hintText: 'apple',
                  prefixIcon: const Icon(Icons.search),
                  border: const OutlineInputBorder(),
                  suffixIcon: _loading
                      ? const Padding(
                          padding: EdgeInsets.all(12),
                          child: SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      : null,
                ),
              ),
            ),
            if (_failure != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  _failure!,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
            Expanded(
              child: ListView.separated(
                itemCount: _results.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final food = _results[index];
                  final energy =
                      food.servings.firstOrNull?.nutrition['energy'];
                  return ListTile(
                    title: Text(food.name),
                    subtitle: Text([
                      if (food.brand != null) food.brand!,
                      '${food.servings.length} portions',
                      if (!food.isLoggable) 'incomplete data',
                    ].join(' · ')),
                    trailing: energy == null
                        ? null
                        : Text('${energy.value} ${energy.rawUnit}'),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => FoodDetailScreen(
                          client: _client,
                          foodId: food.foodId,
                          name: food.name,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One food, with a portion picker.
class FoodDetailScreen extends StatefulWidget {
  /// Creates the screen.
  const FoodDetailScreen({
    required this.client,
    required this.foodId,
    required this.name,
    super.key,
  });

  /// The client to read through. Owned by the caller, not closed here.
  final TrackCoreClient client;

  /// The food to read.
  final String foodId;

  /// The name to show while it loads.
  final String name;

  @override
  State<FoodDetailScreen> createState() => _FoodDetailScreenState();
}

class _FoodDetailScreenState extends State<FoodDetailScreen> {
  Food? _food;
  String? _selectedServingId;
  String? _failure;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final food = await widget.client.foods.get(widget.foodId);
      if (!mounted) return;
      setState(() {
        _food = food;
        _selectedServingId = food.defaultServing?.servingId;
      });
    } on TrackCoreApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _failure = error.code == TrackCoreErrorCode.foodGone
            // The one code that justifies dropping a cached or favourited id.
            ? 'This food is no longer available from its source.'
            : 'Could not load this food.';
      });
    } on TrackCoreException {
      if (!mounted) return;
      setState(() => _failure = 'Could not load this food.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final food = _food;
    return Scaffold(
      appBar: AppBar(title: Text(food?.name ?? widget.name)),
      body: SafeArea(
        child: switch ((food, _failure)) {
          (_, final String failure) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(failure, textAlign: TextAlign.center),
              ),
            ),
          (null, _) => const Center(child: CircularProgressIndicator()),
          (final Food loaded, _) => _FoodBody(
              food: loaded,
              selectedServingId: _selectedServingId,
              // Changing the portion is a *selection*, not a multiplication.
              // Every serving arrived with the food (DM-S1) and each carries
              // its own complete, server-computed nutrition, so nothing here
              // can lose a nutrient the way `grounds` lost 12 of 19.
              onServingSelected: (id) =>
                  setState(() => _selectedServingId = id),
            ),
        },
      ),
    );
  }
}

class _FoodBody extends StatelessWidget {
  const _FoodBody({
    required this.food,
    required this.selectedServingId,
    required this.onServingSelected,
  });

  final Food food;
  final String? selectedServingId;
  final ValueChanged<String> onServingSelected;

  @override
  Widget build(BuildContext context) {
    final serving = selectedServingId == null
        ? food.defaultServing
        : food.servingById(selectedServingId!);

    return LayoutBuilder(
      builder: (context, constraints) {
        // Side by side where there is room, stacked on a phone.
        final wide = constraints.maxWidth >= 720;
        final portions = _PortionPicker(
          food: food,
          selectedServingId: serving?.servingId,
          onServingSelected: onServingSelected,
        );
        final nutrition = serving == null
            ? const Center(child: Text('This food has no usable portions.'))
            : _NutritionTable(serving: serving);

        if (!wide) {
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [portions, const SizedBox(height: 24), nutrition],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: portions,
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: nutrition,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _PortionPicker extends StatelessWidget {
  const _PortionPicker({
    required this.food,
    required this.selectedServingId,
    required this.onServingSelected,
  });

  final Food food;
  final String? selectedServingId;
  final ValueChanged<String> onServingSelected;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Portion', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final serving in food.servings)
              ChoiceChip(
                label: Text(serving.description),
                selected: serving.servingId == selectedServingId,
                onSelected: (_) => onServingSelected(serving.servingId),
              ),
          ],
        ),
      ],
    );
  }
}

class _NutritionTable extends StatelessWidget {
  const _NutritionTable({required this.serving});

  final Serving serving;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(serving.description, style: theme.textTheme.titleMedium),
        if (serving.metricAmount != null)
          Text(
            '${serving.metricAmount} ${serving.metricUnit?.wireName ?? ""}'.trim(),
            style: theme.textTheme.bodySmall,
          ),
        const SizedBox(height: 12),
        for (final code in serving.nutrition.codes)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Expanded(child: Text(_label(code))),
                Builder(
                  builder: (context) {
                    final value = serving.nutrition[code];
                    // A nutrient nobody supplied is not zero (DM-N2). Showing
                    // "0 g" here would be a lie about the food.
                    if (value == null) {
                      return Text(
                        'not supplied',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.disabledColor,
                        ),
                      );
                    }
                    // `value.value` is a TcDecimal. Printing it gives the
                    // digits the server sent; there is no double anywhere on
                    // this path.
                    return Text('${value.value} ${value.rawUnit}');
                  },
                ),
              ],
            ),
          ),
      ],
    );
  }

  static String _label(String code) => code
      .split('_')
      .map((part) => part.isEmpty
          ? part
          : '${part[0].toUpperCase()}${part.substring(1)}')
      .join(' ');
}
