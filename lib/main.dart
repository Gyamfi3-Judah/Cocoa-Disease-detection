import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'cocoa_classifier.dart';

const _forestGreen = Color(0xFF1B5E20);
const _charcoal = Color(0xFF1C2522);
const _inactiveGreen = Color(0xFFA5D6A7);
const _pageBackground = Color(0xFFF4F7F4);
const _nonCocoaMessage =
    'Not a Cocoa Plant — Please snap a clear photo of a cocoa pod, cocoa leaf, or cocoa tree';

void main() {
  runApp(const CocoaSightPlatformApp());
}

class CocoaSightPlatformApp extends StatelessWidget {
  const CocoaSightPlatformApp({super.key});

  @override
  Widget build(BuildContext context) {
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return const CupertinoApp(
        title: 'CocoaSight',
        debugShowCheckedModeBanner: false,
        theme: CupertinoThemeData(
          primaryColor: _forestGreen,
          scaffoldBackgroundColor: _pageBackground,
          barBackgroundColor: _forestGreen,
          textTheme: CupertinoTextThemeData(
            textStyle: const TextStyle(color: _charcoal),
            actionTextStyle: const TextStyle(color: _forestGreen),
            navTitleTextStyle: const TextStyle(
              color: Colors.white,
              fontSize: 17,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        home: OfficerCupertinoHome(),
      );
    }

    return MaterialApp(
      title: 'CocoaSight',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: _forestGreen,
          brightness: Brightness.light,
        ).copyWith(
          primary: _forestGreen,
          onPrimary: Colors.white,
          surface: Colors.white,
          onSurface: _charcoal,
        ),
        scaffoldBackgroundColor: _pageBackground,
        textTheme: ThemeData.light()
            .textTheme
            .apply(bodyColor: _charcoal, displayColor: _charcoal),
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
    risk: 'POD DISEASE CONCERN',
    recommendation:
        'Remove affected pods and dispose of them according to local extension guidance. Improve airflow around the tree and ask an agricultural extension officer about locally approved treatment.',
  ),
  'pod_borer': _CocoaAdvice(
    title: 'Possible pod borer damage',
    risk: 'POD PEST CONCERN',
    recommendation:
        'Inspect nearby pods and keep the farm clean. Ask an agricultural extension officer to confirm the cause and recommend locally approved control measures.',
  ),
  'cocoa_leaf_disease': _CocoaAdvice(
    title: 'Possible Cocoa Leaf Disease (CSSVD / Anthracnose)',
    risk: 'LEAF DISEASE CONCERN',
    recommendation:
        'Contact your local COCOBOD Cocoa Health and Extension Division (CHED) officer for an on-farm inspection to confirm possible CSSVD or anthracnose. Follow CHED guidance on pruning and safely disposing of affected material; do not remove a tree unless CHED advises it.',
  ),
  'cocoa_leaf_healthy': _CocoaAdvice(
    title: 'Healthy Cocoa Leaf',
    risk: 'HEALTHY LEAF',
    recommendation:
        'Continue routine checks. This screening result cannot confirm that a leaf is disease-free.',
  ),
  'healthy_pod': _CocoaAdvice(
    title: 'Healthy Cocoa Pod',
    risk: 'HEALTHY POD',
    recommendation:
        'Continue routine checks for changes to pods as they develop.',
  ),
  'non_cocoa': _CocoaAdvice(
    title: 'Not a Cocoa Plant',
    risk: 'TRY A COCOA PHOTO',
    recommendation: _nonCocoaMessage,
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
        maxWidth: 640,
        maxHeight: 640,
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

    try {
      final results = await classifier.classify(await selected.readAsBytes());
      if (_disposed) return null;
      if (results.isEmpty) {
        throw StateError('The model did not return any predictions.');
      }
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

enum _RecordKind { income, expense }

class _FarmRecord {
  const _FarmRecord({
    required this.kind,
    required this.amount,
    required this.note,
    required this.recordedAt,
  });

  final _RecordKind kind;
  final double amount;
  final String note;
  final DateTime recordedAt;

  Map<String, Object> toJson() => {
        'kind': kind.name,
        'amount': amount,
        'note': note,
        'recordedAt': recordedAt.toIso8601String(),
      };

  factory _FarmRecord.fromJson(Map<String, dynamic> json) {
    final kind = json['kind'];
    final amount = json['amount'];
    final note = json['note'];
    final recordedAt = json['recordedAt'];
    final date = recordedAt is String ? DateTime.tryParse(recordedAt) : null;
    if ((kind != 'income' && kind != 'expense') ||
        amount is! num ||
        !amount.isFinite ||
        amount <= 0 ||
        note is! String ||
        date == null) {
      throw const FormatException('Invalid farm record.');
    }
    return _FarmRecord(
      kind: kind == 'income' ? _RecordKind.income : _RecordKind.expense,
      amount: amount.toDouble(),
      note: note,
      recordedAt: date,
    );
  }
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
    final date = scannedAt is String ? DateTime.tryParse(scannedAt) : null;
    if (label is! String ||
        confidence is! num ||
        !confidence.isFinite ||
        confidence < 0 ||
        confidence > 100 ||
        date == null) {
      throw const FormatException('Invalid scan history record.');
    }
    return _ScanRecord(
      label: label,
      confidence: confidence.toDouble(),
      scannedAt: date,
    );
  }
}

class _SprayReminder {
  const _SprayReminder({
    required this.label,
    required this.dueAt,
  });

  final String label;
  final DateTime dueAt;

  Map<String, Object> toJson() => {
        'label': label,
        'dueAt': dueAt.toIso8601String(),
      };

  factory _SprayReminder.fromJson(Map<String, dynamic> json) {
    final label = json['label'];
    final dueAt = json['dueAt'];
    final date = dueAt is String ? DateTime.tryParse(dueAt) : null;
    if (label is! String || date == null) {
      throw const FormatException('Invalid spray reminder.');
    }
    return _SprayReminder(label: label, dueAt: date);
  }
}

class _FarmStore extends ChangeNotifier {
  _FarmStore({required this.loadSavedData});

  final bool loadSavedData;
  bool loaded = false;
  String name = 'Cocoa farmer';
  String district = '';
  String role = 'Farmer';
  String language = 'English';
  double moisture = 30;
  double sprayBudgetGhs = 55;
  String? error;
  List<_ScanRecord> scans = [];
  List<_FarmRecord> records = [];
  List<_SprayReminder> reminders = [];
  bool _disposed = false;

  void _notifyIfActive() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<void> initialize() async {
    if (!loadSavedData) {
      loaded = true;
      _notifyIfActive();
      return;
    }

    try {
      final preferences = await SharedPreferences.getInstance();
      final loadedScans = (preferences.getStringList('scan_history') ?? [])
          .map(_decodeObject)
          .map(_ScanRecord.fromJson)
          .toList();
      final loadedRecords = (preferences.getStringList('farm_records') ?? [])
          .map(_decodeObject)
          .map(_FarmRecord.fromJson)
          .toList();
      final loadedReminders =
          (preferences.getStringList('spray_reminders') ?? [])
              .map(_decodeObject)
              .map(_SprayReminder.fromJson)
              .toList();
      final storedRole = preferences.getString('profile_role');
      final storedMoisture = preferences.getDouble('water_moisture');
      final storedBudget = preferences.getDouble('spray_budget_ghs');

      name = preferences.getString('profile_farmer_name') ?? name;
      district = preferences.getString('profile_district') ?? '';
      role = storedRole == 'Officer' ? 'Officer' : 'Farmer';
      language = preferences.getString('profile_language') ?? 'English';
      if (storedMoisture != null && storedMoisture.isFinite) {
        moisture = storedMoisture.clamp(0, 100).toDouble();
      }
      if (storedBudget != null &&
          storedBudget.isFinite &&
          storedBudget >= 0) {
        sprayBudgetGhs = storedBudget;
      }
      scans = loadedScans.take(50).toList();
      records = loadedRecords;
      reminders = loadedReminders;
    } catch (exception) {
      error = 'Saved farm data could not be loaded: $exception';
    } finally {
      loaded = true;
      _notifyIfActive();
    }
  }

  static Map<String, dynamic> _decodeObject(String value) {
    final decoded = jsonDecode(value);
    if (decoded is! Map) {
      throw const FormatException('Saved farm data is not a valid record.');
    }
    return Map<String, dynamic>.from(decoded);
  }

  void addScan(CocoaPrediction prediction) {
    scans = [
      _ScanRecord(
        label: prediction.label,
        confidence: prediction.score * 100,
        scannedAt: DateTime.now(),
      ),
      ...scans,
    ].take(50).toList();
    _notifyIfActive();
    unawaited(_persistList(
      'scan_history',
      scans.map((record) => record.toJson()),
      'Scan history',
    ));
  }

  Future<void> saveProfile({
    required String name,
    required String district,
    required String role,
    required String language,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) {
      error = 'Enter a name before saving the profile.';
      _notifyIfActive();
      return;
    }
    try {
      final preferences = await SharedPreferences.getInstance();
      final saved = await preferences.setString(
              'profile_farmer_name', cleanName) &&
          await preferences.setString('profile_district', district.trim()) &&
          await preferences.setString('profile_role', role) &&
          await preferences.setString('profile_language', language);
      if (!saved) throw StateError('The profile could not be saved.');
      this.name = cleanName;
      this.district = district.trim();
      this.role = role;
      this.language = language;
      error = null;
    } catch (exception) {
      error = 'Profile could not be saved: $exception';
    }
    _notifyIfActive();
  }

  void setMoisture(double value, {bool persist = true}) {
    moisture = value.clamp(0, 100).toDouble();
    _notifyIfActive();
    if (persist) unawaited(_persistMoisture());
  }

  Future<void> _persistMoisture() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      if (!await preferences.setDouble('water_moisture', moisture)) {
        throw StateError('The water guide setting could not be saved.');
      }
      error = null;
    } catch (exception) {
      error = 'Water guide setting could not be saved: $exception';
    }
    _notifyIfActive();
  }

  Future<void> saveSprayBudget(String input) async {
    final amount = double.tryParse(input.trim());
    if (amount == null || !amount.isFinite || amount < 0) {
      error = 'Enter a valid Cedi estimate of 0 or more.';
      _notifyIfActive();
      return;
    }
    try {
      final preferences = await SharedPreferences.getInstance();
      if (!await preferences.setDouble('spray_budget_ghs', amount)) {
        throw StateError('The Cedi estimate could not be saved.');
      }
      sprayBudgetGhs = amount;
      error = null;
    } catch (exception) {
      error = 'Cedi estimate could not be saved: $exception';
    }
    _notifyIfActive();
  }

  void addRecord(_RecordKind kind, double amount, String note) {
    records = [
      _FarmRecord(
        kind: kind,
        amount: amount,
        note: note.trim().isEmpty
            ? (kind == _RecordKind.income ? 'Farm income' : 'Farm expense')
            : note.trim(),
        recordedAt: DateTime.now(),
      ),
      ...records,
    ];
    _notifyIfActive();
    unawaited(_persistList(
      'farm_records',
      records.map((record) => record.toJson()),
      'Farm records',
    ));
  }

  bool hasUpcomingReminder(String label) => reminders.any(
        (reminder) =>
            reminder.label == label && reminder.dueAt.isAfter(DateTime.now()),
      );

  void scheduleSprayReminder(String label) {
    if (hasUpcomingReminder(label)) return;
    reminders = [
      _SprayReminder(
        label: label,
        dueAt: DateTime.now().add(const Duration(days: 21)),
      ),
      ...reminders,
    ];
    notifyListeners();
    unawaited(_persistList(
      'spray_reminders',
      reminders.map((reminder) => reminder.toJson()),
      'Spray reminders',
    ));
  }

  Future<void> _persistList(
    String key,
    Iterable<Map<String, Object>> values,
    String description,
  ) async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final saved = await preferences.setStringList(
        key,
        values.map(jsonEncode).toList(),
      );
      if (!saved) throw StateError('$description could not be saved.');
      error = null;
    } catch (exception) {
      error = '$description could not be saved: $exception';
    }
    notifyListeners();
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
  late final _FarmStore _store =
      _FarmStore(loadSavedData: widget.loadSavedData);
  int _tabIndex = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_store.initialize());
  }

  @override
  void dispose() {
    _store.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _store,
      builder: (context, _) {
        if (!_store.loaded) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        const titles = [
          'Pod Doctor',
          'Water Guide',
          'Farm Records',
          'Tools & Profile',
        ];
        return Scaffold(
          appBar: AppBar(
            title: Text(titles[_tabIndex]),
            backgroundColor: _forestGreen,
            foregroundColor: Colors.white,
          ),
          body: IndexedStack(
            index: _tabIndex,
            children: [
              _MaterialPodDoctorTab(
                loadModel: widget.loadModel,
                store: _store,
              ),
              _MaterialWaterGuideTab(store: _store),
              _MaterialFarmRecordsTab(store: _store),
              _MaterialToolsProfileTab(store: _store),
            ],
          ),
          bottomNavigationBar: NavigationBarTheme(
            data: NavigationBarThemeData(
              labelTextStyle: MaterialStateProperty.resolveWith(
                (states) => TextStyle(
                  color: states.contains(MaterialState.selected)
                      ? Colors.white
                      : _inactiveGreen,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            child: NavigationBar(
              backgroundColor: _forestGreen,
              indicatorColor: const Color(0xFF2E7D32),
              selectedIndex: _tabIndex,
              onDestinationSelected: (index) =>
                  setState(() => _tabIndex = index),
              labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.health_and_safety_outlined,
                      color: _inactiveGreen),
                  selectedIcon:
                      Icon(Icons.health_and_safety, color: Colors.white),
                  label: 'Pod Doctor',
                ),
                NavigationDestination(
                  icon: Icon(Icons.water_drop_outlined, color: _inactiveGreen),
                  selectedIcon: Icon(Icons.water_drop, color: Colors.white),
                  label: 'Water Guide',
                ),
                NavigationDestination(
                  icon:
                      Icon(Icons.receipt_long_outlined, color: _inactiveGreen),
                  selectedIcon: Icon(Icons.receipt_long, color: Colors.white),
                  label: 'Farm Records',
                ),
                NavigationDestination(
                  icon: Icon(Icons.build_outlined, color: _inactiveGreen),
                  selectedIcon: Icon(Icons.build, color: Colors.white),
                  label: 'Tools & Profile',
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _MaterialPodDoctorTab extends StatefulWidget {
  const _MaterialPodDoctorTab({
    required this.loadModel,
    required this.store,
  });

  final bool loadModel;
  final _FarmStore store;

  @override
  State<_MaterialPodDoctorTab> createState() => _MaterialPodDoctorTabState();
}

class _MaterialPodDoctorTabState extends State<_MaterialPodDoctorTab> {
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
    final prediction = await _session.analyze();
    if (prediction != null) widget.store.addScan(prediction);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _session,
      builder: (context, _) {
        final prediction = _session.prediction;
        final image = _session.image;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _MaterialErrorBanner(store: widget.store),
            _MaterialStatusCard(session: _session),
            const SizedBox(height: 12),
            _PhotoPreview(image: image),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _session.scanning
                        ? null
                        : () => _session.selectImage(ImageSource.camera),
                    icon: const Icon(Icons.camera_alt_outlined),
                    label: const Text('Take photo'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _session.scanning
                        ? null
                        : () => _session.selectImage(ImageSource.gallery),
                    icon: const Icon(Icons.photo_library_outlined),
                    label: const Text('Choose photo'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: !_session.isReady || image == null || _session.scanning
                  ? null
                  : _analyze,
              icon: _session.scanning
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.search),
              label:
                  Text(_session.scanning ? 'Checking photo...' : 'Check photo'),
            ),
            if (_session.error != null) ...[
              const SizedBox(height: 10),
              _InlineError(_session.error!),
            ],
            if (prediction != null) ...[
              const SizedBox(height: 14),
              if (prediction.label == 'non_cocoa')
                const Text(
                  _nonCocoaMessage,
                  style: TextStyle(color: _charcoal),
                )
              else
                _MaterialDiagnosisCard(
                  prediction: prediction,
                  onScheduleReminder: () {
                    widget.store.scheduleSprayReminder(prediction.label);
                  },
                  reminderScheduled:
                      widget.store.hasUpcomingReminder(prediction.label),
                ),
            ],
            const SizedBox(height: 14),
            _MaterialBudgetCard(store: widget.store),
          ],
        );
      },
    );
  }
}

class _PhotoPreview extends StatelessWidget {
  const _PhotoPreview({required this.image});

  final XFile? image;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 210,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _inactiveGreen),
      ),
      clipBehavior: Clip.antiAlias,
      child: image == null
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.add_a_photo_outlined,
                        size: 38, color: _forestGreen),
                    SizedBox(height: 8),
                    Text(
                      'Take or choose a clear photo of one cocoa pod or leaf.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: _charcoal),
                    ),
                  ],
                ),
              ),
            )
          : Image.file(File(image!.path), fit: BoxFit.cover),
    );
  }
}

class _MaterialStatusCard extends StatelessWidget {
  const _MaterialStatusCard({required this.session});

  final _ScanSession session;

  @override
  Widget build(BuildContext context) {
    final message = session.loading
        ? 'Preparing the offline cocoa checker...'
        : session.isReady
            ? 'Ready to check photos offline'
            : session.error ?? 'The model is unavailable.';
    return _MaterialCard(
      child: Row(
        children: [
          Icon(
            session.isReady ? Icons.check_circle_outline : Icons.info_outline,
            color: _forestGreen,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(color: _charcoal),
            ),
          ),
        ],
      ),
    );
  }
}

class _MaterialDiagnosisCard extends StatelessWidget {
  const _MaterialDiagnosisCard({
    required this.prediction,
    required this.onScheduleReminder,
    required this.reminderScheduled,
  });

  final CocoaPrediction prediction;
  final VoidCallback onScheduleReminder;
  final bool reminderScheduled;

  @override
  Widget build(BuildContext context) {
    final advice = _cocoaAdvice[prediction.label];
    final diseased = prediction.label == 'black_pod_rot' ||
        prediction.label == 'pod_borer' ||
        prediction.label == 'cocoa_leaf_disease';
    return _MaterialCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            prediction.isLowConfidence
                ? 'Photo unclear - try again'
                : advice?.title ?? 'Model result',
            style: const TextStyle(
              color: _charcoal,
              fontSize: 20,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Confidence: ${(prediction.score * 100).toStringAsFixed(1)}%',
            style: const TextStyle(color: _charcoal),
          ),
          const SizedBox(height: 8),
          Text(
            prediction.isLowConfidence
                ? 'Move closer, use good daylight, and focus on one pod or leaf. Ask an extension officer to confirm any concern.'
                : advice?.recommendation ??
                    'Ask a local extension officer for advice.',
            style: const TextStyle(color: _charcoal),
          ),
          const SizedBox(height: 8),
          const Text(
            'This is a screening aid, not a confirmed diagnosis.',
            style: TextStyle(color: _charcoal, fontSize: 12),
          ),
          if (diseased) ...[
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: reminderScheduled ? null : onScheduleReminder,
              icon: const Icon(Icons.event_available_outlined),
              label: Text(
                reminderScheduled
                    ? '3-Week Reminder Saved'
                    : 'Schedule 3-Week Spray Reminder (+21 Days)',
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MaterialBudgetCard extends StatefulWidget {
  const _MaterialBudgetCard({required this.store});

  final _FarmStore store;

  @override
  State<_MaterialBudgetCard> createState() => _MaterialBudgetCardState();
}

class _MaterialBudgetCardState extends State<_MaterialBudgetCard> {
  late final TextEditingController _budgetController = TextEditingController(
    text: widget.store.sprayBudgetGhs.toStringAsFixed(2),
  );

  @override
  void dispose() {
    _budgetController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _MaterialCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Illustrative Cedi budget',
            style: TextStyle(
              color: _charcoal,
              fontWeight: FontWeight.bold,
              fontSize: 17,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Example motorized sprayer hire estimate for one acre. Edit it to match local rates.',
            style: TextStyle(color: _charcoal),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('spray-budget'),
            controller: _budgetController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Budget per acre',
              prefixText: 'GHS ',
              labelStyle: TextStyle(color: _charcoal),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () =>
                  widget.store.saveSprayBudget(_budgetController.text),
              child: const Text('Save Cedi estimate'),
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Illustrative motorized sprayer range: GHS 30-80/acre. Chemicals, labor, and treatment costs are not included. Confirm local rates and treatment with an extension officer.',
            style: TextStyle(color: _charcoal, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _MaterialWaterGuideTab extends StatelessWidget {
  const _MaterialWaterGuideTab({required this.store});

  final _FarmStore store;

  @override
  Widget build(BuildContext context) {
    final state = _soilState(store.moisture);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _MaterialErrorBanner(store: store),
        _MaterialCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'How does the soil feel?',
                style: TextStyle(
                  color: _charcoal,
                  fontSize: 19,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _SoilPresetButton(
                    label: 'Dry Soil',
                    selected: store.moisture < 35,
                    onPressed: () => store.setMoisture(20),
                  ),
                  _SoilPresetButton(
                    label: 'Normal',
                    selected: store.moisture >= 35 && store.moisture <= 65,
                    onPressed: () => store.setMoisture(50),
                  ),
                  _SoilPresetButton(
                    label: 'Wet Soil',
                    selected: store.moisture > 65,
                    onPressed: () => store.setMoisture(80),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Text(
                'Moisture guide: ${store.moisture.round()}%',
                style: const TextStyle(
                  color: _charcoal,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Slider(
                value: store.moisture,
                min: 0,
                max: 100,
                activeColor: _forestGreen,
                label: '${store.moisture.round()}%',
                onChanged: (value) => store.setMoisture(value, persist: false),
                onChangeEnd: (value) => store.setMoisture(value),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _MaterialCard(
          child: _WaterInstruction(state: state),
        ),
        const SizedBox(height: 8),
        const Text(
          'This is a manual guide, not a sensor reading. Check soil near the active roots and follow local agronomy advice.',
          style: TextStyle(color: _charcoal, fontSize: 13),
        ),
      ],
    );
  }
}

class _SoilPresetButton extends StatelessWidget {
  const _SoilPresetButton({
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        foregroundColor: _charcoal,
        backgroundColor: selected ? _inactiveGreen : Colors.white,
        side: const BorderSide(color: _forestGreen),
      ),
      child: Text(label),
    );
  }
}

class _SoilState {
  const _SoilState(this.label, this.instruction);

  final String label;
  final String instruction;
}

_SoilState _soilState(double moisture) {
  if (moisture < 35) {
    return const _SoilState(
      'Dry Soil',
      'The soil may be dry. Check around the active roots; if it is dry there too, water slowly and avoid washing soil away.',
    );
  }
  if (moisture > 65) {
    return const _SoilState(
      'Wet Soil',
      'Hold off watering for now. Check that water can drain away and look again before the next watering.',
    );
  }
  return const _SoilState(
    'Normal',
    'Moisture looks moderate. Check the soil and weather before watering; avoid watering just by habit.',
  );
}

class _WaterInstruction extends StatelessWidget {
  const _WaterInstruction({required this.state});

  final _SoilState state;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          state.label,
          style: const TextStyle(
            color: _forestGreen,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 6),
        Text(state.instruction, style: const TextStyle(color: _charcoal)),
      ],
    );
  }
}

class _MaterialFarmRecordsTab extends StatelessWidget {
  const _MaterialFarmRecordsTab({required this.store});

  final _FarmStore store;

  @override
  Widget build(BuildContext context) {
    final income = store.records
        .where((record) => record.kind == _RecordKind.income)
        .fold<double>(0, (total, record) => total + record.amount);
    final expenses = store.records
        .where((record) => record.kind == _RecordKind.expense)
        .fold<double>(0, (total, record) => total + record.amount);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _MaterialErrorBanner(store: store),
        _MaterialCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _MoneySummaryRow(label: 'GHS Income', amount: income),
              _MoneySummaryRow(label: 'GHS Expenses', amount: expenses),
              const Divider(),
              _MoneySummaryRow(
                label: 'Profit',
                amount: income - expenses,
                bold: true,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: () => _showMaterialRecordDialog(context, store),
          icon: const Icon(Icons.add),
          label: const Text('Add Record'),
        ),
        const SizedBox(height: 16),
        const Text(
          'Saved 3-Week Spraying Reminders',
          style: TextStyle(
            color: _charcoal,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        if (store.reminders.isEmpty)
          const _MaterialCard(
            child: Text(
              'No spray reminders saved. You can schedule one after a disease scan.',
              style: TextStyle(color: _charcoal),
            ),
          )
        else
          for (final reminder in store.reminders)
            _MaterialCard(
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event, color: _forestGreen),
                title: Text(
                  '${_labelFor(reminder.label)} follow-up',
                  style: const TextStyle(color: _charcoal),
                ),
                subtitle: Text(
                  'Due ${_formatDate(reminder.dueAt)} (+21 days)',
                  style: const TextStyle(color: _charcoal),
                ),
              ),
            ),
        const SizedBox(height: 14),
        const Text(
          'Recent farm records',
          style: TextStyle(
            color: _charcoal,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        if (store.records.isEmpty)
          const _MaterialCard(
            child: Text(
              'Your income and expenses will appear here after you add a record.',
              style: TextStyle(color: _charcoal),
            ),
          )
        else
          for (final record in store.records)
            _MaterialCard(
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  record.kind == _RecordKind.income
                      ? Icons.south_west
                      : Icons.north_east,
                  color: _forestGreen,
                ),
                title: Text(
                  record.note,
                  style: const TextStyle(color: _charcoal),
                ),
                subtitle: Text(
                  _formatDate(record.recordedAt),
                  style: const TextStyle(color: _charcoal),
                ),
                trailing: Text(
                  '${record.kind == _RecordKind.income ? '+' : '-'} GHS ${record.amount.toStringAsFixed(2)}',
                  style: const TextStyle(
                    color: _charcoal,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
      ],
    );
  }
}

class _MoneySummaryRow extends StatelessWidget {
  const _MoneySummaryRow({
    required this.label,
    required this.amount,
    this.bold = false,
  });

  final String label;
  final double amount;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      color: _charcoal,
      fontWeight: bold ? FontWeight.bold : FontWeight.normal,
      fontSize: bold ? 17 : 15,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: style),
          Text('GHS ${amount.toStringAsFixed(2)}', style: style),
        ],
      ),
    );
  }
}

Future<void> _showMaterialRecordDialog(
  BuildContext context,
  _FarmStore store,
) =>
    showDialog<void>(
      context: context,
      builder: (context) => _MaterialRecordDialog(store: store),
    );

class _MaterialRecordDialog extends StatefulWidget {
  const _MaterialRecordDialog({required this.store});

  final _FarmStore store;

  @override
  State<_MaterialRecordDialog> createState() => _MaterialRecordDialogState();
}

class _MaterialRecordDialogState extends State<_MaterialRecordDialog> {
  final TextEditingController _amountController = TextEditingController();
  final TextEditingController _noteController = TextEditingController();
  _RecordKind _kind = _RecordKind.income;
  String? _error;

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  void _save() {
    final amount = double.tryParse(_amountController.text.trim());
    if (amount == null || !amount.isFinite || amount <= 0) {
      setState(() => _error = 'Enter an amount greater than 0.');
      return;
    }
    widget.store.addRecord(_kind, amount, _noteController.text);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Colors.white,
      scrollable: true,
      title: const Text(
        'Add farm record',
        style: TextStyle(color: _charcoal),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SegmentedButton<_RecordKind>(
            segments: const [
              ButtonSegment(
                value: _RecordKind.income,
                label: Text('Income'),
              ),
              ButtonSegment(
                value: _RecordKind.expense,
                label: Text('Expense'),
              ),
            ],
            selected: {_kind},
            onSelectionChanged: (selection) =>
                setState(() => _kind = selection.first),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _amountController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Amount in GHS',
              labelStyle: TextStyle(color: _charcoal),
            ),
          ),
          TextField(
            controller: _noteController,
            decoration: const InputDecoration(
              labelText: 'What was it for?',
              labelStyle: TextStyle(color: _charcoal),
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _error!,
                style: const TextStyle(color: Color(0xFFB3261E)),
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _MaterialToolsProfileTab extends StatefulWidget {
  const _MaterialToolsProfileTab({required this.store});

  final _FarmStore store;

  @override
  State<_MaterialToolsProfileTab> createState() =>
      _MaterialToolsProfileTabState();
}

class _MaterialToolsProfileTabState extends State<_MaterialToolsProfileTab> {
  late final TextEditingController _nameController =
      TextEditingController(text: widget.store.name);
  late final TextEditingController _districtController =
      TextEditingController(text: widget.store.district);
  late String _role = widget.store.role;
  late String _language = widget.store.language;

  @override
  void dispose() {
    _nameController.dispose();
    _districtController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    return ListView(
      key: const ValueKey('tools-profile-list'),
      padding: const EdgeInsets.all(16),
      children: [
        _MaterialErrorBanner(store: store),
        const Text(
          'Sprayer & Irrigation Pump Rental Guide',
          style: TextStyle(
            color: _charcoal,
            fontWeight: FontWeight.bold,
            fontSize: 18,
          ),
        ),
        const SizedBox(height: 8),
        const _MaterialCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _RentalRateLine(
                label: 'Knapsack sprayer',
                rate: 'GHS 15-25 / day',
              ),
              _RentalRateLine(
                label: 'Motorized sprayer',
                rate: 'GHS 30-80 / acre',
              ),
              _RentalRateLine(
                label: 'Irrigation pump',
                rate: 'GHS 50-100 / day',
              ),
              _RentalRateLine(
                label: 'Aboboyaa transport',
                rate: 'GHS 80-150 / trip',
              ),
              SizedBox(height: 6),
              Text(
                'Illustrative local estimates; ask nearby providers for current rates, fuel, and delivery charges.',
                style: TextStyle(color: _charcoal, fontSize: 12),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'Farmer / Officer Profile',
          style: TextStyle(
            color: _charcoal,
            fontWeight: FontWeight.bold,
            fontSize: 18,
          ),
        ),
        const SizedBox(height: 8),
        _MaterialCard(
          child: Column(
            children: [
              DropdownButtonFormField<String>(
                value: _role,
                decoration: const InputDecoration(
                  labelText: 'Profile type',
                  labelStyle: TextStyle(color: _charcoal),
                ),
                items: const [
                  DropdownMenuItem(value: 'Farmer', child: Text('Farmer')),
                  DropdownMenuItem(value: 'Officer', child: Text('Officer')),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _role = value);
                },
              ),
              TextField(
                key: const ValueKey('profile-name'),
                controller: _nameController,
                decoration: const InputDecoration(
                  labelText: 'Name',
                  labelStyle: TextStyle(color: _charcoal),
                ),
              ),
              TextField(
                key: const ValueKey('profile-district'),
                controller: _districtController,
                decoration: const InputDecoration(
                  labelText: 'District',
                  labelStyle: TextStyle(color: _charcoal),
                ),
              ),
              DropdownButtonFormField<String>(
                value: _language,
                decoration: const InputDecoration(
                  labelText: 'Preferred language',
                  labelStyle: TextStyle(color: _charcoal),
                ),
                items: const [
                  DropdownMenuItem(value: 'English', child: Text('English')),
                  DropdownMenuItem(value: 'Twi', child: Text('Twi')),
                  DropdownMenuItem(value: 'Ewe', child: Text('Ewe')),
                  DropdownMenuItem(value: 'Hausa', child: Text('Hausa')),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _language = value);
                },
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () => store.saveProfile(
                    name: _nameController.text,
                    district: _districtController.text,
                    role: _role,
                    language: _language,
                  ),
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('Save profile'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'Past pod checks',
          style: TextStyle(
            color: _charcoal,
            fontWeight: FontWeight.bold,
            fontSize: 18,
          ),
        ),
        const SizedBox(height: 8),
        if (store.scans.isEmpty)
          const _MaterialCard(
            child: Text(
              'Your saved scan history will appear here.',
              style: TextStyle(color: _charcoal),
            ),
          )
        else
          for (final scan in store.scans)
            _MaterialCard(
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.search, color: _forestGreen),
                title: Text(
                  _labelFor(scan.label),
                  style: const TextStyle(color: _charcoal),
                ),
                subtitle: Text(
                  '${scan.confidence.toStringAsFixed(1)}% confidence - ${_formatDate(scan.scannedAt)}',
                  style: const TextStyle(color: _charcoal),
                ),
              ),
            ),
      ],
    );
  }
}

class _RentalRateLine extends StatelessWidget {
  const _RentalRateLine({required this.label, required this.rate});

  final String label;
  final String rate;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(
              child: Text(label, style: const TextStyle(color: _charcoal))),
          Text(
            rate,
            style: const TextStyle(
              color: _charcoal,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class OfficerCupertinoHome extends StatefulWidget {
  const OfficerCupertinoHome({
    super.key,
    this.loadModel = true,
    this.loadSavedData = true,
  });

  final bool loadModel;
  final bool loadSavedData;

  @override
  State<OfficerCupertinoHome> createState() => _OfficerCupertinoHomeState();
}

class _OfficerCupertinoHomeState extends State<OfficerCupertinoHome> {
  late final _FarmStore _store =
      _FarmStore(loadSavedData: widget.loadSavedData);

  @override
  void initState() {
    super.initState();
    unawaited(_store.initialize());
  }

  @override
  void dispose() {
    _store.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _store,
      builder: (context, _) {
        if (!_store.loaded) {
          return const CupertinoPageScaffold(
            child: Center(child: CupertinoActivityIndicator()),
          );
        }
        return CupertinoTabScaffold(
          tabBar: CupertinoTabBar(
            backgroundColor: _forestGreen,
            activeColor: CupertinoColors.white,
            inactiveColor: _inactiveGreen,
            items: const [
              BottomNavigationBarItem(
                icon: Icon(CupertinoIcons.heart),
                label: 'Pod Doctor',
              ),
              BottomNavigationBarItem(
                icon: Icon(CupertinoIcons.drop),
                label: 'Water Guide',
              ),
              BottomNavigationBarItem(
                icon: Icon(CupertinoIcons.doc_text),
                label: 'Farm Records',
              ),
              BottomNavigationBarItem(
                icon: Icon(CupertinoIcons.wrench),
                label: 'Tools & Profile',
              ),
            ],
          ),
          tabBuilder: (context, index) => CupertinoTabView(
            builder: (context) => _CupertinoFarmPage(
              index: index,
              store: _store,
              loadModel: widget.loadModel,
            ),
          ),
        );
      },
    );
  }
}

class _CupertinoFarmPage extends StatelessWidget {
  const _CupertinoFarmPage({
    required this.index,
    required this.store,
    required this.loadModel,
  });

  final int index;
  final _FarmStore store;
  final bool loadModel;

  static const _titles = [
    'Pod Doctor',
    'Water Guide',
    'Farm Records',
    'Tools & Profile',
  ];

  @override
  Widget build(BuildContext context) {
    final Widget body = switch (index) {
      0 => _CupertinoPodDoctorTab(loadModel: loadModel, store: store),
      1 => _CupertinoWaterGuideTab(store: store),
      2 => _CupertinoFarmRecordsTab(store: store),
      _ => _CupertinoToolsProfileTab(store: store),
    };
    return CupertinoPageScaffold(
      navigationBar: CupertinoNavigationBar(
        backgroundColor: _forestGreen,
        automaticBackgroundVisibility: false,
        brightness: Brightness.dark,
        middle: Text(
          _titles[index],
          style: const TextStyle(
            color: CupertinoColors.white,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (store.error != null) _CupertinoErrorBanner(store.error!),
            body,
          ],
        ),
      ),
    );
  }
}

class _CupertinoPodDoctorTab extends StatefulWidget {
  const _CupertinoPodDoctorTab({
    required this.loadModel,
    required this.store,
  });

  final bool loadModel;
  final _FarmStore store;

  @override
  State<_CupertinoPodDoctorTab> createState() => _CupertinoPodDoctorTabState();
}

class _CupertinoPodDoctorTabState extends State<_CupertinoPodDoctorTab> {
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
    final prediction = await _session.analyze();
    if (prediction != null) widget.store.addScan(prediction);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _session,
      builder: (context, _) {
        final prediction = _session.prediction;
        final image = _session.image;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _CupertinoStatusCard(session: _session),
            const SizedBox(height: 12),
            _CupertinoPhotoPreview(image: image),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: CupertinoButton.filled(
                    onPressed: _session.scanning
                        ? null
                        : () => _session.selectImage(ImageSource.camera),
                    child: const Text('Take photo'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: CupertinoButton(
                    color: _forestGreen,
                    onPressed: _session.scanning
                        ? null
                        : () => _session.selectImage(ImageSource.gallery),
                    child: const Text('Choose photo'),
                  ),
                ),
              ],
            ),
            CupertinoButton.filled(
              onPressed: !_session.isReady || image == null || _session.scanning
                  ? null
                  : _analyze,
              child: Text(
                _session.scanning ? 'Checking photo...' : 'Check photo',
              ),
            ),
            if (_session.error != null) _CupertinoErrorBanner(_session.error!),
            if (prediction != null) ...[
              if (prediction.label == 'non_cocoa')
                const Padding(
                  padding: EdgeInsets.only(top: 10),
                  child: Text(
                    _nonCocoaMessage,
                    style: TextStyle(color: _charcoal),
                  ),
                )
              else
                _CupertinoDiagnosisCard(
                  prediction: prediction,
                  reminderScheduled:
                      widget.store.hasUpcomingReminder(prediction.label),
                  onScheduleReminder: () {
                    widget.store.scheduleSprayReminder(prediction.label);
                  },
                ),
            ],
            const SizedBox(height: 10),
            _CupertinoBudgetCard(store: widget.store),
          ],
        );
      },
    );
  }
}

class _CupertinoStatusCard extends StatelessWidget {
  const _CupertinoStatusCard({required this.session});

  final _ScanSession session;

  @override
  Widget build(BuildContext context) {
    final message = session.loading
        ? 'Preparing the offline cocoa checker...'
        : session.isReady
            ? 'Ready to check photos offline'
            : session.error ?? 'The model is unavailable.';
    return _CupertinoCard(
      child: Row(
        children: [
          const Icon(CupertinoIcons.check_mark_circled, color: _forestGreen),
          const SizedBox(width: 9),
          Expanded(
            child: Text(message, style: const TextStyle(color: _charcoal)),
          ),
        ],
      ),
    );
  }
}

class _CupertinoPhotoPreview extends StatelessWidget {
  const _CupertinoPhotoPreview({required this.image});

  final XFile? image;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 205,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _inactiveGreen),
      ),
      child: image == null
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(CupertinoIcons.camera, size: 34, color: _forestGreen),
                    SizedBox(height: 8),
                    Text(
                      'Take or choose a clear photo of one cocoa pod or leaf.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: _charcoal),
                    ),
                  ],
                ),
              ),
            )
          : Image.file(File(image!.path), fit: BoxFit.cover),
    );
  }
}

class _CupertinoDiagnosisCard extends StatelessWidget {
  const _CupertinoDiagnosisCard({
    required this.prediction,
    required this.reminderScheduled,
    required this.onScheduleReminder,
  });

  final CocoaPrediction prediction;
  final bool reminderScheduled;
  final VoidCallback onScheduleReminder;

  @override
  Widget build(BuildContext context) {
    final advice = _cocoaAdvice[prediction.label];
    final diseased = prediction.label == 'black_pod_rot' ||
        prediction.label == 'pod_borer' ||
        prediction.label == 'cocoa_leaf_disease';
    return _CupertinoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            prediction.isLowConfidence
                ? 'Photo unclear - try again'
                : advice?.title ?? 'Model result',
            style: const TextStyle(
              color: _charcoal,
              fontSize: 19,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Confidence: ${(prediction.score * 100).toStringAsFixed(1)}%',
            style: const TextStyle(color: _charcoal),
          ),
          const SizedBox(height: 8),
          Text(
            prediction.isLowConfidence
                ? 'Move closer, use good daylight, and focus on one pod or leaf. Ask an extension officer to confirm any concern.'
                : advice?.recommendation ??
                    'Ask a local extension officer for advice.',
            style: const TextStyle(color: _charcoal),
          ),
          const SizedBox(height: 8),
          const Text(
            'This is a screening aid, not a confirmed diagnosis.',
            style: TextStyle(color: _charcoal, fontSize: 12),
          ),
          if (diseased) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: CupertinoButton.filled(
                onPressed: reminderScheduled ? null : onScheduleReminder,
                child: Text(
                  reminderScheduled
                      ? '3-Week Reminder Saved'
                      : 'Schedule 3-Week Spray Reminder (+21 Days)',
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CupertinoBudgetCard extends StatefulWidget {
  const _CupertinoBudgetCard({required this.store});

  final _FarmStore store;

  @override
  State<_CupertinoBudgetCard> createState() => _CupertinoBudgetCardState();
}

class _CupertinoBudgetCardState extends State<_CupertinoBudgetCard> {
  late final TextEditingController _budgetController = TextEditingController(
    text: widget.store.sprayBudgetGhs.toStringAsFixed(2),
  );

  @override
  void dispose() {
    _budgetController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _CupertinoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Illustrative Cedi budget',
            style: TextStyle(
              color: _charcoal,
              fontSize: 17,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Example motorized sprayer hire estimate for one acre. Edit it to match local rates.',
            style: TextStyle(color: _charcoal),
          ),
          const SizedBox(height: 8),
          CupertinoTextField(
            key: const ValueKey('spray-budget'),
            controller: _budgetController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            prefix: const Padding(
              padding: EdgeInsets.only(left: 10),
              child: Text('GHS ', style: TextStyle(color: _charcoal)),
            ),
            placeholder: 'Budget per acre',
            placeholderStyle: const TextStyle(color: _charcoal),
            style: const TextStyle(color: _charcoal),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: CupertinoButton.filled(
              onPressed: () =>
                  widget.store.saveSprayBudget(_budgetController.text),
              child: const Text('Save Cedi estimate'),
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Illustrative motorized sprayer range: GHS 30-80/acre. Chemicals, labor, and treatment costs are not included. Confirm local rates and treatment with an extension officer.',
            style: TextStyle(color: _charcoal, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _CupertinoWaterGuideTab extends StatelessWidget {
  const _CupertinoWaterGuideTab({required this.store});

  final _FarmStore store;

  @override
  Widget build(BuildContext context) {
    final state = _soilState(store.moisture);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _CupertinoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'How does the soil feel?',
                style: TextStyle(
                  color: _charcoal,
                  fontSize: 19,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _CupertinoPresetButton(
                      label: 'Dry Soil',
                      selected: store.moisture < 35,
                      onPressed: () => store.setMoisture(20),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: _CupertinoPresetButton(
                      label: 'Normal',
                      selected: store.moisture >= 35 && store.moisture <= 65,
                      onPressed: () => store.setMoisture(50),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: _CupertinoPresetButton(
                      label: 'Wet Soil',
                      selected: store.moisture > 65,
                      onPressed: () => store.setMoisture(80),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                'Moisture guide: ${store.moisture.round()}%',
                style: const TextStyle(
                  color: _charcoal,
                  fontWeight: FontWeight.w600,
                ),
              ),
              CupertinoSlider(
                value: store.moisture,
                min: 0,
                max: 100,
                activeColor: _forestGreen,
                onChanged: (value) => store.setMoisture(value, persist: false),
                onChangeEnd: (value) => store.setMoisture(value),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _CupertinoCard(child: _WaterInstruction(state: state)),
        const SizedBox(height: 8),
        const Text(
          'This is a manual guide, not a sensor reading. Check soil near the active roots and follow local agronomy advice.',
          style: TextStyle(color: _charcoal, fontSize: 13),
        ),
      ],
    );
  }
}

class _CupertinoPresetButton extends StatelessWidget {
  const _CupertinoPresetButton({
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return CupertinoButton(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 8),
      color: selected ? _forestGreen : Colors.white,
      borderRadius: BorderRadius.circular(10),
      onPressed: onPressed,
      child: Text(
        label,
        style: TextStyle(
          color: selected ? Colors.white : _charcoal,
          fontSize: 13,
        ),
      ),
    );
  }
}

class _CupertinoFarmRecordsTab extends StatelessWidget {
  const _CupertinoFarmRecordsTab({required this.store});

  final _FarmStore store;

  @override
  Widget build(BuildContext context) {
    final income = store.records
        .where((record) => record.kind == _RecordKind.income)
        .fold<double>(0, (total, record) => total + record.amount);
    final expenses = store.records
        .where((record) => record.kind == _RecordKind.expense)
        .fold<double>(0, (total, record) => total + record.amount);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _CupertinoCard(
          child: Column(
            children: [
              _MoneySummaryRow(label: 'GHS Income', amount: income),
              _MoneySummaryRow(label: 'GHS Expenses', amount: expenses),
              const Divider(),
              _MoneySummaryRow(
                label: 'Profit',
                amount: income - expenses,
                bold: true,
              ),
            ],
          ),
        ),
        CupertinoButton.filled(
          onPressed: () => _showCupertinoRecordDialog(context, store),
          child: const Text('Add Record'),
        ),
        const SizedBox(height: 8),
        const Text(
          'Saved 3-Week Spraying Reminders',
          style: TextStyle(
            color: _charcoal,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 6),
        if (store.reminders.isEmpty)
          const _CupertinoCard(
            child: Text(
              'No spray reminders saved. You can schedule one after a disease scan.',
              style: TextStyle(color: _charcoal),
            ),
          )
        else
          for (final reminder in store.reminders)
            _CupertinoCard(
              child: Row(
                children: [
                  const Icon(CupertinoIcons.calendar, color: _forestGreen),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${_labelFor(reminder.label)} follow-up',
                          style: const TextStyle(
                            color: _charcoal,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          'Due ${_formatDate(reminder.dueAt)} (+21 days)',
                          style: const TextStyle(color: _charcoal),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        const SizedBox(height: 12),
        const Text(
          'Recent farm records',
          style: TextStyle(
            color: _charcoal,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 6),
        if (store.records.isEmpty)
          const _CupertinoCard(
            child: Text(
              'Your income and expenses will appear here after you add a record.',
              style: TextStyle(color: _charcoal),
            ),
          )
        else
          for (final record in store.records)
            _CupertinoCard(
              child: Row(
                children: [
                  Icon(
                    record.kind == _RecordKind.income
                        ? CupertinoIcons.arrow_down_left
                        : CupertinoIcons.arrow_up_right,
                    color: _forestGreen,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          record.note,
                          style: const TextStyle(
                            color: _charcoal,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          _formatDate(record.recordedAt),
                          style: const TextStyle(color: _charcoal),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '${record.kind == _RecordKind.income ? '+' : '-'} GHS ${record.amount.toStringAsFixed(2)}',
                    style: const TextStyle(
                      color: _charcoal,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
      ],
    );
  }
}

Future<void> _showCupertinoRecordDialog(
  BuildContext context,
  _FarmStore store,
) =>
    showCupertinoDialog<void>(
      context: context,
      builder: (context) => _CupertinoRecordDialog(store: store),
    );

class _CupertinoRecordDialog extends StatefulWidget {
  const _CupertinoRecordDialog({required this.store});

  final _FarmStore store;

  @override
  State<_CupertinoRecordDialog> createState() => _CupertinoRecordDialogState();
}

class _CupertinoRecordDialogState extends State<_CupertinoRecordDialog> {
  final TextEditingController _amountController = TextEditingController();
  final TextEditingController _noteController = TextEditingController();
  _RecordKind _kind = _RecordKind.income;
  String? _error;

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  void _save() {
    final amount = double.tryParse(_amountController.text.trim());
    if (amount == null || !amount.isFinite || amount <= 0) {
      setState(() => _error = 'Enter an amount greater than 0.');
      return;
    }
    widget.store.addRecord(_kind, amount, _noteController.text);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return CupertinoAlertDialog(
      title: const Text('Add farm record'),
      content: Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(
          children: [
            CupertinoSegmentedControl<_RecordKind>(
              groupValue: _kind,
              children: const {
                _RecordKind.income: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 7, vertical: 6),
                  child: Text('Income'),
                ),
                _RecordKind.expense: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 7, vertical: 6),
                  child: Text('Expense'),
                ),
              },
              onValueChanged: (value) => setState(() => _kind = value),
            ),
            const SizedBox(height: 10),
            CupertinoTextField(
              controller: _amountController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              placeholder: 'Amount in GHS',
              placeholderStyle: const TextStyle(color: _charcoal),
              style: const TextStyle(color: _charcoal),
            ),
            const SizedBox(height: 8),
            CupertinoTextField(
              controller: _noteController,
              placeholder: 'What was it for?',
              placeholderStyle: const TextStyle(color: _charcoal),
              style: const TextStyle(color: _charcoal),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  style: const TextStyle(color: Color(0xFFB3261E)),
                ),
              ),
          ],
        ),
      ),
      actions: [
        CupertinoDialogAction(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        CupertinoDialogAction(
          onPressed: _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _CupertinoToolsProfileTab extends StatefulWidget {
  const _CupertinoToolsProfileTab({required this.store});

  final _FarmStore store;

  @override
  State<_CupertinoToolsProfileTab> createState() =>
      _CupertinoToolsProfileTabState();
}

class _CupertinoToolsProfileTabState extends State<_CupertinoToolsProfileTab> {
  late final TextEditingController _nameController =
      TextEditingController(text: widget.store.name);
  late final TextEditingController _districtController =
      TextEditingController(text: widget.store.district);
  late String _role = widget.store.role;
  late String _language = widget.store.language;

  @override
  void dispose() {
    _nameController.dispose();
    _districtController.dispose();
    super.dispose();
  }

  void _selectLanguage() {
    showCupertinoModalPopup<void>(
      context: context,
      builder: (context) => CupertinoActionSheet(
        title: const Text('Preferred language'),
        actions: [
          for (final language in ['English', 'Twi', 'Ewe', 'Hausa'])
            CupertinoActionSheetAction(
              onPressed: () {
                setState(() => _language = language);
                Navigator.pop(context);
              },
              child: Text(language),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Sprayer & Irrigation Pump Rental Guide',
          style: TextStyle(
            color: _charcoal,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        const _CupertinoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _RentalRateLine(
                label: 'Knapsack sprayer',
                rate: 'GHS 15-25 / day',
              ),
              _RentalRateLine(
                label: 'Motorized sprayer',
                rate: 'GHS 30-80 / acre',
              ),
              _RentalRateLine(
                label: 'Irrigation pump',
                rate: 'GHS 50-100 / day',
              ),
              _RentalRateLine(
                label: 'Aboboyaa transport',
                rate: 'GHS 80-150 / trip',
              ),
              SizedBox(height: 6),
              Text(
                'Illustrative local estimates; ask nearby providers for current rates, fuel, and delivery charges.',
                style: TextStyle(color: _charcoal, fontSize: 12),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'Farmer / Officer Profile',
          style: TextStyle(
            color: _charcoal,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        _CupertinoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Profile type',
                style: TextStyle(color: _charcoal, fontSize: 13),
              ),
              const SizedBox(height: 5),
              CupertinoSlidingSegmentedControl<String>(
                groupValue: _role,
                children: const {
                  'Farmer': Padding(
                    padding: EdgeInsets.symmetric(vertical: 7),
                    child: Text('Farmer'),
                  ),
                  'Officer': Padding(
                    padding: EdgeInsets.symmetric(vertical: 7),
                    child: Text('Officer'),
                  ),
                },
                onValueChanged: (value) {
                  if (value != null) setState(() => _role = value);
                },
              ),
              const SizedBox(height: 10),
              CupertinoTextField(
                controller: _nameController,
                placeholder: 'Name',
                placeholderStyle: const TextStyle(color: _charcoal),
                style: const TextStyle(color: _charcoal),
              ),
              const SizedBox(height: 8),
              CupertinoTextField(
                controller: _districtController,
                placeholder: 'District',
                placeholderStyle: const TextStyle(color: _charcoal),
                style: const TextStyle(color: _charcoal),
              ),
              const SizedBox(height: 8),
              CupertinoButton(
                padding: const EdgeInsets.symmetric(vertical: 8),
                onPressed: _selectLanguage,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Language: $_language',
                    style: const TextStyle(color: _forestGreen),
                  ),
                ),
              ),
              CupertinoButton.filled(
                onPressed: () => store.saveProfile(
                  name: _nameController.text,
                  district: _districtController.text,
                  role: _role,
                  language: _language,
                ),
                child: const Text('Save profile'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'Past pod checks',
          style: TextStyle(
            color: _charcoal,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        if (store.scans.isEmpty)
          const _CupertinoCard(
            child: Text(
              'Your saved scan history will appear here.',
              style: TextStyle(color: _charcoal),
            ),
          )
        else
          for (final scan in store.scans)
            _CupertinoCard(
              child: Row(
                children: [
                  const Icon(CupertinoIcons.search, color: _forestGreen),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _labelFor(scan.label),
                          style: const TextStyle(
                            color: _charcoal,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '${scan.confidence.toStringAsFixed(1)}% confidence - ${_formatDate(scan.scannedAt)}',
                          style: const TextStyle(color: _charcoal),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
      ],
    );
  }
}

class _MaterialCard extends StatelessWidget {
  const _MaterialCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [
          BoxShadow(
            color: Color(0x10000000),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _CupertinoCard extends StatelessWidget {
  const _CupertinoCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [
          BoxShadow(
            color: Color(0x10000000),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _MaterialErrorBanner extends StatelessWidget {
  const _MaterialErrorBanner({required this.store});

  final _FarmStore store;

  @override
  Widget build(BuildContext context) {
    final error = store.error;
    if (error == null) return const SizedBox.shrink();
    return _InlineError(error);
  }
}

class _InlineError extends StatelessWidget {
  const _InlineError(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFEBEE),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        message,
        style: const TextStyle(color: Color(0xFF8A1C13)),
      ),
    );
  }
}

class _CupertinoErrorBanner extends StatelessWidget {
  const _CupertinoErrorBanner(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFEBEE),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        message,
        style: const TextStyle(color: Color(0xFF8A1C13)),
      ),
    );
  }
}

String _labelFor(String label) =>
    _cocoaAdvice[label]?.title ?? label.replaceAll('_', ' ');

String _formatDate(DateTime date) => date.toLocal().toString().split('.').first;
