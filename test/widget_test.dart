import 'package:flutter_test/flutter_test.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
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

  testWidgets('shows the farmer scanner and offline status', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: FarmerMaterialHome(loadModel: false, loadSavedData: false),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Snap Pod'), findsOneWidget);
    expect(find.text('Gallery'), findsOneWidget);
    expect(find.text('On-device cocoa checker'), findsOneWidget);
    expect(find.text('Model loading is disabled.'), findsOneWidget);
  });

  testWidgets('opens the water guide and farmer profile tabs', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: FarmerMaterialHome(loadModel: false, loadSavedData: false),
      ),
    );

    await tester.tap(find.text('Water Guide'));
    await tester.pumpAndSettle();
    expect(
        find.textContaining('Manual soil moisture estimate'), findsOneWidget);

    await tester.tap(find.text('My Farm').last);
    await tester.pumpAndSettle();
    expect(find.text('Farmer name'), findsOneWidget);
    expect(find.text('Saved offline scans'), findsOneWidget);
  });

  testWidgets('saves the farmer profile locally', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: FarmerMaterialHome(loadModel: false, loadSavedData: false),
      ),
    );
    await tester.tap(find.text('My Farm'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'Ama');
    await tester.enterText(find.byType(TextField).at(1), 'Ashanti');
    await tester.tap(find.text('Save farm profile'));
    await tester.pumpAndSettle();

    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getString('profile_farmer_name'), 'Ama');
    expect(preferences.getString('profile_district'), 'Ashanti');
  });

  testWidgets('shows the officer audit tabs', (tester) async {
    await tester.pumpWidget(
      const CupertinoApp(home: OfficerCupertinoHome(loadModel: false)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Field Audit'), findsOneWidget);
    expect(find.text('Water Model'), findsOneWidget);
    expect(find.text('District Log'), findsOneWidget);
  });
}
