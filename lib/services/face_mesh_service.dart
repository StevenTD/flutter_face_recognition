@JS()
library face_mesh;

import 'dart:convert';
import 'dart:math';
import 'package:js/js.dart';
import 'dart:js_util' show promiseToFuture;

@JS('initFaceMesh')
external dynamic initFaceMesh();

@JS('sendToFaceMesh')
external dynamic sendToFaceMesh(String videoElementId);

@JS('onFaceMeshResults')
external set onFaceMeshResults(Function(String) f);

class Landmark {
  final double x;
  final double y;
  final double z;

  Landmark({required this.x, required this.y, required this.z});

  factory Landmark.fromJson(Map<String, dynamic> json) {
    return Landmark(
      x: (json['x'] as num).toDouble(),
      y: (json['y'] as num).toDouble(),
      z: (json['z'] as num).toDouble(),
    );
  }
}

class FaceMeshService {
  static final FaceMeshService _instance = FaceMeshService._internal();

  factory FaceMeshService() {
    return _instance;
  }

  Function(List<Landmark>)? onResults;
  bool _isInitialized = false;

  FaceMeshService._internal() {
    onFaceMeshResults = allowInterop((String resultsJson) {
      if (onResults != null) {
        final List<dynamic> multiFaceLandmarks = json.decode(resultsJson);
        if (multiFaceLandmarks.isNotEmpty) {
          final List<dynamic> landmarksJson = multiFaceLandmarks[0];
          final List<Landmark> landmarks = landmarksJson
              .map((e) => Landmark.fromJson(e as Map<String, dynamic>))
              .toList();
          onResults!(landmarks);
        } else {
          onResults!([]);
        }
      }
    });
  }

  Future<void> initialize() async {
    if (_isInitialized) return;
    try {
      await promiseToFuture(initFaceMesh());
      _isInitialized = true;
    } catch (e) {
      print("Error initializing FaceMesh engine: $e");
    }
  }

  Future<void> processVideoElement(String id) async {
    try {
      await promiseToFuture(sendToFaceMesh(id));
    } catch (e) {
      print("Error in FaceMesh send: $e");
    }
  }

  double calculateEAR(List<Landmark> landmarks) {
    if (landmarks.isEmpty) return 1.0;

    // EAR calculation using MediaPipe FaceMesh indices
    // Left Eye: 33 (corner), 133 (corner), 160(top), 144(bottom), 158(top), 153(bottom)
    double leftEAR = _getEAR(landmarks, 160, 144, 158, 153, 33, 133);
    
    // Right Eye: 362 (corner), 263 (corner), 385 (top), 380 (bottom), 387 (top), 373 (bottom)
    double rightEAR = _getEAR(landmarks, 385, 380, 387, 373, 362, 263);

    return (leftEAR + rightEAR) / 2.0;
  }

  double _getEAR(List<Landmark> lms, int p1, int p2, int p3, int p4, int p5, int p6) {
    double dist1 = _getDist(lms[p1], lms[p2]);
    double dist2 = _getDist(lms[p3], lms[p4]);
    double dist3 = _getDist(lms[p5], lms[p6]);
    return (dist1 + dist2) / (2.0 * dist3);
  }

  double _getDist(Landmark p1, Landmark p2) {
    return sqrt(pow(p1.x - p2.x, 2) + pow(p1.y - p2.y, 2));
  }

  Map<String, double>? getBoundingBox(List<Landmark> landmarks) {
    if (landmarks.isEmpty) return null;

    double minX = landmarks.map((l) => l.x).reduce(min);
    double maxX = landmarks.map((l) => l.x).reduce(max);
    double minY = landmarks.map((l) => l.y).reduce(min);
    double maxY = landmarks.map((l) => l.y).reduce(max);

    return {
      'x': minX,
      'y': minY,
      'width': maxX - minX,
      'height': maxY - minY,
    };
  }
}
