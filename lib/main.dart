import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'cocoa_classifier.dart';

void main() {
  runApp(const CocoaSightPlatformApp());
}

class CocoaSightPlatformApp extends StatelessWidget {
  const CocoaSightPlatformApp({super.key});

  @override
  Widget build(BuildContext context) {
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return const CupertinoApp(
        title: 'CocoaSight Officer',
        debugShowCheckedModeBanner: false,
        theme: CupertinoThemeData(
          primaryColor: Color(0xFFB4532A),
          scaffoldBackgroundColor: Color(0xFFF6F5F0),
          barBackgroundColor: Color(0xFF1C2522),
        ),
        home: OfficerCupertinoHome(),
      );
    }

    return MaterialApp(
      title: 'CocoaSight Farmer',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF276749),
          brightness: Brightness.light,
        ),
        scaffoldBackgroundColor: const Color(0xFFF6F8F4),
        useMaterial3: true,
      ),
      home: const FarmerMaterialHome(),
    );
  }
}

class _CocoaAdvice {
  const _CocoaAdvice({
    required this.title,
    required this.risk,
    required this.recommendation,
  });

  final String title;
  final String risk;
  final String recommendation;
}

const Map<String, _CocoaAdvice> _cocoaAdvice = {
  'black_pod_rot': _CocoaAdvice(
    title: 'Possible black pod symptoms',
    risk: 'HIGH CONCERN',
    recommendation:
        'Remove affected pods and dispose of them according to local extension guidance. Improve airflow around the tree and contact an agricultural extension officer about locally approved treatment.',
  ),
  'pod_borer': _CocoaAdvice(
    title: 'Possible pod borer damage',
    risk: 'PEST CONCERN',
    recommendation:
        'Inspect nearby pods and keep the farm clean. Ask an agricultural extension officer to confirm the cause and recommend locally approved control measures.',
  ),
  'healthy': _CocoaAdvice(
    title: 'No visible issue detected',
    risk: 'KEEP MONITORING',
    recommendation:
        'Continue routine field checks. A model result is only a screening aid and cannot confirm that a plant is disease-free.',
  ),
  'cocoa_tree': _CocoaAdvice(
    title: 'Cocoa tree detected',
    risk: 'TRY A CLOSER PHOTO',
    recommendation:
        'Move closer and photograph one pod or leaf to check for more specific signs.',
  ),
};

class _ScanSession extends ChangeNotifier {
  _ScanSession({required this.loadModel});

  final bool loadModel;
  final ImagePicker _picker = ImagePicker();
  CocoaClassifier? _classifier;
  XFile? image;
  CocoaPrediction? prediction;
  bool loading = true;
  bool scanning = false;
  bool _disposed = false;
  String? error;
  int latencyMs = 0;

  bool get isReady => _classifier != null;

  Future<void> initialize() async {
    if (!loadModel) {
      loading = false;
      notifyListeners();
      return;
    }

    try {
      final classifier = await CocoaClassifier.load();
      if (_disposed) {
        await classifier.close();
        return;
      }
      _classifier = classifier;
    } catch (exception) {
      if (!_disposed) error = exception.toString();
    } finally {
      if (!_disposed) {
        loading = false;
        notifyListeners();
      }
    }
  }

  Future<bool> selectImage(ImageSource source) async {
    if (scanning || _disposed) return false;
    try {
      final selected = await _picker.pickImage(
        source: source,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 85,
      );
      if (selected == null || _disposed) return false;
      image = selected;
      prediction = null;
      error = null;
      notifyListeners();
      return true;
    } catch (exception) {
      if (!_disposed) {
        error = 'Could not open the selected image: $exception';
        notifyListeners();
      }
      return false;
    }
  }

  Future<CocoaPrediction?> analyze() async {
    final selected = image;
    final classifier = _classifier;
    if (selected == null || classifier == null || scanning || _disposed) {
      return null;
    }

    scanning = true;
    prediction = null;
    error = null;
    notifyListeners();
    final stopwatch = Stopwatch()..start();

    try {
      final results = await classifier.classify(await selected.readAsBytes());
      if (_disposed) return null;
      if (results.isEmpty) {
        throw StateError('The model did not return any predictions.');
      }
      stopwatch.stop();
      latencyMs = stopwatch.elapsedMilliseconds;
      prediction = results.first;
      return prediction;
    } catch (exception) {
      if (!_disposed) error = 'Could not analyze the image: $exception';
      return null;
    } finally {
      if (!_disposed) {
        scanning = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    final classifier = _classifier;
    if (classifier != null) unawaited(classifier.close());
    super.dispose();
  }
}

class FarmerMaterialHome extends StatefulWidget {
  const FarmerMaterialHome({
    super.key,
    this.loadModel = true,
    this.loadSavedData = true,
  });

  final bool loadModel;
  final bool loadSavedData;

  @override
  State<FarmerMaterialHome> createState() => _FarmerMaterialHomeState();
}

class _FarmerMaterialHomeState extends State<FarmerMaterialHome> {
  static const int _maxHistoryRecords = 50;

  final TextEditingController _nameController =
      TextEditingController(text: 'Cocoa farmer');
  final TextEditingController _districtController = TextEditingController();
  int _tabIndex = 0;
  String _language = 'English';
  List<_FarmerScanRecord> _scans = [];
  String? _saveError;

  @override
  void initState() {
    super.initState();
    if (widget.loadSavedData) unawaited(_loadSavedData());
  }

  @override
  void dispose() {
    _nameController.dispose();
    _districtController.dispose();
    super.dispose();
  }

  Future<void> _loadSavedData() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final savedName = preferences.getString('profile_farmer_name');
      final savedDistrict = preferences.getString('profile_district');
      final savedLanguage = preferences.getString('profile_language');
      final savedScans = preferences.getStringList('scan_history') ?? [];
      const languageNames = {'en': 'English', 'tw': 'Twi', 'ee': 'Ewe'};
      const supportedLanguages = {'English', 'Twi', 'Ewe', 'Hausa'};
      final language = languageNames[savedLanguage] ??
          (supportedLanguages.contains(savedLanguage)
              ? savedLanguage!
              : 'English');
      final scans = savedScans.map((record) {
        final decoded = jsonDecode(record);
        if (decoded is! Map) {
          throw const FormatException('Invalid scan history record.');
        }
        return _FarmerScanRecord.fromJson(Map<String, dynamic>.from(decoded));
      }).toList();

      if (!mounted) return;
      setState(() {
        _nameController.text = savedName ?? 'Cocoa farmer';
        _districtController.text = savedDistrict ?? '';
        _language = language;
        _scans = scans;
      });
    } catch (exception) {
      if (!mounted) return;
      setState(() => _saveError = exception.toString());
    }
  }

  Future<void> _saveProfile() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _saveError = 'Enter a farmer name before saving.');
      return;
    }

    try {
      final preferences = await SharedPreferences.getInstance();
      final saved = await preferences.setString('profile_farmer_name', name) &&
          await preferences.setString(
            'profile_district',
            _districtController.text.trim(),
          ) &&
          await preferences.setString('profile_language', _language);
      if (!saved) throw StateError('The profile could not be saved.');
      if (!mounted) return;
      setState(() => _saveError = null);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Farm profile saved on this device.')),
      );
    } catch (exception) {
      if (!mounted) return;
      setState(() => _saveError = exception.toString());
    }
  }

  void _recordScan(CocoaPrediction prediction) {
    final record = _FarmerScanRecord(
      label: prediction.label,
      confidence: prediction.score * 100,
      scannedAt: DateTime.now(),
    );
    setState(() {
      _scans = [record, ..._scans].take(_maxHistoryRecords).toList();
    });
    unawaited(_persistScans());
  }

  Future<void> _persistScans() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final saved = await preferences.setStringList(
        'scan_history',
        _scans.map((record) => jsonEncode(record.toJson())).toList(),
      );
      if (!saved) throw StateError('Scan history could not be saved.');
    } catch (exception) {
      if (!mounted) return;
      setState(() => _saveError = exception.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    const titles = ['Pod Doctor', 'Water Guide', 'My Farm'];
    return Scaffold(
      appBar: AppBar(
        title: Text(titles[_tabIndex]),
        backgroundColor: const Color(0xFF315B3E),
        foregroundColor: Colors.white,
      ),
      body: IndexedStack(
        index: _tabIndex,
        children: [
          _FarmerScannerView(
            loadModel: widget.loadModel,
            onScanned: _recordScan,
          ),
          const _FarmerWaterAlertView(),
          _FarmerProfileView(
            nameController: _nameController,
            districtController: _districtController,
            language: _language,
            scans: _scans,
            error: _saveError,
            onLanguageChanged: (value) => setState(() => _language = value),
            onSave: _saveProfile,
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (index) => setState(() => _tabIndex = index),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.camera_alt_outlined),
            selectedIcon: Icon(Icons.camera_alt),
            label: 'Pod Doctor',
          ),
          NavigationDestination(
            icon: Icon(Icons.water_drop_outlined),
            selectedIcon: Icon(Icons.water_drop),
            label: 'Water Guide',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: 'My Farm',
          ),
        ],
      ),
    );
  }
}

class _FarmerScannerView extends StatefulWidget {
  const _FarmerScannerView({
    required this.loadModel,
    required this.onScanned,
  });

  final bool loadModel;
  final ValueChanged<CocoaPrediction> onScanned;

  @override
  State<_FarmerScannerView> createState() => _FarmerScannerViewState();
}

class _FarmerScannerViewState extends State<_FarmerScannerView> {
  late final _ScanSession _session = _ScanSession(loadModel: widget.loadModel);

  @override
  void initState() {
    super.initState();
    unawaited(_session.initialize());
  }

  @override
  void dispose() {
    _session.dispose();
    super.dispose();
  }

  Future<void> _analyze() async {
    final result = await _session.analyze();
    if (result != null) widget.onScanned(result);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _session,
      builder: (context, _) {
        final image = _session.image;
        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _ModelStatusCard(session: _session),
              const SizedBox(height: 14),
              Container(
                height: 220,
                decoration: BoxDecoration(
                  color: Colors.brown.shade50,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: const Color(0xFF2E7D32),
                    width: 1.5,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: image == null
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(20),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.add_a_photo_outlined, size: 38),
                              SizedBox(height: 8),
                              Text(
                                'Take or choose a clear photo of one cocoa pod or leaf.',
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                        ),
                      )
                    : Image.file(File(image.path), fit: BoxFit.cover),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _session.scanning
                          ? null
                          : () => _session.selectImage(ImageSource.camera),
                      icon: const Icon(Icons.camera_alt_outlined),
                      label: const Text('Snap Pod'),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _session.scanning
                          ? null
                          : () => _session.selectImage(ImageSource.gallery),
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('Gallery'),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: !_session.isReady ||
                        _session.image == null ||
                        _session.scanning
                    ? null
                    : _analyze,
                icon: _session.scanning
                    ? const SizedBox(
                        height: 18,
                        width: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.search),
                label: Text(_session.scanning ? 'Analyzing...' : 'Check photo'),
              ),
              if (_session.error != null) ...[
                const SizedBox(height: 12),
                _ErrorMessage(message: _session.error!),
              ],
              if (_session.prediction case final prediction?) ...[
                const SizedBox(height: 16),
                _PredictionCard(prediction: prediction),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _ModelStatusCard extends StatelessWidget {
  const _ModelStatusCard({required this.session});

  final _ScanSession session;

  @override
  Widget build(BuildContext context) {
    final icon = session.loading
        ? Icons.hourglass_top
        : session.isReady
            ? Icons.check_circle_outline
            : Icons.error_outline;
    final message = session.loading
        ? 'Preparing the offline cocoa checker...'
        : session.isReady
            ? 'Ready to check photos offline'
            : session.error ?? 'Model loading is disabled.';

    return Card(
      child: ListTile(
        leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
        title: const Text('On-device cocoa checker'),
        subtitle: Text(message),
      ),
    );
  }
}

class _PredictionCard extends StatelessWidget {
  const _PredictionCard({required this.prediction});

  final CocoaPrediction prediction;

  @override
  Widget build(BuildContext context) {
    final advice = _cocoaAdvice[prediction.label];
    final lowConfidence = prediction.isLowConfidence;
    return Card(
      color: lowConfidence ? Colors.orange.shade50 : Colors.green.shade50,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              lowConfidence
                  ? 'Photo unclear - try again'
                  : advice?.title ?? 'Model result',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 6),
            Text(
              'Confidence: ${(prediction.score * 100).toStringAsFixed(1)}%',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            if (!lowConfidence && advice != null) ...[
              const SizedBox(height: 10),
              Text(
                advice.risk,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.primary,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(advice.recommendation),
            ] else ...[
              const SizedBox(height: 8),
              const Text(
                'Move closer, use good daylight, and focus on one pod or leaf. '
                'Ask an extension officer to confirm concerns.',
              ),
            ],
            const SizedBox(height: 10),
            Text(
              'This model result is a screening aid, not a confirmed diagnosis.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _FarmerWaterAlertView extends StatefulWidget {
  const _FarmerWaterAlertView();

  @override
  State<_FarmerWaterAlertView> createState() => _FarmerWaterAlertViewState();
}

class _FarmerWaterAlertViewState extends State<_FarmerWaterAlertView> {
  double _moisture = 26;
  bool _virtualPumpOn = false;

  @override
  Widget build(BuildContext context) {
    final soilNeedsChecking = _moisture < 35;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          color:
              soilNeedsChecking ? Colors.orange.shade50 : Colors.green.shade50,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                Icon(
                  soilNeedsChecking
                      ? Icons.water_drop_outlined
                      : Icons.check_circle_outline,
                  size: 44,
                  color: soilNeedsChecking ? Colors.deepOrange : Colors.green,
                ),
                const SizedBox(height: 10),
                Text(
                  soilNeedsChecking
                      ? 'CHECK SOIL BEFORE WATERING'
                      : 'SIMULATED MOISTURE IS ABOVE THRESHOLD',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Use this manual estimate as a reminder only. Check soil near '
                  'the active roots and follow local agronomy advice.',
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Manual soil moisture estimate: ${_moisture.toInt()}%',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Slider(
                  value: _moisture,
                  min: 10,
                  max: 70,
                  divisions: 60,
                  label: '${_moisture.toInt()}%',
                  onChanged: (value) => setState(() => _moisture = value),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Virtual pump status'),
                  subtitle: Text(
                    _virtualPumpOn
                        ? 'Simulation: active'
                        : 'Simulation: standby',
                  ),
                  value: _virtualPumpOn,
                  onChanged: (value) => setState(() => _virtualPumpOn = value),
                ),
                const Text(
                  'Simulation only. This does not read sensors or control a real pump.',
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _FarmerProfileView extends StatelessWidget {
  const _FarmerProfileView({
    required this.nameController,
    required this.districtController,
    required this.language,
    required this.scans,
    required this.error,
    required this.onLanguageChanged,
    required this.onSave,
  });

  final TextEditingController nameController;
  final TextEditingController districtController;
  final String language;
  final List<_FarmerScanRecord> scans;
  final String? error;
  final ValueChanged<String> onLanguageChanged;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                TextField(
                  controller: nameController,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Farmer name',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.person_outline),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: districtController,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'District',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.location_on_outlined),
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: language,
                  decoration: const InputDecoration(
                    labelText: 'Voice guidance language',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'English', child: Text('English')),
                    DropdownMenuItem(value: 'Twi', child: Text('Twi')),
                    DropdownMenuItem(value: 'Ewe', child: Text('Ewe')),
                    DropdownMenuItem(value: 'Hausa', child: Text('Hausa')),
                  ],
                  onChanged: (value) {
                    if (value != null) onLanguageChanged(value);
                  },
                ),
                if (error != null) ...[
                  const SizedBox(height: 8),
                  _ErrorMessage(message: error!),
                ],
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: onSave,
                    icon: const Icon(Icons.save_outlined),
                    label: const Text('Save farm profile'),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        Text('Saved offline scans',
            style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        if (scans.isEmpty)
          const Card(
            child: ListTile(
              leading: Icon(Icons.history),
              title: Text('No scans saved yet.'),
            ),
          )
        else
          for (final scan in scans)
            Card(
              child: ListTile(
                leading: const CircleAvatar(child: Icon(Icons.eco_outlined)),
                title: Text(scan.label.replaceAll('_', ' ').toUpperCase()),
                subtitle:
                    Text(scan.scannedAt.toLocal().toString().split('.').first),
                trailing: Text('${scan.confidence.toStringAsFixed(1)}%'),
              ),
            ),
        const SizedBox(height: 8),
        const Text('Profile and scan history are stored on this device.'),
      ],
    );
  }
}

class OfficerCupertinoHome extends StatefulWidget {
  const OfficerCupertinoHome({super.key, this.loadModel = true});

  final bool loadModel;

  @override
  State<OfficerCupertinoHome> createState() => _OfficerCupertinoHomeState();
}

class _OfficerCupertinoHomeState extends State<OfficerCupertinoHome> {
  final List<_AuditRecord> _audits = [];

  void _recordAudit(CocoaPrediction prediction, int latencyMs) {
    setState(() {
      _audits.insert(
        0,
        _AuditRecord(
          label: prediction.label,
          confidence: prediction.score * 100,
          latencyMs: latencyMs,
          inspectedAt: DateTime.now(),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return CupertinoTabScaffold(
      tabBar: CupertinoTabBar(
        activeColor: Color(0xFFB4532A),
        items: [
          BottomNavigationBarItem(
            icon: Icon(CupertinoIcons.viewfinder),
            label: 'Field Audit',
          ),
          BottomNavigationBarItem(
            icon: Icon(CupertinoIcons.drop),
            label: 'Water Model',
          ),
          BottomNavigationBarItem(
            icon: Icon(CupertinoIcons.list_bullet),
            label: 'District Log',
          ),
        ],
      ),
      tabBuilder: (context, index) {
        if (index == 0) {
          return _OfficerAuditTab(
            loadModel: widget.loadModel,
            onAuditLogged: _recordAudit,
          );
        }
        if (index == 1) return const _OfficerWaterModelTab();
        return _OfficerDistrictLogTab(audits: _audits);
      },
    );
  }
}

class _OfficerAuditTab extends StatefulWidget {
  const _OfficerAuditTab({
    required this.loadModel,
    required this.onAuditLogged,
  });

  final bool loadModel;
  final void Function(CocoaPrediction, int) onAuditLogged;

  @override
  State<_OfficerAuditTab> createState() => _OfficerAuditTabState();
}

class _OfficerAuditTabState extends State<_OfficerAuditTab> {
  late final _ScanSession _session = _ScanSession(loadModel: widget.loadModel);

  @override
  void initState() {
    super.initState();
    unawaited(_session.initialize());
  }

  @override
  void dispose() {
    _session.dispose();
    super.dispose();
  }

  Future<void> _audit(ImageSource source) async {
    if (!await _session.selectImage(source) || !mounted) return;
    final result = await _session.analyze();
    if (result != null) {
      widget.onAuditLogged(result, _session.latencyMs);
    }
  }

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      navigationBar: const CupertinoNavigationBar(
        middle: Text('COCOBOD Field Audit',
            style: TextStyle(color: CupertinoColors.white)),
        backgroundColor: Color(0xFF1C2522),
      ),
      child: SafeArea(
        child: AnimatedBuilder(
          animation: _session,
          builder: (context, _) {
            final image = _session.image;
            final prediction = _session.prediction;
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Container(
                  height: 220,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: CupertinoColors.systemGrey5,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: image == null
                      ? const Center(
                          child: Text(
                            'Capture or select a clear pod or leaf photo.',
                            textAlign: TextAlign.center,
                          ),
                        )
                      : Image.file(File(image.path), fit: BoxFit.cover),
                ),
                const SizedBox(height: 12),
                Text(
                  _session.loading
                      ? 'Loading the on-device model...'
                      : _session.isReady
                          ? 'Offline model ready'
                          : _session.error ?? 'Model is unavailable.',
                  style: const TextStyle(color: CupertinoColors.secondaryLabel),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: CupertinoButton.filled(
                        onPressed: _session.scanning
                            ? null
                            : () => _audit(ImageSource.camera),
                        child: const Text('Camera audit'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: CupertinoButton(
                        color: const Color(0xFF1C2522),
                        onPressed: _session.scanning
                            ? null
                            : () => _audit(ImageSource.gallery),
                        child: const Text('Photo library'),
                      ),
                    ),
                  ],
                ),
                if (_session.error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _session.error!,
                    style: const TextStyle(color: CupertinoColors.systemRed),
                  ),
                ],
                if (prediction != null) ...[
                  const SizedBox(height: 16),
                  _OfficerPredictionCard(
                    prediction: prediction,
                    latencyMs: _session.latencyMs,
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _OfficerPredictionCard extends StatelessWidget {
  const _OfficerPredictionCard({
    required this.prediction,
    required this.latencyMs,
  });

  final CocoaPrediction prediction;
  final int latencyMs;

  @override
  Widget build(BuildContext context) {
    final advice = _cocoaAdvice[prediction.label];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: CupertinoColors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFB4532A)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (advice != null)
            Text(
              advice.risk,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: Color(0xFFB4532A),
              ),
            ),
          const SizedBox(height: 4),
          Text(
            prediction.isLowConfidence
                ? 'Low-confidence image'
                : advice?.title ?? 'Model result',
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Text(
            'Confidence: ${(prediction.score * 100).toStringAsFixed(1)}%  -  '
            'Latency: $latencyMs ms',
          ),
          const SizedBox(height: 10),
          Text(
            prediction.isLowConfidence
                ? 'Capture a closer image in good light and seek confirmation if concerned.'
                : advice?.recommendation ?? 'Seek local extension guidance.',
          ),
          const SizedBox(height: 8),
          const Text(
            'A model result is a screening aid, not a confirmed diagnosis.',
            style: TextStyle(
              fontSize: 12,
              color: CupertinoColors.secondaryLabel,
            ),
          ),
        ],
      ),
    );
  }
}

class _OfficerWaterModelTab extends StatefulWidget {
  const _OfficerWaterModelTab();

  @override
  State<_OfficerWaterModelTab> createState() => _OfficerWaterModelTabState();
}

class _OfficerWaterModelTabState extends State<_OfficerWaterModelTab> {
  double _moisture = 24;
  double _temperature = 34;
  double _acres = 5;

  @override
  Widget build(BuildContext context) {
    final deficit = (35 - _moisture).clamp(0.0, 50.0);
    final litersPerTree =
        deficit > 0 ? deficit * 0.45 + (_temperature > 32 ? 2 : 0) : 0.0;
    final totalLiters = litersPerTree * 450 * _acres;

    return CupertinoPageScaffold(
      navigationBar: const CupertinoNavigationBar(
        middle: Text(
          'Water Estimate',
          style: TextStyle(color: CupertinoColors.white),
        ),
        backgroundColor: Color(0xFF1C2522),
      ),
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Illustrative estimate only - use field measurements and local agronomy guidance.',
              style: TextStyle(color: CupertinoColors.secondaryLabel),
            ),
            const SizedBox(height: 16),
            Text('Manual soil moisture: ${_moisture.toStringAsFixed(1)}%'),
            CupertinoSlider(
              value: _moisture,
              min: 10,
              max: 60,
              onChanged: (value) => setState(() => _moisture = value),
            ),
            Text('Ambient temperature: ${_temperature.toStringAsFixed(1)} C'),
            CupertinoSlider(
              value: _temperature,
              min: 22,
              max: 40,
              onChanged: (value) => setState(() => _temperature = value),
            ),
            Text('Inspection block: ${_acres.toStringAsFixed(1)} acres'),
            CupertinoSlider(
              value: _acres,
              min: 1,
              max: 20,
              onChanged: (value) => setState(() => _acres = value),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: CupertinoColors.white,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Illustrative irrigation estimate',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Per tree: ${litersPerTree.toStringAsFixed(2)} L',
                  ),
                  Text(
                    'Block total: ${totalLiters.toStringAsFixed(0)} L',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFFB4532A),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OfficerDistrictLogTab extends StatelessWidget {
  const _OfficerDistrictLogTab({required this.audits});

  final List<_AuditRecord> audits;

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      navigationBar: const CupertinoNavigationBar(
        middle: Text(
          'District Audit Log',
          style: TextStyle(color: CupertinoColors.white),
        ),
        backgroundColor: Color(0xFF1C2522),
      ),
      child: SafeArea(
        child: audits.isEmpty
            ? const Center(child: Text('No field audits recorded yet.'))
            : ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: audits.length,
                separatorBuilder: (context, index) =>
                    const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final audit = audits[index];
                  return Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: CupertinoColors.white,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          audit.label.replaceAll('_', ' ').toUpperCase(),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          '${audit.confidence.toStringAsFixed(1)}% confidence'
                          ' - ${audit.latencyMs} ms',
                        ),
                        Text(audit.inspectedAt.toLocal().toString()),
                      ],
                    ),
                  );
                },
              ),
      ),
    );
  }
}

class _FarmerScanRecord {
  const _FarmerScanRecord({
    required this.label,
    required this.confidence,
    required this.scannedAt,
  });

  final String label;
  final double confidence;
  final DateTime scannedAt;

  Map<String, Object> toJson() => {
        'label': label,
        'confidence': confidence,
        'scannedAt': scannedAt.toIso8601String(),
      };

  factory _FarmerScanRecord.fromJson(Map<String, dynamic> json) {
    final label = json['label'];
    final confidence = json['confidence'];
    final scannedAt = json['scannedAt'];
    final date = scannedAt is String ? DateTime.tryParse(scannedAt) : null;
    if (label is! String ||
        confidence is! num ||
        !confidence.isFinite ||
        confidence < 0 ||
        confidence > 100 ||
        date == null) {
      throw const FormatException('Invalid scan history record.');
    }
    return _FarmerScanRecord(
      label: label,
      confidence: confidence.toDouble(),
      scannedAt: date,
    );
  }
}

class _AuditRecord {
  const _AuditRecord({
    required this.label,
    required this.confidence,
    required this.latencyMs,
    required this.inspectedAt,
  });

  final String label;
  final double confidence;
  final int latencyMs;
  final DateTime inspectedAt;
}

class _ErrorMessage extends StatelessWidget {
  const _ErrorMessage({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Text(
      message,
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    );
  }
}
