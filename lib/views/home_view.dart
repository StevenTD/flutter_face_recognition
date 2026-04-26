import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:camera/camera.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:image/image.dart' as img;

import 'package:shared_preferences/shared_preferences.dart';

import '../services/api_service.dart';
import '../services/face_mesh_service.dart';
import '../widgets/identity_card.dart';
import '../widgets/scanner_overlay.dart';
import 'registration_view.dart';

class HomeView extends StatefulWidget {
  final List<CameraDescription> cameras;
  const HomeView({super.key, required this.cameras});

  @override
  State<HomeView> createState() => _HomeViewState();
}

class _HomeViewState extends State<HomeView> {
  CameraController? _controller;
  final ApiService _apiService = ApiService();
  final FaceMeshService _faceMeshService = FaceMeshService();
  final AudioPlayer _audioPlayer = AudioPlayer();
  final FlutterTts _flutterTts = FlutterTts();
  late final Uint8List _successTone;
  late final Uint8List _moveCloserTone;
  late final Uint8List _blinkTone;
  late final Uint8List _failureTone;

  bool isRegistering = false;
  bool isAdmin = false;
  bool isProcessing = false;
  bool isCameraPaused = false;
  Uint8List? uploadingImageBytes;
  Map<String, dynamic>? loginData;
  String identityTitle = 'Verification Successful';
  String identityStatus = 'IDENTITY VERIFIED';
  String identityMessage = 'You may proceed now. Closing automatically...';
  IconData identityIcon = Icons.check;
  Color identityAccentColor = Colors.green;
  List<Map<String, dynamic>> identityHistory = [];
  String livenessMode = 'blink';

  // Persistent Settings
  int popupDuration = 5;
  double minFaceWidth = 0.22;
  int cameraIndex = 0;
  bool showRecentHistory = true;
  String instructionAudioMode = 'voice_and_tone';
  bool promptMoveCloser = true;
  bool promptBlink = true;
  double ttsSpeechRate = 0.45;

  bool isTooFar = false;
  bool isOutsideCropArea = false;
  DateTime? _lastMoveCloserPrompt;
  DateTime? _lastBlinkPrompt;
  bool isEngineInitializing = true;
  List<Map<String, dynamic>> _recentVerifications = [];

  int? countdown;
  bool awaitingBlink = false;
  bool blinkDetected = false;
  Map<String, double>? currentBox;
  DateTime currentTime = DateTime.now();
  Timer? _timer;
  Timer? _clockTimer;

  static const double earThreshold = 0.22;
  int earConsecFrames = 0;
  bool _isDetecting = false;

  void _setupFaceMeshListener() {
    _faceMeshService.onResults = (landmarks) {
      if (isCameraPaused || isProcessing || loginData != null) {
        if (mounted) setState(() => currentBox = null);
        return;
      }
      _handleDetection(landmarks);
    };
  }

  @override
  void initState() {
    super.initState();
    _loadSettings();
    _initializeAudio();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (mounted) setState(() => currentTime = DateTime.now());
    });

    _setupFaceMeshListener();

    Future.delayed(const Duration(seconds: 1), () async {
      await _faceMeshService.initialize();
      if (mounted) setState(() => isEngineInitializing = false);
      _startDetectionLoop();
    });
  }

  void _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() {
        popupDuration = prefs.getInt('popupDuration') ?? 5;
        minFaceWidth = prefs.getDouble('minFaceWidth') ?? 0.22;
        cameraIndex = prefs.getInt('cameraIndex') ?? 0;
        showRecentHistory = prefs.getBool('showRecentHistory') ?? true;
        instructionAudioMode =
            prefs.getString('instructionAudioMode') ?? 'voice_and_tone';
        promptMoveCloser = prefs.getBool('promptMoveCloser') ?? true;
        promptBlink = prefs.getBool('promptBlink') ?? true;
        ttsSpeechRate = prefs.getDouble('ttsSpeechRate') ?? 0.45;
      });
      try {
        await _flutterTts.setSpeechRate(ttsSpeechRate);
      } catch (_) {
        // Ignore.
      }
      _initializeCamera();
    }
  }

  void _updateSetting(String key, dynamic value) async {
    final prefs = await SharedPreferences.getInstance();
    if (value is int) await prefs.setInt(key, value);
    if (value is double) await prefs.setDouble(key, value);
    if (value is bool) await prefs.setBool(key, value);
    if (value is String) await prefs.setString(key, value);
  }

  void _initializeCamera() async {
    if (widget.cameras.isEmpty) return;

    // Use selected camera index, bound check to be safe
    int safeIndex = cameraIndex < widget.cameras.length ? cameraIndex : 0;

    _controller = CameraController(
      widget.cameras[safeIndex],
      ResolutionPreset.high,
      enableAudio: false,
    );

    try {
      await _controller!.initialize();
      if (mounted) setState(() {});
    } catch (e) {
      Fluttertoast.showToast(msg: "Camera initialization failed: $e");
    }
  }

  void _switchCamera(int index) async {
    if (index == cameraIndex) return;

    await _controller?.dispose();
    if (mounted) {
      setState(() {
        cameraIndex = index;
        _controller = null;
      });
      _updateSetting('cameraIndex', index);
      _initializeCamera();
    }
  }

  void _startDetectionLoop() async {
    while (mounted) {
      if (!isCameraPaused &&
          !isProcessing &&
          !_isDetecting &&
          _controller != null &&
          _controller!.value.isInitialized) {
        _isDetecting = true;
        try {
          await _faceMeshService.processVideoElement('video');
        } finally {
          _isDetecting = false;
        }
      }
      await Future.delayed(const Duration(milliseconds: 150));
    }
  }

  void _toggleCamera() async {
    if (isCameraPaused) {
      if (mounted) setState(() => isCameraPaused = false);
      _initializeCamera();
    } else {
      if (mounted) setState(() => isCameraPaused = true);
      await _controller?.dispose();
      _controller = null;
    }
  }

  Future<void> _initializeAudio() async {
    _successTone = _generateTone(880, 0.18, harmonics: [1320], volume: 0.7);
    _moveCloserTone = _generateTone(560, 0.12, harmonics: [640], volume: 0.55);
    _blinkTone = _generateTone(
      1100,
      0.14,
      harmonics: [1320, 1540],
      volume: 0.6,
    );
    _failureTone = _generateTone(280, 0.18, harmonics: [240], volume: 0.6);
    try {
      await _audioPlayer.setReleaseMode(ReleaseMode.stop);
      await _flutterTts.setLanguage('en-US');
      await _flutterTts.setSpeechRate(0.45);
      await _flutterTts.setPitch(1.0);
      await _flutterTts.setVolume(1.0);
    } catch (_) {
      // Ignore audio initialization failures and keep app functional.
    }
  }

  Future<void> _playTone(Uint8List toneBytes, {double volume = 0.85}) async {
    if (instructionAudioMode == 'off') return;
    try {
      await _audioPlayer.play(BytesSource(toneBytes), volume: volume);
    } catch (_) {
      SystemSound.play(SystemSoundType.alert);
    }
  }

  Future<void> _emitInstruction(String text, Uint8List toneBytes) async {
    if (instructionAudioMode == 'off') return;
    await _playTone(toneBytes, volume: 0.7);
    if (instructionAudioMode == 'voice_and_tone') {
      await _speak(text);
    }
  }

  Future<void> _speak(String text) async {
    if (instructionAudioMode == 'tone_only') return;
    try {
      await _flutterTts.speak(text);
    } catch (_) {
      // Ignore TTS errors.
    }
  }

  Uint8List _generateTone(
    double frequency,
    double durationSeconds, {
    List<double> harmonics = const [],
    double volume = 0.6,
  }) {
    const int sampleRate = 22050;
    final int sampleCount = (sampleRate * durationSeconds).round();
    final int dataBytes = sampleCount * 2;
    final Uint8List bytes = Uint8List(44 + dataBytes);
    final ByteData view = ByteData.sublistView(bytes);

    void writeString(int offset, String value) {
      for (int i = 0; i < value.length; i++) {
        view.setUint8(offset + i, value.codeUnitAt(i));
      }
    }

    writeString(0, 'RIFF');
    view.setUint32(4, 36 + dataBytes, Endian.little);
    writeString(8, 'WAVE');
    writeString(12, 'fmt ');
    view.setUint32(16, 16, Endian.little);
    view.setUint16(20, 1, Endian.little);
    view.setUint16(22, 1, Endian.little);
    view.setUint32(24, sampleRate, Endian.little);
    view.setUint32(28, sampleRate * 2, Endian.little);
    view.setUint16(32, 2, Endian.little);
    view.setUint16(34, 16, Endian.little);
    writeString(36, 'data');
    view.setUint32(40, dataBytes, Endian.little);

    for (int i = 0; i < sampleCount; i++) {
      final double t = i / sampleRate;
      double value = sin(2 * pi * frequency * t) * volume;
      for (final harmonic in harmonics) {
        value += sin(2 * pi * harmonic * t) * (volume / 2);
      }
      value = value.clamp(-1.0, 1.0);
      view.setInt16(44 + i * 2, (value * 32767).toInt(), Endian.little);
    }

    return bytes;
  }

  void _maybePromptMoveCloser() {
    if (!promptMoveCloser) return;
    final now = DateTime.now();
    if (_lastMoveCloserPrompt == null ||
        now.difference(_lastMoveCloserPrompt!) > const Duration(seconds: 5)) {
      _lastMoveCloserPrompt = now;
      _emitInstruction('Please move closer to the camera.', _moveCloserTone);
    }
  }

  void _maybePromptBlink() {
    if (!promptBlink) return;
    final now = DateTime.now();
    if (_lastBlinkPrompt == null ||
        now.difference(_lastBlinkPrompt!) > const Duration(seconds: 5)) {
      _lastBlinkPrompt = now;
      _emitInstruction('Please blink for liveness check.', _blinkTone);
    }
  }

  bool _isFaceInCropBox(Map<String, double> box) {
    if (_controller == null) return false;
    double ratio = _controller!.value.aspectRatio;
    double minX = 0.0, maxX = 1.0, minY = 0.0, maxY = 1.0;

    if (ratio >= 1.0) {
      double normalizedWidth = 1.0 / ratio;
      minX = 0.5 - (normalizedWidth / 2);
      maxX = 0.5 + (normalizedWidth / 2);
    } else {
      double normalizedHeight = ratio;
      minY = 0.5 - (normalizedHeight / 2);
      maxY = 0.5 + (normalizedHeight / 2);
    }
    
    // Allow a small 5% margin so it's not too strictly cutting off hair
    return box['x']! >= (minX - 0.05) &&
           (box['x']! + box['width']!) <= (maxX + 0.05) &&
           box['y']! >= (minY - 0.05) &&
           (box['y']! + box['height']!) <= (maxY + 0.05);
  }

  void _handleDetection(List<Landmark> landmarks) {
    if (landmarks.isEmpty) {
      _resetScannerState();
      return;
    }

    final box = _faceMeshService.getBoundingBox(landmarks);
    bool currentlyTooFar = box!['width']! < minFaceWidth;
    bool currentlyOutside = !_isFaceInCropBox(box);

    if (mounted) {
      setState(() {
        currentBox = box;
        isTooFar = currentlyTooFar;
        isOutsideCropArea = currentlyOutside;
      });
    }

    if (isTooFar || isOutsideCropArea) {
      // Pause any active timers if user moved away
      _timer?.cancel();
      countdown = null;
      if (isTooFar) {
        _maybePromptMoveCloser();
      }
      return;
    }

    // Blink Detection (EAR)
    double ear = _faceMeshService.calculateEAR(landmarks);
    if (ear < earThreshold) {
      earConsecFrames++;
    } else {
      if (earConsecFrames >= 1 && !blinkDetected && awaitingBlink) {
        if (mounted) setState(() => blinkDetected = true);
      }
      earConsecFrames = 0;
    }

    if (livenessMode == 'blink') {
      _handleBlinkMode();
    } else {
      _handleStandardMode();
    }
  }

  void _handleBlinkMode() {
    if (!blinkDetected) {
      if (!awaitingBlink) {
        if (mounted) {
          setState(() {
            awaitingBlink = true;
            blinkDetected = false;
          });
        }
      }
      _maybePromptBlink();
    } else if (blinkDetected) {
      _processIdentification();
    }
  }

  void _handleStandardMode() {
    if (countdown == null) {
      if (mounted) setState(() => countdown = 3);
      _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (countdown! > 0) {
          if (mounted) setState(() => countdown = countdown! - 1);
        } else {
          timer.cancel();
          _processIdentification();
        }
      });
    }
  }

  void _resetScannerState() {
    if (mounted) {
      setState(() {
        countdown = null;
        awaitingBlink = false;
        blinkDetected = false;
        currentBox = null;
      });
    }
    _timer?.cancel();
  }

  void _processIdentification() async {
    if (isProcessing) return;
    if (mounted) {
      setState(() {
        isProcessing = true;
        countdown = null;
        awaitingBlink = false;
      });
    }

    try {
      // Small delay to ensure eyes are open after a blink
      await Future.delayed(const Duration(milliseconds: 300));

      final XFile image = await _controller!.takePicture();
      final Uint8List originalBytes = await image.readAsBytes();

      Uint8List bytesToUpload = originalBytes;
      try {
        final decodedImage = img.decodeImage(originalBytes);
        if (decodedImage != null) {
          // Crop to largest possible center square
          int size = min(decodedImage.width, decodedImage.height);
          int x = (decodedImage.width - size) ~/ 2;
          int y = (decodedImage.height - size) ~/ 2;
          
          final cropped = img.copyCrop(decodedImage, x: x, y: y, width: size, height: size);
          bytesToUpload = img.encodeJpg(cropped, quality: 85);
        }
      } catch (e) {
        debugPrint("Image crop failed: $e");
      }

      if (mounted) {
        setState(() {
          uploadingImageBytes = bytesToUpload;
        });
      }

      final response = await _apiService.login(bytesToUpload);

      if (response['match_status'] == true) {
        await _playTone(_successTone, volume: 0.85);
        _speak(
          'Verification successful. Thank you, ${response['employee_name'] ?? response['user']}.',
        );
        if (mounted) {
          setState(() {
            loginData = {
              'username': response['user'],
              'imageBytes': bytesToUpload,
              'timestamp': DateTime.now(),
              'fullname': response['employee_name'],
              'department': response['department'],
              'designation': response['designation'],
              'office': response['office'],
            };
            identityTitle =
                response['log_type_display'] ?? 'Verification Successful';
            identityStatus = 'IDENTITY VERIFIED';
            identityMessage =
                response['message'] ??
                'Verification successful. Thank you, ${response['employee_name'] ?? response['user']}.';
            identityIcon = Icons.check_circle;
            identityAccentColor = Colors.green;
            identityHistory =
                (response['history'] as List<dynamic>?)
                    ?.map((item) => Map<String, dynamic>.from(item as Map))
                    .toList() ??
                [];
            // Add to session history
            _recentVerifications.insert(0, {
              'name': response['employee_name'] ?? response['user'],
              'image': bytesToUpload,
              'time': DateFormat('hh:mm a').format(DateTime.now()),
            });
            if (_recentVerifications.length > 5) {
              _recentVerifications.removeLast();
            }
          });
        }

        Future.delayed(Duration(seconds: popupDuration), () {
          if (mounted) {
            setState(() {
              loginData = null;
              isProcessing = false;
              blinkDetected = false;
              uploadingImageBytes = null;
            });
          }
        });
      } else if (response.containsKey('match_status')) {
        await _playTone(_failureTone, volume: 0.8);
        if (mounted) {
          setState(() {
            loginData = {
              'username': response['user'] ?? 'Unknown',
              'imageBytes': bytesToUpload,
              'timestamp': DateTime.now(),
              'fullname': response['employee_name'],
              'department': response['department'],
              'designation': response['designation'],
              'office': response['office'],
            };
            identityTitle =
                response['log_type_display'] ??
                response['error'] ??
                'Verification Warning';
            identityStatus = response['match_status'] == false
                ? 'ATTENTION REQUIRED'
                : 'WARNING';
            identityMessage =
                response['message'] ??
                response['error'] ??
                'There is a warning for this verification attempt.';
            identityIcon = Icons.warning_amber_rounded;
            identityAccentColor = Colors.orange;
            identityHistory =
                (response['history'] as List<dynamic>?)
                    ?.map((item) => Map<String, dynamic>.from(item as Map))
                    .toList() ??
                [];
          });
        }

        Future.delayed(Duration(seconds: popupDuration), () {
          if (mounted) {
            setState(() {
              loginData = null;
              isProcessing = false;
              blinkDetected = false;
              uploadingImageBytes = null;
            });
          }
        });
      } else {
        Fluttertoast.showToast(msg: response['error'] ?? "Face Not Recognized");
        await _playTone(_failureTone, volume: 0.8);
        _speak('Verification failed. Please try again.');
        if (mounted) {
          setState(() {
            isProcessing = false;
            blinkDetected = false;
            uploadingImageBytes = null;
          });
        }
      }
    } catch (e) {
      Fluttertoast.showToast(msg: "Error: $e");
      if (mounted) {
        setState(() {
          isProcessing = false;
          blinkDetected = false;
          uploadingImageBytes = null;
        });
      }
    }
  }

  static const List<Map<String, String>> attendanceWindows = [
    {'label': 'Morning In', 'time': '00:00 - 12:00'},
    {'label': 'Morning Out', 'time': '11:00 - 13:00'},
    {'label': 'Afternoon In', 'time': '12:00 - 15:00'},
    {'label': 'Afternoon Out', 'time': '15:00 - 23:59'},
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          bool isMobile = constraints.maxWidth < 800;
          return Stack(
            children: [
              // Background Gradient
              Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Theme.of(context).colorScheme.surface,
                      Theme.of(
                        context,
                      ).colorScheme.surfaceContainerHighest.withOpacity(0.5),
                    ],
                  ),
                ),
              ),

              Column(
                children: [
                  _buildHeader(isMobile),
                  Expanded(
                    child: Builder(
                      builder: (context) {
                        // Calculate scanner size here for alignment
                        final bool showFooterSidebar =
                            isMobile && showRecentHistory;
                        final double sidebarWidth = showFooterSidebar
                            ? constraints.maxWidth * 0.95
                            : min(420, max(320, constraints.maxWidth * 0.32));
                        final double maxScannerSpace = isMobile
                            ? constraints.maxWidth * 0.95
                            : max(
                                320,
                                constraints.maxWidth - sidebarWidth - 64,
                              );

                        final double naturalScannerSize = isMobile
                            ? constraints.maxWidth * 0.95
                            : (constraints.maxHeight > constraints.maxWidth
                                  ? constraints.maxWidth * 0.9
                                  : constraints.maxHeight * 0.85);

                        final double scannerSize = min(
                          naturalScannerSize,
                          maxScannerSpace,
                        );

                        if (showFooterSidebar) {
                          return SingleChildScrollView(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                _buildScannerContainer(
                                  isMobile,
                                  constraints,
                                  scannerSize,
                                ),
                                const SizedBox(height: 24),
                                ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxWidth: sidebarWidth,
                                  ),
                                  child: Container(
                                    width: sidebarWidth,
                                    decoration: BoxDecoration(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.surface.withOpacity(0.7),
                                      borderRadius: BorderRadius.circular(32),
                                      border: Border.all(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .outlineVariant
                                            .withOpacity(0.5),
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black.withOpacity(0.05),
                                          blurRadius: 20,
                                          offset: const Offset(0, 10),
                                        ),
                                      ],
                                    ),
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(32),
                                      child: _buildRecentSidebar(constraints),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }

                        return Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            // Main Scanner
                            _buildScannerContainer(
                              isMobile,
                              constraints,
                              scannerSize,
                            ),

                            // Sidebar (Desktop Only)
                            if (!isMobile && showRecentHistory) ...[
                              const SizedBox(width: 32),
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                  minWidth: 320,
                                  maxWidth: sidebarWidth,
                                  maxHeight: scannerSize,
                                ),
                                child: Container(
                                  width: sidebarWidth,
                                  height: scannerSize,
                                  decoration: BoxDecoration(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.surface.withOpacity(0.7),
                                    borderRadius: BorderRadius.circular(32),
                                    border: Border.all(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .outlineVariant
                                          .withOpacity(0.5),
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withOpacity(0.05),
                                        blurRadius: 20,
                                        offset: const Offset(0, 10),
                                      ),
                                    ],
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(32),
                                    child: _buildRecentSidebar(constraints),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        );
                      },
                    ),
                  ),
                  if (isAdmin) _buildAdminBar(isMobile),
                ],
              ),

              // Large Success Overlay
              if (loginData != null)
                Positioned.fill(
                  child: Container(
                    color: Colors.black87,
                    child: IdentityCard(
                      username: loginData!['username'],
                      fullname: loginData!['fullname'],
                      imageBytes: loginData!['imageBytes'],
                      timestamp: loginData!['timestamp'],
                      title: identityTitle,
                      statusLabel: identityStatus,
                      message: identityMessage,
                      icon: identityIcon,
                      iconColor: identityAccentColor,
                      history: identityHistory,
                      department: loginData!['department'],
                      designation: loginData!['designation'],
                      office: loginData!['office'],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildHeader(bool isMobile) {
    String timeStr = DateFormat('hh:mm').format(currentTime);
    String secondsStr = DateFormat(':ss').format(currentTime);
    String amPmStr = DateFormat(' a').format(currentTime);
    String dateStr = DateFormat('EEEE, MMMM dd, yyyy').format(currentTime);

    return GestureDetector(
      onLongPress: () {
        setState(() => isAdmin = !isAdmin);
        Fluttertoast.showToast(
          msg: isAdmin ? "Admin Mode Enabled" : "Admin Mode Disabled",
        );
      },
      child: Container(
        padding: EdgeInsets.symmetric(
          vertical: isMobile ? 12 : 20,
          horizontal: 24,
        ),
        width: double.infinity,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface.withOpacity(0.5),
          border: Border(
            bottom: BorderSide(
              color: Theme.of(context).colorScheme.primary.withOpacity(0.1),
              width: 1,
            ),
          ),
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Align(
              alignment: Alignment.center,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        timeStr,
                        style: Theme.of(context).textTheme.displayLarge
                            ?.copyWith(
                              fontSize: isMobile ? 64 : 100,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -2,
                              color: Theme.of(context).colorScheme.primary,
                              fontFeatures: [
                                const FontFeature.tabularFigures(),
                              ],
                            ),
                      ),
                      Text(
                        secondsStr,
                        style: Theme.of(context).textTheme.displaySmall
                            ?.copyWith(
                              fontSize: isMobile ? 24 : 36,
                              fontWeight: FontWeight.w300,
                              color: Theme.of(
                                context,
                              ).colorScheme.primary.withOpacity(0.5),
                              fontFeatures: [
                                const FontFeature.tabularFigures(),
                              ],
                            ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        amPmStr,
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(
                              fontSize: isMobile ? 20 : 32,
                              fontWeight: FontWeight.bold,
                              color: Theme.of(context).colorScheme.secondary,
                            ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: Theme.of(
                        context,
                      ).colorScheme.primary.withOpacity(0.05),
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Text(
                      dateStr.toUpperCase(),
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        fontSize: isMobile ? 13 : 18,
                        letterSpacing: 3,
                        fontWeight: FontWeight.bold,
                        color: Theme.of(
                          context,
                        ).colorScheme.primary.withOpacity(0.7),
                      ),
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

  Widget _buildScannerContainer(
    bool isMobile,
    BoxConstraints constraints,
    double size,
  ) {
    return Card(
      child: Container(
        width: size,
        height: size,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(28)),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (_controller != null &&
                _controller!.value.isInitialized &&
                !isCameraPaused)
              Center(
                child: AspectRatio(
                  aspectRatio: _controller!.value.aspectRatio,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      CameraPreview(_controller!),
                      Center(
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final boxSize = min(constraints.maxWidth, constraints.maxHeight);
                            return Container(
                              width: boxSize,
                              height: boxSize,
                              decoration: BoxDecoration(
                                border: Border.all(
                                  color: Colors.white.withOpacity(0.3),
                                  width: 2,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      ScannerOverlay(
                        box: currentBox,
                        countdown: countdown,
                        awaitingBlink: awaitingBlink,
                        blinkDetected: blinkDetected,
                        isTooFar: isTooFar,
                        isOutsideCropArea: isOutsideCropArea,
                      ),
                    ],
                  ),
                ),
              ),
            if (isCameraPaused)
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.videocam_off,
                      size: size * 0.2,
                      color: Colors.white24,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      "System Paused",
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                  ],
                ),
              ),
            if (isEngineInitializing)
              Container(
                color: Theme.of(context).colorScheme.surface,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(),
                      const SizedBox(height: 24),
                      Text(
                        "Initializing AI Engine...",
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        "Downloading neural models (SIMD/WASM)",
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
            if (isProcessing && loginData == null)
              Container(
                color: Colors.black87,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (uploadingImageBytes != null) ...[
                        Container(
                          width: 140,
                          height: 140,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Theme.of(context).colorScheme.primary,
                              width: 4,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Theme.of(context).colorScheme.primary.withOpacity(0.4),
                                blurRadius: 20,
                              ),
                            ],
                            image: DecorationImage(
                              image: MemoryImage(uploadingImageBytes!),
                              fit: BoxFit.cover,
                            ),
                          ),
                        ),
                        const SizedBox(height: 24),
                      ],
                      CircularProgressIndicator(
                        strokeWidth: 4,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        "Processing & Uploading...",
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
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

  Widget _buildAdminBar(bool isMobile) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      color: Theme.of(context).colorScheme.primaryContainer.withOpacity(0.3),
      child: Wrap(
        spacing: 16,
        runSpacing: 16,
        alignment: WrapAlignment.center,
        children: [
          _buildSettingsCard(),
          FilledButton.tonalIcon(
            onPressed: _showSettingsDialog,
            icon: const Icon(Icons.settings_input_component),
            label: const Text("Hardware Settings"),
          ),
          FilledButton.tonalIcon(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => RegistrationView(cameras: widget.cameras),
              ),
            ).then((_) {
              _setupFaceMeshListener();
            }),
            icon: const Icon(Icons.person_add),
            label: const Text("Register User"),
          ),
          FilledButton.tonalIcon(
            onPressed: _downloadLogs,
            icon: const Icon(Icons.download),
            label: const Text("Attendance Logs"),
          ),
          FilledButton.tonalIcon(
            onPressed: _toggleCamera,
            icon: Icon(isCameraPaused ? Icons.play_arrow : Icons.pause),
            label: Text(isCameraPaused ? "Resume System" : "Pause System"),
          ),
          OutlinedButton.icon(
            onPressed: _logout,
            icon: const Icon(Icons.logout),
            label: const Text("Test Logout"),
          ),
        ],
      ),
    );
  }

  Widget _buildSettingsCard() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.black26,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            "Security: ",
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(width: 8),
          ChoiceChip(
            label: const Text("Standard"),
            selected: livenessMode == 'standard',
            onSelected: (val) => setState(() => livenessMode = 'standard'),
          ),
          const SizedBox(width: 8),
          ChoiceChip(
            label: const Text("High"),
            selected: livenessMode == 'blink',
            onSelected: (val) => setState(() => livenessMode = 'blink'),
          ),
        ],
      ),
    );
  }

  void _logout() async {
    if (_controller == null || !_controller!.value.isInitialized) return;
    try {
      final XFile image = await _controller!.takePicture();
      final Uint8List bytes = await image.readAsBytes();
      final response = await _apiService.logout(bytes);
      if (response['match_status'] == true) {
        Fluttertoast.showToast(msg: "Goodbye ${response['user']}!");
      } else {
        Fluttertoast.showToast(msg: response['error'] ?? "Unknown user!");
      }
    } catch (e) {
      Fluttertoast.showToast(msg: "Logout failed: $e");
    }
  }

  void _downloadLogs() async {
    final url = Uri.parse(_apiService.getAttendanceLogsUrl());
    if (await canLaunchUrl(url)) {
      await launchUrl(url);
      Fluttertoast.showToast(msg: "Logs downloaded successfully");
    } else {
      Fluttertoast.showToast(msg: "Could not launch download URL");
    }
  }

  void _showSettingsDialog() {
    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocalState) => AlertDialog(
          title: const Text("Kiosk Configuration"),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Camera Source
                DropdownButtonFormField<int>(
                  value: cameraIndex,
                  decoration: const InputDecoration(labelText: "Active Camera"),
                  items: List.generate(
                    widget.cameras.length,
                    (i) => DropdownMenuItem(
                      value: i,
                      child: Text(widget.cameras[i].name),
                    ),
                  ),
                  onChanged: (val) {
                    if (val != null) {
                      _switchCamera(val);
                      setLocalState(() {});
                    }
                  },
                ),
                const SizedBox(height: 24),
                // Popup Duration
                Text("Verification Popup Auto-Close: ${popupDuration}s"),
                Slider(
                  value: popupDuration.toDouble(),
                  min: 1,
                  max: 20,
                  divisions: 19,
                  onChanged: (val) {
                    setState(() => popupDuration = val.toInt());
                    setLocalState(() {});
                    _updateSetting('popupDuration', val.toInt());
                  },
                ),
                const SizedBox(height: 16),
                // Distance Sensitivity
                Text(
                  "Distance Sensitivity (Min Face Width): ${(minFaceWidth * 100).toInt()}%",
                ),
                Slider(
                  value: minFaceWidth,
                  min: 0.1,
                  max: 0.5,
                  divisions: 40,
                  onChanged: (val) {
                    setState(() => minFaceWidth = val);
                    setLocalState(() {});
                    _updateSetting('minFaceWidth', val);
                  },
                ),
                const SizedBox(height: 8),
                Text(
                  "Higher value = User must be closer.",
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 24),
                const Divider(),
                SwitchListTile(
                  title: const Text("Show Activity Sidebar"),
                  subtitle: const Text(
                    "Display last 5 check-ins on large screens",
                  ),
                  value: showRecentHistory,
                  onChanged: (val) {
                    setState(() => showRecentHistory = val);
                    setLocalState(() {});
                    _updateSetting('showRecentHistory', val);
                  },
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  value: instructionAudioMode,
                  decoration: const InputDecoration(
                    labelText: "Instruction Audio Mode",
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'voice_and_tone',
                      child: Text('Voice + Tone'),
                    ),
                    DropdownMenuItem(
                      value: 'tone_only',
                      child: Text('Tone Only'),
                    ),
                    DropdownMenuItem(value: 'off', child: Text('Off')),
                  ],
                  onChanged: (val) {
                    if (val == null) return;
                    setState(() => instructionAudioMode = val);
                    setLocalState(() {});
                    _updateSetting('instructionAudioMode', val);
                  },
                ),
                const SizedBox(height: 16),
                Text("TTS Speech Rate: ${ttsSpeechRate.toStringAsFixed(2)}x"),
                Slider(
                  value: ttsSpeechRate,
                  min: 0.25,
                  max: 1.0,
                  divisions: 15,
                  label: '${ttsSpeechRate.toStringAsFixed(2)}x',
                  onChanged: (val) {
                    setState(() => ttsSpeechRate = val);
                    setLocalState(() {});
                    _updateSetting('ttsSpeechRate', val);
                    _flutterTts.setSpeechRate(val);
                  },
                ),
                const SizedBox(height: 16),
                SwitchListTile(
                  title: const Text("Move Closer Prompt"),
                  subtitle: const Text(
                    "Play a move-closer instruction when user is too far.",
                  ),
                  value: promptMoveCloser,
                  onChanged: (val) {
                    setState(() => promptMoveCloser = val);
                    setLocalState(() {});
                    _updateSetting('promptMoveCloser', val);
                  },
                ),
                SwitchListTile(
                  title: const Text("Blink Prompt"),
                  subtitle: const Text(
                    "Play a blink instruction when liveness detection requires it.",
                  ),
                  value: promptBlink,
                  onChanged: (val) {
                    setState(() => promptBlink = val);
                    setLocalState(() {});
                    _updateSetting('promptBlink', val);
                  },
                ),
                const SizedBox(height: 16),
                // Live Calibration Display
                if (currentBox != null)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Theme.of(
                        context,
                      ).colorScheme.primaryContainer.withOpacity(0.3),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Theme.of(
                          context,
                        ).colorScheme.primary.withOpacity(0.5),
                      ),
                    ),
                    child: Column(
                      children: [
                        const Text(
                          "LIVE CALIBRATION",
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          "Current Face Width: ${(currentBox!['width']! * 100).toInt()}%",
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Theme.of(context).colorScheme.primary,
                            fontSize: 18,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text("DONE"),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRecentSidebar(BoxConstraints constraints) {
    if (_recentVerifications.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.history,
              size: 48,
              color: Theme.of(context).colorScheme.primary.withOpacity(0.2),
            ),
            const SizedBox(height: 16),
            const Text(
              "No recent activity",
              style: TextStyle(
                color: Colors.black26,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final bool boundedHeight = constraints.maxHeight.isFinite;
        final recentList = ListView.separated(
          shrinkWrap: !boundedHeight,
          physics: boundedHeight ? null : const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          itemCount: _recentVerifications.length,
          separatorBuilder: (context, index) => const SizedBox(height: 12),
          itemBuilder: (context, index) {
            final item = _recentVerifications[index];
            return Card(
              elevation: 0,
              color: Theme.of(
                context,
              ).colorScheme.surfaceContainerHighest.withOpacity(0.3),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(
                  color: Theme.of(
                    context,
                  ).colorScheme.outlineVariant.withOpacity(0.5),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12.0),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Theme.of(context).colorScheme.primary,
                          width: 2,
                        ),
                        image: DecorationImage(
                          image: MemoryImage(item['image']),
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item['name'],
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            item['time'],
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: Colors.black45),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.check_circle,
                      size: 16,
                      color: Colors.green,
                    ),
                  ],
                ),
              ),
            );
          },
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  Icon(
                    Icons.flash_on,
                    size: 16,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    "RECENT ACTIVITY",
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      letterSpacing: 1.5,
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ],
              ),
            ),
            if (boundedHeight) Expanded(child: recentList) else recentList,
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Attendance Windows',
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      letterSpacing: 1.2,
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  ...attendanceWindows.map((window) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            margin: const EdgeInsets.only(top: 6, right: 10),
                            decoration: BoxDecoration(
                              color: Theme.of(context).colorScheme.primary,
                              shape: BoxShape.circle,
                            ),
                          ),
                          Expanded(
                            child: RichText(
                              text: TextSpan(
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onSurface,
                                      height: 1.4,
                                    ),
                                children: [
                                  TextSpan(
                                    text: '${window['label']} ',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.copyWith(
                                          fontWeight: FontWeight.w700,
                                          color: Theme.of(
                                            context,
                                          ).colorScheme.onSurface,
                                        ),
                                  ),
                                  TextSpan(
                                    text: window['time'],
                                    style: Theme.of(context).textTheme.bodySmall
                                        ?.copyWith(
                                          color: Theme.of(
                                            context,
                                          ).colorScheme.onSurfaceVariant,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  void dispose() {
    _controller?.dispose();
    _timer?.cancel();
    _clockTimer?.cancel();
    _audioPlayer.dispose();
    _flutterTts.stop();
    super.dispose();
  }
}
