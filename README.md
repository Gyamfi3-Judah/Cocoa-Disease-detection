# CocoaSight

Offline-first Flutter app for Android and iOS. It includes on-device cocoa
image classification, local-language field guidance, and a manual, rule-based
irrigation advisory. Farmer profiles and the latest 50 scan results are stored
on-device. Inference and advice run on the phone; internet access is optional
and images are not sent to a server.

## Disease model

The app bundles `assets/cocoa_model.tflite` and `assets/cocoa_labels.txt`.
The model input is float RGB `[1, 224, 224, 3]`; the model graph applies
`(pixel / 127.5) - 1`. Its output is `[1, 4]` with a softmax and matches the
four labels, in order: `black_pod_rot`, `cocoa_tree`, `healthy`, and
`pod_borer`.

The app validates the input shape/type and label/output count before enabling
scanning. The displayed percentages are model scores, not a confirmed
diagnosis. Validate the model on representative field images and consult a
local agricultural extension worker when disease is suspected.

Results below 75% confidence prompt the farmer to retake a clearer photo.
`cocoa_tree` results include the configured general care guidance. The Twi
audio reference is `audio/cocoa_tree_twi.mp3`; the MP3 is not currently
included, so audio playback is unavailable.

The irrigation simulator is an illustrative demo, not connected to sensors or
a pump. Its water estimate assumes 450 trees per acre and 0.45 L per moisture
percentage-point; verify local irrigation requirements with an agronomist
before using any water estimate.

## Localized content

The language selector includes English, Twi, Fante, Ewe, and Ga. Non-English
strings are AI-drafted and require review by fluent local speakers before
farmers rely on disease or irrigation guidance.

## Create native platform projects and run

Install the Flutter stable SDK, then from this folder fetch dependencies and
run the app:

```powershell
flutter pub get
flutter run
```

For Android, set the app's `minSdk` to 26 or higher in
`android/app/build.gradle` (or `build.gradle.kts`), as required by
`tflite_flutter`. For iOS, add `NSCameraUsageDescription` and
`NSPhotoLibraryUsageDescription` to `ios/Runner/Info.plist` with user-facing
explanations before using the camera and photo library. Test TFLite inference
on physical phones; the plugin may not work in an iOS simulator.

Test TFLite inference on both a physical Android device and an iPhone before
release.
