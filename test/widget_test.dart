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

  testWidgets('shows offline cocoa disease guidance', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: CocoaSightHome(loadModel: false, loadSavedData: false),
      ),
    );
    expect(find.text('Disease detection'), findsOneWidget);
    expect(find.text('Camera'), findsOneWidget);
    expect(find.text('Gallery'), findsOneWidget);
    expect(find.text('Works offline'), findsOneWidget);
  });

  testWidgets('shows simulator and offline profile history tabs', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: CocoaSightHome(loadModel: false, loadSavedData: false),
      ),
    );

    await tester.tap(find.text('Irrigation').last);
    await tester.pumpAndSettle();
    expect(find.text('Smart irrigation simulator'), findsOneWidget);
    expect(find.textContaining('Simulation only:'), findsOneWidget);

    await tester.tap(find.text('Farmer profile & history'));
    await tester.pumpAndSettle();
    expect(find.text('Farmer name'), findsOneWidget);
    expect(find.text('Recent offline scans'), findsOneWidget);
  });

  testWidgets('saves farmer profile locally', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: CocoaSightHome(loadModel: false)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Farmer profile & history'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'Ama');
    await tester.enterText(find.byType(TextField).at(1), 'Ashanti');
    await tester.enterText(find.byType(TextField).at(2), '2.5');
    await tester.tap(find.text('Save profile'));
    await tester.pumpAndSettle();

    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getString('profile_farmer_name'), 'Ama');
    expect(preferences.getString('profile_district'), 'Ashanti');
    expect(preferences.getDouble('profile_farm_acres'), 2.5);
  });
}
