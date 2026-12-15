import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:cocoa_sight/cocoa_classifier.dart';
import 'package:cocoa_sight/main.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('uses 75 percent as the low-confidence cutoff', () {
    expect(
      const CocoaPrediction(label: 'black_pod_rot', score: 0.749)
          .isLowConfidence,
      isTrue,
    );
    expect(
      const CocoaPrediction(label: 'black_pod_rot', score: 0.75)
          .isLowConfidence,
      isFalse,
    );
  });

  test('bundled labels match the seven-class model output order', () async {
    final labels = (await rootBundle.loadString('assets/cocoa_labels.txt'))
        .split(RegExp(r'\r?\n'))
        .where((label) => label.isNotEmpty)
        .toList();

    expect(labels, [
      'black_pod_rot',
      'cocoa_leaf_disease',
      'cocoa_leaf_healthy',
      'cocoa_tree',
      'healthy_pod',
      'non_cocoa',
      'pod_borer',
    ]);
  });

  testWidgets('shows the Pod Doctor scanner and offline status',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: FarmerMaterialHome(loadModel: false, loadSavedData: false),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Take photo'), findsOneWidget);
    expect(find.text('Choose photo'), findsOneWidget);
    expect(find.text('The model is unavailable.'), findsOneWidget);
    expect(find.text('Illustrative Cedi budget'), findsOneWidget);
  });

  testWidgets('opens Water Guide and Tools & Profile tabs', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: FarmerMaterialHome(loadModel: false, loadSavedData: false),
      ),
    );

    await tester.tap(find.text('Water Guide'));
    await tester.pumpAndSettle();
    expect(find.text('How does the soil feel?'), findsOneWidget);
    expect(find.text('Moisture guide: 30%'), findsOneWidget);

    await tester.tap(find.text('Tools & Profile').last);
    await tester.pumpAndSettle();
    expect(find.text('Farmer / Officer Profile'), findsOneWidget);
    await tester.drag(
      find.byKey(const ValueKey('tools-profile-list')),
      const Offset(0, -500),
    );
    await tester.pumpAndSettle();
    expect(find.text('Past pod checks'), findsOneWidget);
  });

  testWidgets('saves the farmer profile locally', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: FarmerMaterialHome(loadModel: false, loadSavedData: false),
      ),
    );
    await tester.tap(find.text('Tools & Profile').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('profile-name')), 'Ama');
    await tester.enterText(
      find.byKey(const ValueKey('profile-district')),
      'Ashanti',
    );
    await tester.drag(
      find.byKey(const ValueKey('tools-profile-list')),
      const Offset(0, -250),
    );
    await tester.pumpAndSettle();
    expect(
        tester.getBottomLeft(find.text('Save profile')).dy,
        lessThan(
            tester.view.physicalSize.height / tester.view.devicePixelRatio));
    await tester.tap(find.text('Save profile'));
    await tester.pumpAndSettle();

    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getString('profile_farmer_name'), 'Ama');
    expect(preferences.getString('profile_district'), 'Ashanti');
  });

  testWidgets('soil presets update the watering guide', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: FarmerMaterialHome(loadModel: false, loadSavedData: false),
      ),
    );
    await tester.tap(find.text('Water Guide'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Wet Soil'));
    await tester.pumpAndSettle();

    expect(find.text('Moisture guide: 80%'), findsOneWidget);
    expect(
        find.text(
            'Hold off watering for now. Check that water can drain away and look again before the next watering.'),
        findsOneWidget);
  });

  testWidgets('saves the editable Cedi estimate offline', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: FarmerMaterialHome(loadModel: false, loadSavedData: false),
      ),
    );
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('spray-budget')),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(find.byKey(const ValueKey('spray-budget')), '72.5');
    await tester.scrollUntilVisible(
      find.text('Save Cedi estimate'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Save Cedi estimate'));
    await tester.pumpAndSettle();

    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getDouble('spray_budget_ghs'), 72.5);
  });

  testWidgets('farm records calculate profit from income and expenses',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: FarmerMaterialHome(loadModel: false, loadSavedData: false),
      ),
    );
    await tester.tap(find.text('Farm Records'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add Record'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), '120');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add Record'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Expense'));
    await tester.enterText(find.byType(TextField).at(0), '30');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.text('GHS 120.00'), findsOneWidget);
    expect(find.text('GHS 30.00'), findsOneWidget);
    expect(find.text('GHS 90.00'), findsOneWidget);
  });

  testWidgets('shows the four Officer tabs', (tester) async {
    await tester.pumpWidget(
      const CupertinoApp(
        home: OfficerCupertinoHome(
          loadModel: false,
          loadSavedData: false,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Pod Doctor'), findsNWidgets(2));
    expect(find.text('Water Guide'), findsOneWidget);
    expect(find.text('Farm Records'), findsOneWidget);
    expect(find.text('Tools & Profile'), findsOneWidget);
  });
}
