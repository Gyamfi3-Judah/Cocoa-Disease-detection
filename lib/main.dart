import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'cocoa_classifier.dart';

void main() {
  runApp(const CocoaSightApp());
}

class CocoaSightApp extends StatelessWidget {
  const CocoaSightApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CocoaSight',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF276749),
          brightness: Brightness.light,
        ),
        scaffoldBackgroundColor: const Color(0xFFF6F8F4),
        useMaterial3: true,
      ),
      home: const CocoaSightHome(),
    );
  }
}

class CocoaSightHome extends StatefulWidget {
  const CocoaSightHome({
    super.key,
    this.loadModel = true,
    this.loadSavedData = true,
  });

  final bool loadModel;
  final bool loadSavedData;

  @override
  State<CocoaSightHome> createState() => _CocoaSightHomeState();
}

class _CocoaSightHomeState extends State<CocoaSightHome> {
  static const int _maxHistoryRecords = 50;
  static const double _treesPerAcre = 450;

  final ImagePicker _imagePicker = ImagePicker();
  final TextEditingController _farmerNameController = TextEditingController();
  final TextEditingController _districtController = TextEditingController();
  final TextEditingController _farmAcresController =
      TextEditingController(text: '1');
  String _language = 'en';
  int _selectedPage = 0;
  String _soilCondition = 'dry';
  bool _recentRain = false;
  double _soilMoisture = 28;
  double _temperature = 33;
  String _treeStage = 'young';
  bool _pumpActive = false;
  String _farmerName = 'Cocoa farmer';
  String _district = '';
  double _farmAcres = 1;
  bool _modelLoading = true;
  bool _isScanning = false;
  CocoaClassifier? _classifier;
  XFile? _selectedImage;
  List<CocoaPrediction>? _predictions;
  List<_ScanRecord> _scanHistory = [];
  String? _modelError;
  String? _scanError;
  String? _persistenceError;
  Future<SharedPreferences>? _preferencesFuture;

  @override
  void initState() {
    super.initState();
    _pumpActive = _soilMoisture < _moistureThreshold - 5;
    if (widget.loadModel) {
      _loadModel();
    } else {
      _modelLoading = false;
    }
    if (widget.loadSavedData) {
      unawaited(_loadSavedData());
    }
  }

  @override
  void dispose() {
    final classifier = _classifier;
    if (classifier != null) unawaited(classifier.close());
    _farmerNameController.dispose();
    _districtController.dispose();
    _farmAcresController.dispose();
    super.dispose();
  }

  Future<SharedPreferences> get _preferences =>
      _preferencesFuture ??= SharedPreferences.getInstance();

  Future<void> _loadSavedData() async {
    try {
      final preferences = await _preferences;
      final savedLanguage = preferences.getString('profile_language');
      final savedHistory = preferences.getStringList('scan_history') ?? [];
      final history = savedHistory.map((entry) {
        final decoded = jsonDecode(entry);
        if (decoded is! Map) {
          throw const FormatException('Invalid scan history record.');
        }
        return _ScanRecord.fromJson(Map<String, dynamic>.from(decoded));
      }).toList(growable: true);
      final savedAcres = preferences.getDouble('profile_farm_acres') ?? 1;

      if (!savedAcres.isFinite || savedAcres <= 0) {
        throw const FormatException('Saved farm acreage is invalid.');
      }

      if (!mounted) return;
      setState(() {
        _farmerName =
            preferences.getString('profile_farmer_name') ?? 'Cocoa farmer';
        _district = preferences.getString('profile_district') ?? '';
        _farmAcres = savedAcres;
        if (savedLanguage != null && _translations.containsKey(savedLanguage)) {
          _language = savedLanguage;
        }
        _farmerNameController.text = _farmerName;
        _districtController.text = _district;
        _farmAcresController.text = _farmAcres.toString();
        _scanHistory = history;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _persistenceError = error.toString());
    }
  }

  Future<void> _persistFailure(Object error) async {
    if (!mounted) return;
    setState(() => _persistenceError = error.toString());
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Could not save offline data: $error')),
    );
  }

  Future<void> _saveProfile() async {
    final name = _farmerNameController.text.trim();
    final acres = double.tryParse(_farmAcresController.text.trim());
    if (name.isEmpty || acres == null || !acres.isFinite || acres <= 0) {
      setState(() {
        _persistenceError =
            'Enter a farmer name and a valid farm size greater than zero.';
      });
      return;
    }

    final district = _districtController.text.trim();
    setState(() {
      _farmerName = name;
      _district = district;
      _farmAcres = acres;
      _persistenceError = null;
    });

    try {
      final preferences = await _preferences;
      final saved = await preferences.setString('profile_farmer_name', name) &&
          await preferences.setString('profile_district', district) &&
          await preferences.setDouble('profile_farm_acres', acres) &&
          await preferences.setString('profile_language', _language);
      if (!saved) throw StateError('The profile could not be saved.');
    } catch (error) {
      await _persistFailure(error);
    }
  }

  Future<void> _setLanguage(String language) async {
    setState(() => _language = language);
    try {
      final preferences = await _preferences;
      if (!await preferences.setString('profile_language', language)) {
        throw StateError('The language preference could not be saved.');
      }
    } catch (error) {
      await _persistFailure(error);
    }
  }

  Future<void> _recordScan(CocoaPrediction prediction) async {
    final record = _ScanRecord(
      label: prediction.label,
      confidence: prediction.score * 100,
      scannedAt: DateTime.now(),
    );
    final updatedHistory = [record, ..._scanHistory]
        .take(_maxHistoryRecords)
        .toList(growable: false);
    setState(() {
      _scanHistory = updatedHistory;
      _persistenceError = null;
    });

    try {
      final preferences = await _preferences;
      final saved = await preferences.setStringList(
        'scan_history',
        updatedHistory.map((entry) => jsonEncode(entry.toJson())).toList(),
      );
      if (!saved) throw StateError('The scan history could not be saved.');
    } catch (error) {
      await _persistFailure(error);
    }
  }

  Future<void> _clearHistory() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear scan history?'),
        content: const Text('This removes saved scan records from this phone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear history'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() {
      _scanHistory = [];
      _persistenceError = null;
    });
    try {
      final preferences = await _preferences;
      if (!await preferences.remove('scan_history')) {
        throw StateError('The scan history could not be cleared.');
      }
    } catch (error) {
      await _persistFailure(error);
    }
  }

  double get _moistureThreshold => _treeStage == 'young' ? 35 : 25;

  void _updateSimulator({double? soilMoisture, double? temperature}) {
    setState(() {
      if (soilMoisture != null) _soilMoisture = soilMoisture;
      if (temperature != null) _temperature = temperature;
      if (_soilMoisture < _moistureThreshold - 5) {
        _pumpActive = true;
      } else if (_soilMoisture >= _moistureThreshold) {
        _pumpActive = false;
      }
    });
  }

  Future<void> _loadModel() async {
    try {
      final classifier = await CocoaClassifier.load();
      if (!mounted) {
        await classifier.close();
        return;
      }
      setState(() {
        _classifier = classifier;
        _modelLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _modelError = error.toString();
        _modelLoading = false;
      });
    }
  }

  Future<void> _selectImage(ImageSource source) async {
    try {
      final image = await _imagePicker.pickImage(
        source: source,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 85,
      );
      if (image == null || !mounted) return;
      setState(() {
        _selectedImage = image;
        _predictions = null;
        _scanError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _scanError = error.toString());
    }
  }

  Future<void> _scanSelectedImage() async {
    final image = _selectedImage;
    final classifier = _classifier;
    if (image == null || classifier == null || _isScanning) return;

    setState(() {
      _isScanning = true;
      _scanError = null;
      _predictions = null;
    });

    try {
      final predictions = await classifier.classify(await image.readAsBytes());
      if (!mounted) return;
      setState(() => _predictions = predictions);
      if (predictions.isNotEmpty) await _recordScan(predictions.first);
    } catch (error) {
      if (!mounted) return;
      setState(() => _scanError = error.toString());
    } finally {
      if (mounted) setState(() => _isScanning = false);
    }
  }

  String _text(String key) =>
      _translations[_language]?[key] ?? _translations['en']![key]!;

  String get _advisoryKey {
    if (_soilCondition == 'wet') return 'adviceWet';
    if (_soilCondition == 'moist') return 'adviceMoist';
    return _recentRain ? 'adviceDryRain' : 'adviceDry';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('CocoaSight'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: _language,
                icon: const Icon(Icons.language),
                onChanged: (value) {
                  if (value != null) unawaited(_setLanguage(value));
                },
                items: const [
                  DropdownMenuItem(value: 'en', child: Text('English')),
                  DropdownMenuItem(value: 'tw', child: Text('Twi')),
                  DropdownMenuItem(value: 'fa', child: Text('Fante')),
                  DropdownMenuItem(value: 'ee', child: Text('Ewe')),
                  DropdownMenuItem(value: 'gaa', child: Text('Ga')),
                ],
              ),
            ),
          ),
        ],
      ),
      body: IndexedStack(
        index: _selectedPage,
        children: [
          _homePage(),
          _irrigationPage(),
          _guidancePage(),
          _historyAndProfilePage(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedPage,
        onDestinationSelected: (index) => setState(() => _selectedPage = index),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.eco_outlined),
            selectedIcon: const Icon(Icons.eco),
            label: _text('home'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.water_drop_outlined),
            selectedIcon: const Icon(Icons.water_drop),
            label: _text('irrigation'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.menu_book_outlined),
            selectedIcon: const Icon(Icons.menu_book),
            label: _text('guidance'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.person_outline),
            selectedIcon: const Icon(Icons.person),
            label: _text('profileHistory'),
          ),
        ],
      ),
    );
  }

  Widget _homePage() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF1F5A3D), Color(0xFF34764D)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(24),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const CircleAvatar(
                      backgroundColor: Color(0x33FFFFFF),
                      foregroundColor: Colors.white,
                      child: Icon(Icons.person_outline),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _farmerName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context)
                                .textTheme
                                .titleLarge
                                ?.copyWith(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                          Text(
                            _district.isEmpty ? _text('tagline') : _district,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white70),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.eco, color: Colors.white70, size: 28),
                  ],
                ),
                const SizedBox(height: 20),
                Text(
                  _text('tagline'),
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        color: Colors.white,
                      ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _dashboardStatus(
                      icon: Icons.offline_bolt,
                      label: _text('offline'),
                    ),
                    _dashboardStatus(
                      icon: _modelLoading
                          ? Icons.hourglass_top
                          : _modelError == null
                              ? Icons.check_circle_outline
                              : Icons.error_outline,
                      label: _modelLoading
                          ? _text('modelLoading')
                          : _modelError == null
                              ? _text('modelReady')
                              : _text('modelLoadError'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(child: _sectionTitle(_text('farmSize'))),
              Text(
                '${(_farmAcres * _treesPerAcre).round()} ${_text('trees')}',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
            ],
          ),
          GridView.count(
            crossAxisCount: 2,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            childAspectRatio: 1.45,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              _dashboardMetric(
                icon: Icons.landscape_outlined,
                label: _text('farmSize'),
                value: _farmAcres.toStringAsFixed(1),
                detail: _text('acres'),
                color: const Color(0xFFE7F2E9),
              ),
              _dashboardMetric(
                icon: Icons.document_scanner_outlined,
                label: _text('scansSaved'),
                value: '${_scanHistory.length}',
                color: const Color(0xFFE8EFF8),
              ),
            ],
          ),
          const SizedBox(height: 18),
          _sectionTitle(_text('quickActions')),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ActionChip(
                avatar: const Icon(Icons.water_drop_outlined),
                label: Text(_text('irrigation')),
                onPressed: () => setState(() => _selectedPage = 1),
              ),
              ActionChip(
                avatar: const Icon(Icons.menu_book_outlined),
                label: Text(_text('guidance')),
                onPressed: () => setState(() => _selectedPage = 2),
              ),
            ],
          ),
          const SizedBox(height: 22),
          const SizedBox(height: 4),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.primaryContainer,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Icon(Icons.health_and_safety_outlined),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          _text('disease'),
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(_text('diseaseIntro')),
                  const SizedBox(height: 12),
                  if (_selectedImage != null)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.file(
                        File(_selectedImage!.path),
                        height: 220,
                        width: double.infinity,
                        fit: BoxFit.cover,
                      ),
                    )
                  else
                    Container(
                      height: 150,
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .surfaceContainerHighest
                            .withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.add_a_photo_outlined,
                            size: 34,
                            color: Theme.of(context)
                                .colorScheme
                                .primary
                                .withValues(alpha: 0.8),
                          ),
                          const SizedBox(height: 8),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Text(
                              _text('choosePhoto'),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (_modelError != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      '${_text('modelLoadError')}: $_modelError',
                      style:
                          TextStyle(color: Theme.of(context).colorScheme.error),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.tonalIcon(
                        onPressed: _isScanning
                            ? null
                            : () => _selectImage(ImageSource.camera),
                        icon: const Icon(Icons.camera_alt_outlined),
                        label: Text(_text('camera')),
                      ),
                      OutlinedButton.icon(
                        onPressed: _isScanning
                            ? null
                            : () => _selectImage(ImageSource.gallery),
                        icon: const Icon(Icons.photo_library_outlined),
                        label: Text(_text('gallery')),
                      ),
                      FilledButton.icon(
                        onPressed: _classifier == null ||
                                _selectedImage == null ||
                                _isScanning
                            ? null
                            : _scanSelectedImage,
                        icon: _isScanning
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.search),
                        label: Text(
                          _isScanning ? _text('scanning') : _text('analyze'),
                        ),
                      ),
                    ],
                  ),
                  if (_scanError != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      '${_text('scanError')}: $_scanError',
                      style:
                          TextStyle(color: Theme.of(context).colorScheme.error),
                    ),
                  ],
                  if (_predictions != null) ...[
                    const SizedBox(height: 16),
                    _scanResultCard(),
                    const SizedBox(height: 8),
                    Text(
                      _text('scoreNote'),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(child: _sectionTitle(_text('recentActivity'))),
              if (_scanHistory.isNotEmpty)
                TextButton(
                  onPressed: () => setState(() => _selectedPage = 3),
                  child: Text(_text('viewAll')),
                ),
            ],
          ),
          if (_scanHistory.isEmpty)
            Card(
              child: ListTile(
                leading: const Icon(Icons.history),
                title: Text(_text('emptyHistory')),
                subtitle: Text(_text('historyPrivacy')),
              ),
            )
          else
            for (final record in _scanHistory.take(2))
              Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor:
                        Theme.of(context).colorScheme.primaryContainer,
                    child: const Icon(Icons.eco_outlined),
                  ),
                  title: Text(record.label.replaceAll('_', ' ').toUpperCase()),
                  subtitle: Text(
                    '${record.scannedAt.toLocal().toString().split('.').first}'
                    ' · ${record.confidence.toStringAsFixed(1)}%',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => setState(() => _selectedPage = 3),
                ),
              ),
          const SizedBox(height: 8),
          _draftTranslationNotice(),
        ],
      ),
    );
  }

  Widget _dashboardStatus({required IconData icon, required String label}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0x22FFFFFF),
        borderRadius: BorderRadius.circular(30),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: Colors.white),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(color: Colors.white, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _dashboardMetric({
    required IconData icon,
    required String label,
    required String value,
    String? detail,
    required Color color,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 17,
                  backgroundColor: color,
                  child: Icon(icon, size: 18),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                ),
              ],
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Flexible(
                  child: Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ),
                if (detail != null) ...[
                  const SizedBox(width: 6),
                  Text(
                    detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _irrigationSimulatorCard() {
    final threshold = _moistureThreshold;
    final needsWater = _soilMoisture < threshold;
    final deficit = (threshold - _soilMoisture).clamp(0.0, 50.0);
    final litersPerTree =
        needsWater ? deficit * 0.45 + (_temperature > 32 ? 2 : 0) : 0.0;
    final estimatedTreeCount = (_farmAcres * _treesPerAcre).round();
    final totalLiters = litersPerTree * estimatedTreeCount;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _text('simulatorTitle'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(_text('simulatorWarning')),
            const SizedBox(height: 16),
            Text(
              '${_text('soilMoisture')}: ${_soilMoisture.toStringAsFixed(0)}% '
              '(${_text('threshold')}: ${threshold.toStringAsFixed(0)}%)',
            ),
            Slider(
              value: _soilMoisture,
              min: 10,
              max: 70,
              divisions: 60,
              activeColor: needsWater ? Colors.red : Colors.blue,
              label: '${_soilMoisture.toStringAsFixed(0)}%',
              onChanged: (value) => _updateSimulator(soilMoisture: value),
            ),
            Text(
              '${_text('temperature')}: ${_temperature.toStringAsFixed(1)} °C',
            ),
            Slider(
              value: _temperature,
              min: 22,
              max: 40,
              divisions: 36,
              activeColor: Colors.orange,
              label: '${_temperature.toStringAsFixed(1)} °C',
              onChanged: (value) => _updateSimulator(temperature: value),
            ),
            DropdownButtonFormField<String>(
              initialValue: _treeStage,
              decoration: InputDecoration(labelText: _text('growthStage')),
              items: [
                DropdownMenuItem(
                  value: 'young',
                  child: Text(_text('youngSeedlings')),
                ),
                DropdownMenuItem(
                  value: 'mature',
                  child: Text(_text('matureTrees')),
                ),
              ],
              onChanged: (value) {
                if (value == null) return;
                setState(() {
                  _treeStage = value;
                  if (_soilMoisture < _moistureThreshold - 5) {
                    _pumpActive = true;
                  } else if (_soilMoisture >= _moistureThreshold) {
                    _pumpActive = false;
                  }
                });
              },
            ),
            const SizedBox(height: 16),
            Card(
              color: needsWater ? Colors.red.shade50 : Colors.blue.shade50,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      needsWater
                          ? _text('simWaterNeeded')
                          : _text('simMoistureOkay'),
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const Divider(height: 20),
                    Text(
                      '${_text('farmSize')}: '
                      '${_farmAcres.toStringAsFixed(1)} ${_text('acres')} '
                      '(~$estimatedTreeCount ${_text('trees')})',
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${_text('simWaterPerTree')}: '
                      '${litersPerTree.toStringAsFixed(1)} L',
                    ),
                    Text(
                      '${_text('simTotalWater')}: '
                      '${totalLiters.toStringAsFixed(0)} L',
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(_text('virtualPump')),
                      subtitle: Text(
                        _pumpActive
                            ? _text('simPumpActive')
                            : _text('simPumpStandby'),
                      ),
                      value: _pumpActive,
                      onChanged: (value) => setState(() => _pumpActive = value),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _irrigationPage() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _sectionTitle(_text('irrigation')),
        Text(_text('irrigationIntro')),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          initialValue: _soilCondition,
          decoration: InputDecoration(
            labelText: _text('soil'),
            border: const OutlineInputBorder(),
          ),
          items: [
            DropdownMenuItem(value: 'dry', child: Text(_text('dry'))),
            DropdownMenuItem(value: 'moist', child: Text(_text('moist'))),
            DropdownMenuItem(value: 'wet', child: Text(_text('wet'))),
          ],
          onChanged: (value) {
            if (value != null) setState(() => _soilCondition = value);
          },
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(_text('recentRain')),
          value: _recentRain,
          onChanged: (value) => setState(() => _recentRain = value),
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.lightbulb_outline),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _text('advisory'),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(_text(_advisoryKey)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        _irrigationSimulatorCard(),
        const SizedBox(height: 16),
        _draftTranslationNotice(),
      ],
    );
  }

  Widget _historyAndProfilePage() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _sectionTitle(_text('profileHistory')),
        if (_persistenceError != null)
          Card(
            color: Theme.of(context).colorScheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                '${_text('offlineSaveError')}: $_persistenceError',
              ),
            ),
          ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                TextField(
                  controller: _farmerNameController,
                  decoration: InputDecoration(
                    labelText: _text('farmerName'),
                    border: const OutlineInputBorder(),
                  ),
                  textCapitalization: TextCapitalization.words,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _districtController,
                  decoration: InputDecoration(
                    labelText: _text('district'),
                    border: const OutlineInputBorder(),
                  ),
                  textCapitalization: TextCapitalization.words,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _farmAcresController,
                  decoration: InputDecoration(
                    labelText: _text('farmAcres'),
                    border: const OutlineInputBorder(),
                  ),
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _language,
                  decoration: InputDecoration(
                    labelText: _text('preferredLanguage'),
                    border: const OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'en', child: Text('English')),
                    DropdownMenuItem(value: 'tw', child: Text('Twi')),
                    DropdownMenuItem(value: 'fa', child: Text('Fante')),
                    DropdownMenuItem(value: 'ee', child: Text('Ewe')),
                    DropdownMenuItem(value: 'gaa', child: Text('Ga')),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => _language = value);
                  },
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.icon(
                    onPressed: _saveProfile,
                    icon: const Icon(Icons.save_outlined),
                    label: Text(_text('saveProfile')),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(child: _sectionTitle(_text('scanHistory'))),
            if (_scanHistory.isNotEmpty)
              TextButton.icon(
                onPressed: _clearHistory,
                icon: const Icon(Icons.delete_outline),
                label: Text(_text('clearHistory')),
              ),
          ],
        ),
        if (_scanHistory.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(_text('emptyHistory')),
            ),
          )
        else
          for (final record in _scanHistory)
            Card(
              child: ListTile(
                leading: const Icon(Icons.eco, color: Colors.green),
                title: Text(record.label.replaceAll('_', ' ').toUpperCase()),
                subtitle: Text(
                  '${record.scannedAt.toLocal().toString().split('.').first}'
                  ' · ${record.confidence.toStringAsFixed(1)}%',
                ),
              ),
            ),
        const SizedBox(height: 12),
        Text(_text('historyPrivacy')),
      ],
    );
  }

  Widget _guidancePage() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _sectionTitle(_text('guidance')),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.photo_camera_outlined),
                const SizedBox(height: 8),
                Text(_text('photoTips')),
                const SizedBox(height: 12),
                Text(_text('expertNote')),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        _draftTranslationNotice(),
      ],
    );
  }

  Widget _sectionTitle(String title) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(title, style: Theme.of(context).textTheme.headlineSmall),
      );

  Widget _scanResultCard() {
    final prediction = _predictions!.first;
    final confidence = prediction.score * 100;
    final isLowConfidence = prediction.isLowConfidence;
    final guidance = _classGuidance[prediction.label];

    return Card(
      color: isLowConfidence
          ? Colors.orange.shade50
          : prediction.label == 'cocoa_tree'
              ? Colors.blue.shade50
              : Colors.green.shade50,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isLowConfidence
                  ? _text('lowConfidenceTitle')
                  : prediction.label.replaceAll('_', ' ').toUpperCase(),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              '${_text('confidence')}: ${confidence.toStringAsFixed(1)}%',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const Divider(height: 20),
            if (isLowConfidence)
              Text(_text('lowConfidenceAdvice'))
            else if (guidance != null)
              _classGuidanceCard(guidance)
            else
              Text(
                prediction.label == 'healthy'
                    ? _text('healthyAdvice')
                    : _text('extensionAdvice'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _classGuidanceCard(_ClassGuidance guidance) {
    return Card(
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _text('cocobodAdvisory'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(guidance.treatment),
            const SizedBox(height: 12),
            Text(
              _text('generalTreeCare'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            Text(guidance.cost),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: null,
              icon: const Icon(Icons.volume_off),
              label: Text(_text('audioUnavailable')),
            ),
            Text(
              '${_text('audioAsset')}: ${guidance.audioAsset}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Widget _draftTranslationNotice() => Card(
        color: Theme.of(context).colorScheme.tertiaryContainer,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.translate),
              const SizedBox(width: 10),
              Expanded(child: Text(_text('draftWarning'))),
            ],
          ),
        ),
      );
}

class _ScanRecord {
  const _ScanRecord({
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

  factory _ScanRecord.fromJson(Map<String, dynamic> json) {
    final label = json['label'];
    final confidence = json['confidence'];
    final scannedAt = json['scannedAt'];
    if (label is! String ||
        confidence is! num ||
        !confidence.isFinite ||
        confidence < 0 ||
        confidence > 100 ||
        scannedAt is! String) {
      throw const FormatException('Invalid scan history record fields.');
    }

    final date = DateTime.tryParse(scannedAt);
    if (date == null) {
      throw const FormatException('Invalid scan history date.');
    }

    return _ScanRecord(
      label: label,
      confidence: confidence.toDouble(),
      scannedAt: date,
    );
  }
}

class _ClassGuidance {
  const _ClassGuidance({
    required this.treatment,
    required this.cost,
    required this.audioAsset,
  });

  final String treatment;
  final String cost;
  final String audioAsset;
}

const Map<String, _ClassGuidance> _classGuidance = {
  'cocoa_tree': _ClassGuidance(
    treatment:
        'Cocoa Tree Detected! To check for specific diseases like Black Pod or Pod Borer, move closer and snap a clear photo of an individual cocoa pod or leaf.',
    cost: 'Prune overgrown shade & clear weeds around trunk',
    audioAsset: 'audio/cocoa_tree_twi.mp3',
  ),
};

const Map<String, Map<String, String>> _translations = {
  'en': {
    'home': 'Home',
    'tagline': 'Practical cocoa support, even without internet.',
    'offline': 'Works offline',
    'onlineOptional': 'Internet optional',
    'disease': 'Disease detection',
    'diseaseIntro':
        'Choose a clear leaf or pod photo. The model runs on this phone, with or without internet.',
    'modelLoading': 'Loading the on-device model…',
    'modelLoadError': 'Could not load the model',
    'modelReady': 'Model ready. Your image is analyzed on this phone.',
    'choosePhoto': 'Choose a clear photo of a cocoa leaf or pod.',
    'camera': 'Camera',
    'gallery': 'Gallery',
    'analyze': 'Analyze photo',
    'scanning': 'Analyzing…',
    'scanError': 'Could not analyze the image',
    'results': 'Model results',
    'scoreNote':
        'Scores are model outputs, not a confirmed diagnosis. Contact a local agricultural extension worker if you are concerned.',
    'irrigation': 'Irrigation',
    'irrigationIntro':
        'Choose what you observe in the root-zone soil and whether it has rained recently. This simple advisory runs on your phone.',
    'soil': 'Soil condition',
    'dry': 'Dry',
    'moist': 'Moist',
    'wet': 'Very wet / waterlogged',
    'recentRain': 'Rain recently observed',
    'advisory': 'Advisory',
    'adviceDry':
        'Check moisture around the active roots before watering. If it is still dry, irrigate carefully and avoid runoff.',
    'adviceDryRain':
        'Rain was reported, but check moisture around the active roots before deciding whether more water is needed.',
    'adviceMoist':
        'The soil is moist. Delay watering for now and check again later; avoid waterlogging.',
    'adviceWet':
        'Do not add water while the soil is waterlogged. Check drainage and seek local agronomy advice if it persists.',
    'guidance': 'Field guidance',
    'profileHistory': 'Farmer profile & history',
    'scansSaved': 'Scans saved',
    'quickActions': 'Quick actions',
    'recentActivity': 'Recent activity',
    'viewAll': 'View all',
    'lowConfidenceTitle': 'Unclear image / low confidence',
    'confidence': 'Confidence',
    'lowConfidenceAdvice':
        'Confidence is below 75%. Move closer to a single cocoa pod or tree, use good daylight, and try again.',
    'healthyAdvice':
        'The model predicts a healthy cocoa image. Continue regular field checks; this result does not guarantee the plant is disease-free.',
    'extensionAdvice':
        'No reviewed class-specific advice is available yet. Ask a local agricultural extension worker to confirm suspected disease.',
    'cocobodAdvisory': 'COCOBOD advisory',
    'generalTreeCare': 'General Tree Care',
    'audioUnavailable': 'Listen in Twi (audio file not included)',
    'audioAsset': 'Audio asset',
    'simulatorTitle': 'Smart irrigation simulator',
    'simulatorWarning':
        'Simulation only: these are manual sample values, not live sensors or a connected pump. Water estimates use illustrative assumptions (450 trees per acre and 0.45 L per moisture point); confirm irrigation needs with a local agronomist.',
    'soilMoisture': 'Simulated soil moisture',
    'threshold': 'Threshold',
    'temperature': 'Simulated temperature',
    'growthStage': 'Cocoa growth stage',
    'youngSeedlings': 'Young seedlings (< 2 years)',
    'matureTrees': 'Mature bearing trees (> 3 years)',
    'simWaterNeeded': 'SIMULATED IRRIGATION REQUIRED',
    'simMoistureOkay': 'SIMULATED SOIL MOISTURE OPTIMAL',
    'farmSize': 'Farm size',
    'acres': 'acres',
    'trees': 'cocoa trees',
    'simWaterPerTree': 'Illustrative water estimate per tree',
    'simTotalWater': 'Illustrative total farm estimate',
    'virtualPump': 'Virtual irrigation pump status (simulation only)',
    'simPumpActive': 'SIMULATED - pump status active',
    'simPumpStandby': 'SIMULATED - pump status standby',
    'offlineSaveError': 'Offline data error',
    'farmerName': 'Farmer name',
    'district': 'District',
    'farmAcres': 'Farm size (acres)',
    'preferredLanguage': 'Preferred language',
    'saveProfile': 'Save profile',
    'scanHistory': 'Recent offline scans',
    'clearHistory': 'Clear history',
    'emptyHistory': 'No cocoa scans recorded yet.',
    'historyPrivacy':
        'Profile and scan history are stored on this device only.',
    'photoTips':
        'For a future scan, photograph one clear leaf or pod in natural light. Keep the affected area in focus and include the whole plant part.',
    'expertNote':
        'A phone model is only a screening aid. Confirm suspected disease with a qualified local agricultural extension worker.',
    'draftWarning':
        'Twi, Fante, Ewe, and Ga text is an AI-drafted translation. Have fluent local speakers review it before relying on the advice.',
  },
  'tw': {
    'home': 'Fie',
    'tagline': 'Mmoa a ɛfa kookoo ho, sɛ intanɛt wɔ hɔ anaa enni hɔ.',
    'offline': 'Ɛyɛ adwuma a intanɛt nni hɔ',
    'onlineOptional': 'Intanɛt nhia',
    'disease': 'Yareɛ nhwehwɛmu',
    'diseaseIntro':
        'Paw nhaban anaa aba mfonini a emu da hɔ. Model no yɛ adwuma wɔ wo fon so, sɛ intanɛt wɔ hɔ anaa enni hɔ.',
    'modelLoading': 'Model no rekɔ so…',
    'modelLoadError': 'Yɛantumi anhyɛ model no ase',
    'modelReady': 'Model no ayɛ krado. Wɔhwehwɛ mfonini no mu wɔ wo fon so.',
    'choosePhoto': 'Paw kookoo nhaban anaa aba mfonini a emu da hɔ.',
    'camera': 'Kamera',
    'gallery': 'Mfonini',
    'analyze': 'Hwehwɛ mfonini no mu',
    'scanning': 'Yɛ nhwehwɛmu…',
    'scanError': 'Yɛantumi anhwehwɛ mfonini no mu',
    'results': 'Model no mmuae',
    'scoreNote':
        'Nɔma yi yɛ model mmuae, ɛnkyerɛ yareɛ pɛpɛɛpɛ. Sɛ wopɛ asɛm a, bisa kuayɛ ho ɔboafo a ɔwɔ hɔ.',
    'irrigation': 'Nsuoma',
    'irrigationIntro':
        'Paw sɛnea wuhu dɔteɛ a ɛbɛn nhini no ne sɛ osu atɔ nnansa yi anaa. Saa afotu tiawa yi yɛ adwuma wɔ wo fon so.',
    'soil': 'Dɔteɛ tebea',
    'dry': 'Ewu',
    'moist': 'Ɛyɛ nwini',
    'wet': 'Nsuo abu so',
    'recentRain': 'Osu atɔ nnansa yi',
    'advisory': 'Afotu',
    'adviceDry':
        'Hwɛ nsuo a ɛwɔ nhini no ho ansa na wode nsuo ama. Sɛ ɛda so ewu a, ma nsuo kakra na hwɛ sɛ ɛmmɔ mmirika.',
    'adviceDryRain':
        'Wɔka sɛ osu atɔ, nanso hwɛ nsuo a ɛwɔ nhini no ho ansa na woasi sɛ wode nsuo foforo bɛma.',
    'adviceMoist':
        'Dɔteɛ no yɛ nwini. Twɛn kakra ansa na wode nsuo ama, na hwɛ bio akyiri yi; mma nsuo mmu so.',
    'adviceWet':
        'Mma nsuo foforo bere a nsuo abu dɔteɛ no so. Hwɛ nsuo kwan, na sɛ ɛkɔ so a bisa kuayɛ ho ɔbenfo.',
    'guidance': 'Afotu a ɛfa afuw ho',
    'photoTips':
        'Sɛ nhwehwɛmu no yɛ adwuma daakye a, fa nhaban anaa aba baako a emu da hɔ mfonini wɔ hann mu. Ma faako a ɛyare no nni focus mu.',
    'expertNote':
        'Fon so model yɛ mmoa a edi kan pɛ. Ma kuayɛ ho ɔboafo a ɔwɔ hɔ nhwehwɛ yareɛ a wosusuw sɛ ɛwɔ hɔ no mu.',
    'draftWarning':
        'Twi, Fante, Ewe ne Ga nkyerɛaseɛ no yɛ AI nkyerɛaseɛ a wɔrebɔ ho mmɔden. Ma kasa no ho nimdefoɔ nhwɛ ansa na wode afotu no adi dwuma.',
  },
  'fa': {
    'home': 'Fie',
    'tagline': 'Mboa a ɔfa koko ho, sɛ intanɛt wɔ hɔ anaa onnyi hɔ.',
    'offline': 'Ɔyɛ edwuma a intanɛt nnyi hɔ',
    'onlineOptional': 'Intanɛt nnhia',
    'disease': 'Yarba nhwehwɛmu',
    'diseaseIntro':
        'Paw nhaban anaa aba mfonyin a emu da hɔ. Model no yɛ edwuma wɔ wo fon do, sɛ intanɛt wɔ hɔ anaa onnyi hɔ.',
    'modelLoading': 'Model no rekɔ do…',
    'modelLoadError': 'Yɛantum anhyɛ model no ase',
    'modelReady': 'Model no ayɛ krado. Wɔhwehwɛ mfonyin no mu wɔ wo fon do.',
    'choosePhoto': 'Paw koko nhaban anaa aba mfonyin a emu da hɔ.',
    'camera': 'Kamera',
    'gallery': 'Mfonyin',
    'analyze': 'Hwehwɛ mfonyin no mu',
    'scanning': 'Yɛ nhwehwɛmu…',
    'scanError': 'Yɛantum anhwɛ mfonyin no mu',
    'results': 'Model no mmuae',
    'scoreNote':
        'Nɔmba yi yɛ model mmuae, ɔnkyerɛ yarba pɛpɛɛpɛ. Sɛ eyɛ wo ya a, bisa ekuayɛ ho ɔboafo a ɔwɔ hɔ.',
    'irrigation': 'Nsuo ma',
    'irrigationIntro':
        'Paw dɛ mbrɛ ewuhu dɔte a ɔbɛn nhini no na sɛ osũ atɔ nnansa yi anaa. Afotu tiawa yi yɛ edwuma wɔ wo fon do.',
    'soil': 'Dɔte tebea',
    'dry': 'Owu',
    'moist': 'Ɔyɛ nwifii',
    'wet': 'Nsuo abu do',
    'recentRain': 'Osũ atɔ nnansa yi',
    'advisory': 'Afotu',
    'adviceDry':
        'Hwɛ nsuo a ɔwɔ nhini no ho ansaana edze nsuo ama. Sɛ ɔda ho owu a, ma nsuo kakra na hwɛ dɛ ɔmmɔ mmirika.',
    'adviceDryRain':
        'Wɔka dɛ osũ atɔ, naaso hwɛ nsuo a ɔwɔ nhini no ho ansaana woesi dɛ edze nsuo fofor bɛma.',
    'adviceMoist':
        'Dɔte no yɛ nwifii. Twɛn kakra ansaana edze nsuo ama, na hwɛ bio ekyir yi; mma nsuo mmu do.',
    'adviceWet':
        'Mma nsuo fofor ber a nsuo abu dɔte no do. Hwɛ nsuo kwan, na sɛ ɔkɔ do a bisa ekuayɛ ho ɔbenfo.',
    'guidance': 'Afotu a ɔfa afuw ho',
    'photoTips':
        'Sɛ nhwehwɛmu no yɛ edwuma daakye a, fa nhaban anaa aba kor a emu da hɔ mfonyin wɔ hann mu. Ma beebi a yarba no wɔ nndzi focus mu.',
    'expertNote':
        'Fon do model yɛ mboa a odzi kan pɛ. Ma ekuayɛ ho ɔboafo a ɔwɔ hɔ nhwehwɛ yarba a esusuw dɛ ɔwɔ hɔ no mu.',
    'draftWarning':
        'Twi, Fante, Ewe na Ga nkyerɛase no yɛ AI nkyerɛase a wɔrebɔ ho mbɔdzen. Ma kasa no ho nimdefo nhwɛ ansaana edze afotu no edzi dwuma.',
  },
  'ee': {
    'home': 'Aƒeme',
    'tagline': 'Koko wɔwɔ ƒe kpekpeɖeŋu, internet li alo mele o.',
    'offline': 'Ezã le internet mele o hã',
    'onlineOptional': 'Internet hiã o',
    'disease': 'Dɔlé ƒe dɔlé nyawo dzodzo',
    'diseaseIntro':
        'Tia ati ƒe akpa alo aba ƒe foto si le klalo. Model la zã le wò telefon me, internet li alo mele o.',
    'modelLoading': 'Model la le dzodzom…',
    'modelLoadError': 'Mete ŋu ɖo model la ɖe dɔ me o',
    'modelReady': 'Model la sɔ. Wò foto la le dzodzo le telefon me.',
    'choosePhoto': 'Tia koko ati ƒe akpa alo aba ƒe foto si le klalo.',
    'camera': 'Fotoɖeŋu',
    'gallery': 'Foto',
    'analyze': 'Dzodzo foto la',
    'scanning': 'Le dzodzom…',
    'scanError': 'Mete ŋu dzodzo foto la o',
    'results': 'Model ƒe ŋuɖoɖo',
    'scoreNote':
        'Nɔŋuɖoɖo siawo nye model ƒe ŋuɖoɖowo, menye nyateƒe si le dɔlé ŋu o. Ne nèwɔ ŋkuɖoɖo la, bia agbleƒã kplɔla.',
    'irrigation': 'Tsi na atiwo',
    'irrigationIntro':
        'Tia ale si nèkpɔ anyigba si le ati ƒe keɖewo gbɔ kple ne tsi dzɔ le ɣeyiɣi mamlɛawo me. Afɔɖeɖe sia zã le wò telefon me.',
    'soil': 'Anyigba ƒe nɔnɔme',
    'dry': 'Kɔ',
    'moist': 'Lã',
    'wet': 'Tsi sɔ gbɔ / anyigba ƒu tsi',
    'recentRain': 'Tsi dzɔ le ɣeyiɣi mamlɛawo me',
    'advisory': 'Afɔɖeɖe',
    'adviceDry':
        'Kpɔ tsi si le ati ƒe keɖewo gbɔ hafi nàtsɔ tsi ana. Ne eƒu kɔ la, tsɔ tsi sue ana eye nàlé be tsi magblẽ o.',
    'adviceDryRain':
        'Ègblɔ be tsi dzɔ, gake kpɔ tsi si le ati ƒe keɖewo gbɔ hafi nàɖo ta na tsi bubu.',
    'adviceMoist':
        'Anyigba la lã. Dzra tsi naɖe anyi vie, eye kpɔe gaƒoƒo megbe; mele be anyigba la nàƒu tsi o.',
    'adviceWet':
        'Metsɔ tsi bubu na anyigba si ƒu tsi o. Kpɔ ale si tsi le dzoe, eye ne eɖe edzi la bia agbleƒã kplɔla.',
    'guidance': 'Agble ƒe kpekpeɖeŋu',
    'photoTips':
        'Ne dzodzo la zã le ŋkeke siwo gbɔna me la, wòle be nàwɔ ati ƒe akpa ɖeka ƒe foto le kekeli me. Ɖo ŋku dɔlé teƒe dzi.',
    'expertNote':
        'Telefon model la nye kpekpeɖeŋu tsitsia. Ɖo dɔlé si nèbu be ele la ɖe agbleƒã kplɔla si nyanya le eme.',
    'draftWarning':
        'Twi, Fante, Ewe kple Ga ƒe nyawo nye AI ƒe gɔmeɖeɖe. Na ame si nyanya le gɔmeɖeɖe siawo me la nakpɔ wo do ŋgɔ hafi nàzã afɔɖeɖeawo.',
  },
  'gaa': {
    'home': 'Shia',
    'tagline': 'Koko hewɔ mli shishi, internet ba yɛɛ ba.',
    'offline': 'Eyɛ adwuma internet koŋ',
    'onlineOptional': 'Internet nɔ hia',
    'disease': 'Yareɛ huumɔ',
    'diseaseIntro':
        'Paw koko hewalɛ nɔ anaa aba mfonin ni eyɛ fɔɔ. Model lɛ yɛ adwuma wo fon mli, internet ba yɛɛ ba.',
    'modelLoading': 'Model lɛ yɛɛ…',
    'modelLoadError': 'Eŋɛɛ model lɛ kɛ he',
    'modelReady': 'Model lɛ yɛ krado. Wɔ hu mfonin lɛ wo fon mli.',
    'choosePhoto': 'Paw koko hewalɛ nɔ anaa aba mfonin ni eyɛ fɔɔ.',
    'camera': 'Kamera',
    'gallery': 'Mfonin',
    'analyze': 'Huumɔ mfonin lɛ',
    'scanning': 'Ehuumɔ…',
    'scanError': 'Eŋɛɛ mfonin lɛ huumɔ',
    'results': 'Model lɛ mli adesa',
    'scoreNote':
        'Nɔma yi yɛ model mli adesa, eŋɛɛ yareɛ pɛpɛɛpɛ. Sɛ yɛ hewalɛ lɛ, bisa ekuayɛ ɔboafo ni yɛ he lɛ.',
    'irrigation': 'Nɔmi ma',
    'irrigationIntro':
        'Paw wo nɔ ni wo hu nɔmi ni he koko gbɛji, ni osu ba yɛɛ ba. Afotu ko yɛ adwuma wo fon mli.',
    'soil': 'Shikpon nɔɔ',
    'dry': 'Yɛɛ',
    'moist': 'Nɔmi lɛ yɛ',
    'wet': 'Nɔmi abu shikpon lɛ nɔ',
    'recentRain': 'Osu ba yɛɛ ba',
    'advisory': 'Afotu',
    'adviceDry':
        'Hwɛ nɔmi ni he gbɛji shishikpo nɔ ni wo nɔmi ma. Sɛ ekoŋ yɛɛ lɛ, ma nɔmi kakra ni wo hu sɛ eŋɛɛ.',
    'adviceDryRain':
        'Osu ba, amɛ hwɛ nɔmi ni he gbɛji shishikpo nɔ ni wo tsu sɛ nɔmi foforo hia.',
    'adviceMoist':
        'Shikpon lɛ yɛ nɔmi. Tɔɔ nɔmi ma ni wo hwɛ ekyi; mma nɔmi abu shikpon lɛ nɔ.',
    'adviceWet':
        'Mma nɔmi foforo sɛ nɔmi abu shikpon lɛ nɔ. Hwɛ nɔmi shwɛɛ, ni sɛ ekoŋ yɛ lɛ, bisa ekuayɛ ɔbenfo.',
    'guidance': 'Afuw afotu',
    'photoTips':
        'Sɛ huumɔ lɛ yɛ adwuma ekyi lɛ, fa hewalɛ kɛ mfonin lɛ ni wɔ hewalɛ mli. Ma he a yɛɛ lɛ yɛ fɔɔ.',
    'expertNote':
        'Fon model yɛ mmoa ko. Ma ekuayɛ ɔboafo ni yɛ he lɛ hwɛ yareɛ ni wo susu sɛ eba lɛ.',
    'draftWarning':
        'Twi, Fante, Ewe kɛ Ga mli shishi yɛ AI shishi. Ma kasa lɛ hewalɛfo hwɛ nɔ ni wo hu ni wo yɛ afotu lɛ.',
  },
};
