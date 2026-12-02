import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';

class CocoaPrediction {
  const CocoaPrediction({required this.label, required this.score});

  static const double lowConfidenceThreshold = 0.75;

  final String label;
  final double score;

  bool get isLowConfidence => score < lowConfidenceThreshold;
}

class CocoaClassifier {
  CocoaClassifier._(this._interpreter, this._isolateInterpreter, this.labels);

  static const int _imageSize = 224;
  static const String _modelAsset = 'assets/cocoa_model.tflite';
  static const String _labelsAsset = 'assets/cocoa_labels.txt';

  final Interpreter _interpreter;
  final IsolateInterpreter _isolateInterpreter;
  final List<String> labels;

  static Future<CocoaClassifier> load() async {
    final interpreter = await Interpreter.fromAsset(_modelAsset);
    try {
      final input = interpreter.getInputTensor(0);
      final output = interpreter.getOutputTensor(0);
      final labels = (await rootBundle.loadString(_labelsAsset))
          .split(RegExp(r'\r?\n'))
          .map((label) => label.trim())
          .where((label) => label.isNotEmpty)
          .toList(growable: false);

      if (input.shape.length != 4 ||
          input.shape[0] != 1 ||
          input.shape[1] != _imageSize ||
          input.shape[2] != _imageSize ||
          input.shape[3] != 3 ||
          input.type != TensorType.float32) {
        throw StateError(
          'Expected a float32 RGB input shaped [1, 224, 224, 3].',
        );
      }

      if (output.shape.length != 2 ||
          output.shape[0] != 1 ||
          output.shape[1] != labels.length ||
          output.type != TensorType.float32 ||
          labels.isEmpty) {
        throw StateError(
          'The float32 model output size must match the non-empty labels file.',
        );
      }

      final isolateInterpreter =
          await IsolateInterpreter.create(address: interpreter.address);
      return CocoaClassifier._(interpreter, isolateInterpreter, labels);
    } catch (_) {
      interpreter.close();
      rethrow;
    }
  }

  Future<List<CocoaPrediction>> classify(Uint8List bytes) async {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) {
      throw const FormatException('The selected file is not a readable image.');
    }

    final oriented = img.bakeOrientation(decoded);
    final resized = img.copyResize(
      oriented,
      width: _imageSize,
      height: _imageSize,
      interpolation: img.Interpolation.linear,
    );

    final input = <List<List<List<double>>>>[
      List.generate(
        _imageSize,
        (y) => List.generate(
          _imageSize,
          (x) {
            final pixel = resized.getPixel(x, y);
            return [
              pixel.r.toDouble() / 127.5 - 1.0,
              pixel.g.toDouble() / 127.5 - 1.0,
              pixel.b.toDouble() / 127.5 - 1.0,
            ];
          },
        ),
      ),
    ];
    final output = <List<double>>[
      List<double>.filled(labels.length, 0),
    ];

    await _isolateInterpreter.run(input, output);

    final scores = output.single;
    if (scores.any((score) => !score.isFinite || score < 0 || score > 1)) {
      throw StateError('The model returned invalid probability scores.');
    }

    return List.generate(
      labels.length,
      (index) => CocoaPrediction(label: labels[index], score: scores[index]),
    )..sort((a, b) => b.score.compareTo(a.score));
  }

  Future<void> close() async {
    await _isolateInterpreter.close();
    _interpreter.close();
  }
}
