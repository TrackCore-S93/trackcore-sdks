import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:trackcore_scanner/trackcore_scanner.dart';

import 'connection.dart';
import 'probe_client.dart';

/// Type a food name and send the search.
class SearchPage extends StatefulWidget {
  /// Creates the search page.
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final TextEditingController _query = TextEditingController();
  ProbeResult? _result;
  bool _busy = false;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _scaffold(
      context,
      title: 'Search',
      children: [
        TextField(
          controller: _query,
          decoration: const InputDecoration(
            labelText: 'Food name',
            border: OutlineInputBorder(),
          ),
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _send(),
        ),
        const SizedBox(height: 12),
        FilledButton(onPressed: _busy ? null : _send, child: const Text('Search')),
        ResponseView(busy: _busy, result: _result),
      ],
    );
  }

  Future<void> _send() async {
    final query = _query.text.trim();
    if (query.isEmpty) return;
    final client = GatewayScope.of(context).client();
    await _run(
      () => client.send(
        'Search',
        'GET',
        '/v1/foods/search?q=${Uri.encodeQueryComponent(query)}',
      ),
    );
  }

  Future<void> _run(Future<ProbeResult> Function() call) async {
    setState(() => _busy = true);
    final result = await call();
    if (!mounted) return;
    setState(() {
      _result = result;
      _busy = false;
    });
  }
}

/// Type a barcode or read one with the camera.
class BarcodePage extends StatefulWidget {
  /// Creates the barcode page.
  const BarcodePage({super.key});

  @override
  State<BarcodePage> createState() => _BarcodePageState();
}

class _BarcodePageState extends State<BarcodePage> {
  final TextEditingController _code = TextEditingController();
  ProbeResult? _result;
  bool _busy = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _scaffold(
      context,
      title: 'Barcode',
      children: [
        TextField(
          controller: _code,
          decoration: const InputDecoration(
            labelText: 'Barcode',
            border: OutlineInputBorder(),
          ),
          keyboardType: TextInputType.number,
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            FilledButton(
              onPressed: _busy ? null : _lookup,
              child: const Text('Look up'),
            ),
            const SizedBox(width: 12),
            OutlinedButton.icon(
              onPressed: _busy ? null : _camera,
              icon: const Icon(Icons.photo_camera_outlined),
              label: const Text('Camera'),
            ),
          ],
        ),
        ResponseView(busy: _busy, result: _result),
      ],
    );
  }

  Future<void> _camera() async {
    final code = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (context) => const BarcodeCameraPage()),
    );
    if (!mounted || code == null || code.isEmpty) return;
    _code.text = code;
    await _lookup();
  }

  Future<void> _lookup() async {
    final code = _code.text.trim();
    if (code.isEmpty) return;
    final client = GatewayScope.of(context).client();
    setState(() => _busy = true);
    final result = await client.send(
      'Barcode',
      'GET',
      '/v1/foods/barcode/${Uri.encodeComponent(code)}',
    );
    if (!mounted) return;
    setState(() {
      _result = result;
      _busy = false;
    });
  }
}

/// Full-screen camera. Pops with the first product barcode it reads.
class BarcodeCameraPage extends StatefulWidget {
  /// Creates the camera page.
  const BarcodeCameraPage({super.key});

  @override
  State<BarcodeCameraPage> createState() => _BarcodeCameraPageState();
}

class _BarcodeCameraPageState extends State<BarcodeCameraPage> {
  final TrackCoreScanSession _session = TrackCoreScanSession();
  late final StreamSubscription<ScannedBarcode> _codes;

  @override
  void initState() {
    super.initState();
    _codes = _session.scan().listen(
      (barcode) {
        if (!mounted) return;
        Navigator.of(context).pop(barcode.code);
      },
      onError: (Object error) {
        if (!mounted) return;
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.toString())),
        );
      },
    );
  }

  @override
  void dispose() {
    unawaited(_codes.cancel());
    unawaited(_session.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Scan barcode')),
      body: TrackCoreBarcodeScanner(session: _session),
    );
  }
}

/// Type a food id and fetch that food.
class FoodPage extends StatefulWidget {
  /// Creates the food page.
  const FoodPage({super.key});

  @override
  State<FoodPage> createState() => _FoodPageState();
}

class _FoodPageState extends State<FoodPage> {
  final TextEditingController _id = TextEditingController();
  ProbeResult? _result;
  bool _busy = false;

  @override
  void dispose() {
    _id.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _scaffold(
      context,
      title: 'Food',
      children: [
        TextField(
          controller: _id,
          decoration: const InputDecoration(
            labelText: 'Food id',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        FilledButton(onPressed: _busy ? null : _send, child: const Text('Get food')),
        ResponseView(busy: _busy, result: _result),
      ],
    );
  }

  Future<void> _send() async {
    final id = _id.text.trim();
    if (id.isEmpty) return;
    final client = GatewayScope.of(context).client();
    setState(() => _busy = true);
    final result = await client.send(
      'Food',
      'GET',
      '/v1/foods/${Uri.encodeComponent(id)}',
    );
    if (!mounted) return;
    setState(() {
      _result = result;
      _busy = false;
    });
  }
}

/// Speak a food phrase. The phone turns it into text, then that text is searched.
class NlpPage extends StatefulWidget {
  /// Creates the NLP page.
  const NlpPage({super.key});

  @override
  State<NlpPage> createState() => _NlpPageState();
}

class _NlpPageState extends State<NlpPage> {
  final TextEditingController _text = TextEditingController();
  final SpeechToText _speech = SpeechToText();
  ProbeResult? _result;
  bool _busy = false;
  bool _listening = false;
  bool _searched = false;

  @override
  void dispose() {
    unawaited(_speech.stop());
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _scaffold(
      context,
      title: 'NLP',
      children: [
        Text(
          _listening
              ? 'Listening. The words appear here, then TrackCore searches them.'
              : 'Tap Speak. This phone turns your voice into text, then searches.',
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _text,
          decoration: const InputDecoration(
            labelText: 'Heard text',
            border: OutlineInputBorder(),
          ),
          minLines: 2,
          maxLines: 4,
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            FilledButton.icon(
              onPressed: _busy ? null : _toggleListen,
              icon: Icon(_listening ? Icons.stop : Icons.mic),
              label: Text(_listening ? 'Stop' : 'Speak'),
            ),
            const SizedBox(width: 12),
            OutlinedButton(
              onPressed: _busy ? null : _send,
              child: const Text('Search'),
            ),
          ],
        ),
        ResponseView(busy: _busy, result: _result),
      ],
    );
  }

  Future<void> _toggleListen() async {
    if (_listening) {
      await _speech.stop();
      if (mounted) setState(() => _listening = false);
      return;
    }
    final ready = await _speech.initialize(
      onError: (error) {
        if (!mounted) return;
        setState(() => _listening = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.errorMsg)),
        );
      },
      onStatus: (status) {
        if (!mounted) return;
        final listening = status == SpeechToText.listeningStatus;
        if (_listening != listening) setState(() => _listening = listening);
      },
    );
    if (!mounted) return;
    if (!ready) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Speech recognition is not available on this device.')),
      );
      return;
    }
    _searched = false;
    setState(() => _listening = true);
    await _speech.listen(
      onResult: (result) {
        if (!mounted) return;
        final words = result.recognizedWords;
        _text.value = TextEditingValue(
          text: words,
          selection: TextSelection.collapsed(offset: words.length),
        );
        setState(() {});
        if (result.finalResult) unawaited(_send(fromSpeech: true));
      },
      listenOptions: SpeechListenOptions(
        listenMode: ListenMode.search,
        partialResults: true,
        pauseFor: const Duration(seconds: 2),
        listenFor: const Duration(seconds: 30),
      ),
    );
  }

  Future<void> _send({bool fromSpeech = false}) async {
    final text = _text.text.trim();
    if (text.isEmpty || (fromSpeech && _searched)) return;
    _searched = true;
    if (_speech.isListening) unawaited(_speech.stop());
    final client = GatewayScope.of(context).client();
    setState(() {
      _busy = true;
      _listening = false;
    });
    final result = await client.nlp(text);
    if (!mounted) return;
    setState(() {
      _result = result;
      _busy = false;
    });
  }
}

/// Camera or gallery, then send the photo.
class PhotoPage extends StatefulWidget {
  /// Label photo.
  const PhotoPage.label({super.key})
      : title = 'Label',
        path = '/v1/label';

  /// Meal photo.
  const PhotoPage.food({super.key})
      : title = 'Food scan',
        path = '/v1/image/food';

  /// Fridge photo.
  const PhotoPage.fridge({super.key})
      : title = 'Fridge',
        path = '/v1/image/fridge';

  /// Screen title.
  final String title;

  /// Gateway path.
  final String path;

  @override
  State<PhotoPage> createState() => _PhotoPageState();
}

class _PhotoPageState extends State<PhotoPage> {
  final ImagePicker _picker = ImagePicker();
  Uint8List? _bytes;
  String _filename = 'photo.jpg';
  String _contentType = 'image/jpeg';
  ProbeResult? _result;
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    return _scaffold(
      context,
      title: widget.title,
      children: [
        Row(
          children: [
            FilledButton.icon(
              onPressed: _busy ? null : () => _pick(ImageSource.camera),
              icon: const Icon(Icons.photo_camera_outlined),
              label: const Text('Camera'),
            ),
            const SizedBox(width: 12),
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _pick(ImageSource.gallery),
              icon: const Icon(Icons.photo_library_outlined),
              label: const Text('Gallery'),
            ),
          ],
        ),
        if (bytes != null) ...[
          const SizedBox(height: 12),
          Text(_filename),
          const SizedBox(height: 8),
          Image.memory(bytes, height: 220, fit: BoxFit.contain),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _busy ? null : _send,
            child: const Text('Send'),
          ),
        ],
        ResponseView(busy: _busy, result: _result),
      ],
    );
  }

  Future<void> _pick(ImageSource source) async {
    try {
      final file = await _picker.pickImage(
        source: source,
        maxWidth: widget.path == '/v1/label' ? 2000 : 512,
        imageQuality: widget.path == '/v1/label' ? 90 : 85,
      );
      if (file == null || !mounted) return;
      final bytes = await file.readAsBytes();
      final name = file.name.trim().isEmpty ? 'photo.jpg' : file.name.trim();
      final type = file.mimeType ?? (name.toLowerCase().endsWith('.png') ? 'image/png' : 'image/jpeg');
      setState(() {
        _bytes = bytes;
        _filename = name;
        _contentType = type;
      });
    } on Exception catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _send() async {
    final bytes = _bytes;
    if (bytes == null) return;
    final client = GatewayScope.of(context).client();
    setState(() => _busy = true);
    final result = await client.photo(
      widget.title,
      widget.path,
      bytes,
      filename: _filename,
      contentType: _contentType,
    );
    if (!mounted) return;
    setState(() {
      _result = result;
      _busy = false;
    });
  }
}

Widget _scaffold(BuildContext context, {required String title, required List<Widget> children}) {
  return Scaffold(
    appBar: AppBar(title: Text(title)),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: children,
    ),
  );
}
