import 'package:flutter/material.dart';

import 'connection.dart';
import 'pages.dart';

const String _baseUrl = String.fromEnvironment(
  'TRACKCORE_BASE_URL',
  defaultValue: 'https://api.trackcore.app',
);
const String _apiKey = String.fromEnvironment('TRACKCORE_API_KEY');

void main() => runApp(const TrackCoreTestApp());

/// The app you use to try each TrackCore service.
class TrackCoreTestApp extends StatelessWidget {
  /// Creates the app.
  const TrackCoreTestApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TrackCore',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF2E7D32),
        useMaterial3: true,
      ),
      home: const HomePage(),
    );
  }
}

/// Gateway, API key, and the list of services.
class HomePage extends StatefulWidget {
  /// Creates the home page.
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final TextEditingController _base = TextEditingController(text: _baseUrl);
  late final TextEditingController _key = TextEditingController(text: _apiKey);

  @override
  void dispose() {
    _base.dispose();
    _key.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('TrackCore')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _base,
            decoration: const InputDecoration(
              labelText: 'Gateway',
              border: OutlineInputBorder(),
            ),
            keyboardType: TextInputType.url,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _key,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'API key',
              hintText: 'tc_sk_live_…',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 20),
          _tile(context, 'Search', 'Type a food name', const SearchPage()),
          _tile(context, 'Barcode', 'Type a code or open the camera', const BarcodePage()),
          _tile(context, 'Food', 'Type a food id', const FoodPage()),
          _tile(context, 'NLP', 'Speak, then it searches', const NlpPage()),
          _tile(context, 'Label', 'Camera or gallery', const PhotoPage.label()),
          _tile(context, 'Food scan', 'Camera or gallery', const PhotoPage.food()),
          _tile(context, 'Fridge', 'Camera or gallery', const PhotoPage.fridge()),
        ],
      ),
    );
  }

  Widget _tile(BuildContext context, String title, String subtitle, Widget page) {
    return Card(
      child: ListTile(
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (context) => GatewayScope(
                baseUrl: _base,
                apiKey: _key,
                child: page,
              ),
            ),
          );
        },
      ),
    );
  }
}
