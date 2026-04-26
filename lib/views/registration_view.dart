import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:audioplayers/audioplayers.dart';

import '../services/api_service.dart';
import '../services/face_mesh_service.dart';
import '../widgets/scanner_overlay.dart';

class RegistrationView extends StatefulWidget {
  final List<CameraDescription> cameras;
  const RegistrationView({super.key, required this.cameras});

  @override
  State<RegistrationView> createState() => _RegistrationViewState();
}

class _RegistrationViewState extends State<RegistrationView> {
  CameraController? _controller;
  final ApiService _apiService = ApiService();
  final FaceMeshService _faceMeshService = FaceMeshService();
  final AudioPlayer _audioPlayer = AudioPlayer();
  final FlutterTts _flutterTts = FlutterTts();
  late final Uint8List _successTone;
  late final Uint8List _moveCloserTone;
  late final Uint8List _blinkTone;
  late final Uint8List _failureTone;

  final TextEditingController _usernameController = TextEditingController();
  List<Map<String, dynamic>> _capturedPhotos = [];
  bool isProcessing = false;
  bool isCameraPaused = false;
  bool isEngineInitializing = true;
  String currentCondition = '';
  List<String> conditions = [
    'Without Glasses',
    'With Glasses',
    'Smiling',
    'Neutral',
  ];

  // Liveness detection variables
  bool isTooFar = false;
  DateTime? _lastMoveCloserPrompt;
  DateTime? _lastBlinkPrompt;
  int? countdown;
  bool awaitingBlink = false;
  bool blinkDetected = false;
  Map<String, double>? currentBox;
  Timer? _timer;

  static const double earThreshold = 0.22;
  int earConsecFrames = 0;
  bool _isDetecting = false;

  @override
  void initState() {
    super.initState();
    _initializeAudio();
    _faceMeshService.onResults = (landmarks) {
      if (isCameraPaused || isProcessing) {
        if (mounted) setState(() => currentBox = null);
        return;
      }
      _handleDetection(landmarks);
    };

    Future.delayed(const Duration(seconds: 1), () async {
      await _faceMeshService.initialize();
      if (mounted) setState(() => isEngineInitializing = false);
      _startDetectionLoop();
      _initializeCamera();
    });
  }

  @override
  void dispose() {
    _controller?.dispose();
    _audioPlayer.dispose();
    _flutterTts.stop();
    _timer?.cancel();
    _usernameController.dispose();
    super.dispose();
  }

  Future<void> _initializeAudio() async {
    _successTone = _generateTone(880, 0.18, harmonics: [1320], volume: 0.7);
    _moveCloserTone = _generateTone(560, 0.12, harmonics: [640], volume: 0.55);
    _blinkTone = _generateTone(660, 0.15, harmonics: [990], volume: 0.6);
    _failureTone = _generateTone(220, 0.3, harmonics: [330], volume: 0.8);
  }

  Uint8List _generateTone(
    double frequency,
    double duration, {
    List<double> harmonics = const [],
    double volume = 1.0,
  }) {
    const sampleRate = 44100;
    final samples = (sampleRate * duration).toInt();
    final buffer = Uint8List(samples * 2); // 16-bit PCM

    for (int i = 0; i < samples; i++) {
      double sample = 0.0;
      sample += volume * sin(2 * pi * frequency * i / sampleRate);
      for (final harmonic in harmonics) {
        sample += volume * 0.3 * sin(2 * pi * harmonic * i / sampleRate);
      }
      sample = sample.clamp(-1.0, 1.0);
      final int16Sample = (sample * 32767).toInt();
      buffer[i * 2] = int16Sample & 0xFF;
      buffer[i * 2 + 1] = (int16Sample >> 8) & 0xFF;
    }
    return buffer;
  }

  void _initializeCamera() async {
    if (widget.cameras.isEmpty) return;

    _controller = CameraController(
      widget.cameras[0],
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

  void _handleDetection(List<Landmark> landmarks) {
    if (landmarks.isEmpty) {
      if (mounted) setState(() => currentBox = null);
      return;
    }

    final box = _faceMeshService.getBoundingBox(landmarks);
    if (box == null) return;
    final faceWidth = box['width']!;

    if (mounted) {
      setState(() {
        currentBox = box;
        isTooFar = faceWidth < 0.22;
      });
    }

    if (isTooFar) {
      _timer?.cancel();
      countdown = null;
      _promptMoveCloser();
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

    _handleLivenessMode();
  }

  void _handleLivenessMode() {
    if (!blinkDetected) {
      if (!awaitingBlink) {
        if (mounted) {
          setState(() {
            awaitingBlink = true;
            blinkDetected = false;
          });
        }
      }
      _promptBlink();
    } else if (blinkDetected) {
      // Ready to capture
    }
  }

  void _promptMoveCloser() {
    if (_lastMoveCloserPrompt == null ||
        DateTime.now().difference(_lastMoveCloserPrompt!) >
            const Duration(seconds: 3)) {
      _lastMoveCloserPrompt = DateTime.now();
      _playAudio(_moveCloserTone);
      _flutterTts.speak("Please move closer to the camera");
    }
  }

  void _promptBlink() {
    if (_lastBlinkPrompt == null ||
        DateTime.now().difference(_lastBlinkPrompt!) >
            const Duration(seconds: 5)) {
      _lastBlinkPrompt = DateTime.now();
      _playAudio(_blinkTone);
      _flutterTts.speak("Please blink to verify liveness");
    }
  }

  void _playAudio(Uint8List tone) async {
    try {
      await _audioPlayer.play(BytesSource(tone));
    } catch (_) {}
  }

  void _capturePhoto(String condition) async {
    if (isProcessing || _controller == null || !blinkDetected) return;

    setState(() => isProcessing = true);
    try {
      final XFile image = await _controller!.takePicture();
      final Uint8List bytes = await image.readAsBytes();

      setState(() {
        _capturedPhotos.add({
          'condition': condition,
          'bytes': bytes,
          'timestamp': DateTime.now(),
        });
        blinkDetected = false;
        awaitingBlink = false;
        currentCondition = '';
        _lastBlinkPrompt = null; // Reset to allow new prompts
      });

      _playAudio(_successTone);
      Fluttertoast.showToast(msg: "Photo captured for $condition");
    } catch (e) {
      Fluttertoast.showToast(msg: "Capture failed: $e");
    } finally {
      setState(() => isProcessing = false);
    }
  }

  void _submitRegistration() async {
    if (_usernameController.text.trim().isEmpty) {
      Fluttertoast.showToast(msg: "Please enter a username");
      return;
    }

    if (_capturedPhotos.isEmpty) {
      Fluttertoast.showToast(msg: "Please capture at least one photo");
      return;
    }

    setState(() => isProcessing = true);
    try {
      for (var photo in _capturedPhotos) {
        final response = await _apiService.register(
          _usernameController.text.trim(),
          photo['bytes'] as Uint8List,
        );
        if (response['registration_status'] != 200) {
          Fluttertoast.showToast(
            msg:
                response['error'] ??
                "Registration failed for ${photo['condition']}",
          );
          return;
        }
      }
      Fluttertoast.showToast(msg: "All photos registered successfully!");
      Navigator.pop(context);
    } catch (e) {
      Fluttertoast.showToast(msg: "Error: $e");
    } finally {
      setState(() => isProcessing = false);
    }
  }

  // ─── UI HELPERS ─────────────────────────────────────────────────

  IconData _conditionIcon(String condition) {
    switch (condition) {
      case 'Without Glasses':
        return Icons.visibility_off_outlined;
      case 'With Glasses':
        return Icons.visibility_outlined;
      case 'Smiling':
        return Icons.sentiment_very_satisfied_outlined;
      case 'Neutral':
        return Icons.sentiment_neutral_outlined;
      default:
        return Icons.photo_camera;
    }
  }

  Color _statusColor(BuildContext context) {
    if (isTooFar) return Colors.redAccent;
    if (awaitingBlink && !blinkDetected) return Colors.amber.shade700;
    if (blinkDetected) return const Color(0xFF43A047);
    return Theme.of(context).colorScheme.primary;
  }

  String _statusText() {
    if (isEngineInitializing) return 'Initializing AI engine…';
    if (_controller == null || !_controller!.value.isInitialized) {
      return 'Starting camera…';
    }
    if (currentBox == null) return 'Position your face in the frame';
    if (isTooFar) return 'Move closer to the camera';
    if (awaitingBlink && !blinkDetected) return 'Blink to verify liveness';
    if (blinkDetected && currentCondition.isEmpty) return 'Select a condition below';
    if (blinkDetected && currentCondition.isNotEmpty) return 'Ready — tap capture!';
    return 'Position your face in the frame';
  }

  // ─── BUILD ──────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final bool hasPreview =
        _controller != null && _controller!.value.isInitialized;

    return Scaffold(
      backgroundColor: colorScheme.surface,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth > 900;
            final isCompact = constraints.maxWidth < 500;

            return Column(
              children: [
                // ── Top bar ──────────────────────────────────────
                _buildTopBar(context, colorScheme),

                // ── Main content ─────────────────────────────────
                Expanded(
                  child: isWide
                      ? _buildWideLayout(context, hasPreview, colorScheme)
                      : _buildNarrowLayout(
                          context, hasPreview, colorScheme, isCompact),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildTopBar(BuildContext context, ColorScheme colorScheme) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        border: Border(
          bottom: BorderSide(
            color: colorScheme.outlineVariant.withOpacity(0.3),
          ),
        ),
      ),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.arrow_back_rounded),
            style: IconButton.styleFrom(
              backgroundColor: colorScheme.surfaceContainerHighest.withOpacity(0.5),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          const SizedBox(width: 16),
          Icon(
            Icons.person_add_alt_1_rounded,
            color: colorScheme.primary,
            size: 28,
          ),
          const SizedBox(width: 10),
          Text(
            'New Registration',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: colorScheme.onSurface,
                ),
          ),
          const Spacer(),
          // Photo count badge
          if (_capturedPhotos.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFF43A047).withOpacity(0.1),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: const Color(0xFF43A047).withOpacity(0.3),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.check_circle_rounded,
                      size: 16, color: Color(0xFF43A047)),
                  const SizedBox(width: 6),
                  Text(
                    '${_capturedPhotos.length} photo${_capturedPhotos.length != 1 ? 's' : ''}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF43A047),
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  // ─── WIDE LAYOUT (>900px) ───────────────────────────────────────

  Widget _buildWideLayout(
      BuildContext context, bool hasPreview, ColorScheme colorScheme) {
    return Padding(
      padding: const EdgeInsets.all(24.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Left: Camera Preview (dominant)
          Expanded(
            flex: 3,
            child: _buildCameraSection(context, hasPreview, colorScheme),
          ),
          const SizedBox(width: 24),
          // Right: Controls sidebar
          SizedBox(
            width: 340,
            child: _buildControlsSidebar(context, colorScheme),
          ),
        ],
      ),
    );
  }

  // ─── NARROW LAYOUT (<900px) ─────────────────────────────────────

  Widget _buildNarrowLayout(BuildContext context, bool hasPreview,
      ColorScheme colorScheme, bool isCompact) {
    return SingleChildScrollView(
      padding: EdgeInsets.all(isCompact ? 12 : 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Username input
          _buildUsernameField(context, colorScheme),
          const SizedBox(height: 16),

          // Camera preview
          _buildCameraSection(context, hasPreview, colorScheme),
          const SizedBox(height: 16),

          // Status indicator
          _buildStatusBanner(context, colorScheme),
          const SizedBox(height: 16),

          // Condition selector
          _buildConditionSelector(context, colorScheme),
          const SizedBox(height: 16),

          // Capture button
          if (currentCondition.isNotEmpty)
            _buildCaptureButton(context, colorScheme),

          if (currentCondition.isNotEmpty) const SizedBox(height: 16),

          // Captured photos strip
          if (_capturedPhotos.isNotEmpty) ...[
            _buildCapturedPhotosStrip(context, colorScheme),
            const SizedBox(height: 16),
          ],

          // Submit button
          _buildSubmitButton(context, colorScheme),
          const SizedBox(height: 20),
        ],
      ),
    );
  }

  // ─── CONTROLS SIDEBAR (for wide layout) ─────────────────────────

  Widget _buildControlsSidebar(BuildContext context, ColorScheme colorScheme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Username
        _buildUsernameField(context, colorScheme),
        const SizedBox(height: 20),

        // Status
        _buildStatusBanner(context, colorScheme),
        const SizedBox(height: 20),

        // Conditions
        _buildConditionSelector(context, colorScheme),
        const SizedBox(height: 16),

        // Capture
        if (currentCondition.isNotEmpty)
          _buildCaptureButton(context, colorScheme),

        if (currentCondition.isNotEmpty) const SizedBox(height: 16),

        // Captured photos
        if (_capturedPhotos.isNotEmpty)
          _buildCapturedPhotosStrip(context, colorScheme),

        const Spacer(),

        // Submit
        _buildSubmitButton(context, colorScheme),
      ],
    );
  }

  // ─── REUSABLE COMPONENTS ────────────────────────────────────────

  Widget _buildUsernameField(BuildContext context, ColorScheme colorScheme) {
    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colorScheme.outlineVariant.withOpacity(0.4)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: TextField(
        controller: _usernameController,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
        decoration: InputDecoration(
          hintText: 'Enter employee ID',
          labelText: 'Employee ID',
          prefixIcon: Icon(Icons.badge_outlined, color: colorScheme.primary),
          border: InputBorder.none,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        ),
      ),
    );
  }

  Widget _buildCameraSection(
      BuildContext context, bool hasPreview, ColorScheme colorScheme) {
    final double aspectRatio = hasPreview
        ? (_controller!.value.previewSize?.width ?? 16) /
            (_controller!.value.previewSize?.height ?? 9)
        : 16 / 9;

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        color: Colors.black,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.15),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: AspectRatio(
        aspectRatio: aspectRatio,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Camera feed
            if (hasPreview)
              CameraPreview(_controller!)
            else
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 32,
                      height: 32,
                      child: CircularProgressIndicator(
                        strokeWidth: 3,
                        color: colorScheme.primary,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      isEngineInitializing
                          ? 'Initializing AI Engine…'
                          : 'Starting Camera…',
                      style: TextStyle(
                        color: Colors.white.withOpacity(0.7),
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),

            // Scanner overlay
            if (hasPreview)
              ScannerOverlay(
                box: currentBox,
                countdown: countdown,
                awaitingBlink: awaitingBlink,
                blinkDetected: blinkDetected,
                isTooFar: isTooFar,
              ),

            // Active condition badge overlay (top-left)
            if (currentCondition.isNotEmpty)
              Positioned(
                top: 16,
                left: 16,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.6),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: colorScheme.primary.withOpacity(0.5),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _conditionIcon(currentCondition),
                        color: Colors.white,
                        size: 16,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        currentCondition,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

            // Liveness status pill (top-right)
            if (hasPreview)
              Positioned(
                top: 16,
                right: 16,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 400),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: _statusColor(context).withOpacity(0.15),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: _statusColor(context).withOpacity(0.5),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: _statusColor(context),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        blinkDetected
                            ? 'LIVE'
                            : awaitingBlink
                                ? 'BLINK'
                                : isTooFar
                                    ? 'TOO FAR'
                                    : 'DETECTING',
                        style: TextStyle(
                          color: _statusColor(context),
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.2,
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

  Widget _buildStatusBanner(BuildContext context, ColorScheme colorScheme) {
    final color = _statusColor(context);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 400),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: color.withOpacity(0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withOpacity(0.2)),
      ),
      child: Row(
        children: [
          Icon(
            blinkDetected
                ? Icons.check_circle_outline_rounded
                : awaitingBlink
                    ? Icons.remove_red_eye_outlined
                    : isTooFar
                        ? Icons.zoom_in_rounded
                        : Icons.face_retouching_natural,
            color: color,
            size: 22,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              _statusText(),
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
          ),
          if (isProcessing)
            SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: color,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildConditionSelector(
      BuildContext context, ColorScheme colorScheme) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colorScheme.outlineVariant.withOpacity(0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.photo_library_outlined,
                  size: 18, color: colorScheme.primary),
              const SizedBox(width: 8),
              Text(
                'Select Photo Condition',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: colorScheme.onSurface,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: conditions.map((condition) {
              final isCaptured =
                  _capturedPhotos.any((p) => p['condition'] == condition);
              final isSelected = currentCondition == condition;

              return _buildConditionChip(
                context,
                condition: condition,
                isCaptured: isCaptured,
                isSelected: isSelected,
                colorScheme: colorScheme,
                onTap: isCaptured
                    ? null
                    : () => setState(() => currentCondition = condition),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildConditionChip(
    BuildContext context, {
    required String condition,
    required bool isCaptured,
    required bool isSelected,
    required ColorScheme colorScheme,
    VoidCallback? onTap,
  }) {
    final Color bgColor;
    final Color fgColor;
    final Color borderColor;

    if (isCaptured) {
      bgColor = const Color(0xFF43A047).withOpacity(0.1);
      fgColor = const Color(0xFF43A047);
      borderColor = const Color(0xFF43A047).withOpacity(0.3);
    } else if (isSelected) {
      bgColor = colorScheme.primary.withOpacity(0.12);
      fgColor = colorScheme.primary;
      borderColor = colorScheme.primary.withOpacity(0.4);
    } else {
      bgColor = colorScheme.surfaceContainerHighest.withOpacity(0.5);
      fgColor = colorScheme.onSurface.withOpacity(0.7);
      borderColor = colorScheme.outlineVariant.withOpacity(0.4);
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: borderColor, width: isSelected ? 2 : 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isCaptured
                    ? Icons.check_circle_rounded
                    : _conditionIcon(condition),
                size: 18,
                color: fgColor,
              ),
              const SizedBox(width: 8),
              Text(
                condition,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: fgColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCaptureButton(BuildContext context, ColorScheme colorScheme) {
    final bool canCapture = blinkDetected && currentCondition.isNotEmpty;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: canCapture ? () => _capturePhoto(currentCondition) : null,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: canCapture
                  ? LinearGradient(
                      colors: [
                        colorScheme.primary,
                        colorScheme.primary.withOpacity(0.8),
                      ],
                    )
                  : null,
              color: canCapture ? null : colorScheme.surfaceContainerHighest,
              boxShadow: canCapture
                  ? [
                      BoxShadow(
                        color: colorScheme.primary.withOpacity(0.3),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ]
                  : null,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.camera_alt_rounded,
                  color: canCapture
                      ? Colors.white
                      : colorScheme.onSurface.withOpacity(0.4),
                  size: 22,
                ),
                const SizedBox(width: 10),
                Text(
                  canCapture
                      ? 'Capture — $currentCondition'
                      : 'Blink to enable capture',
                  style: TextStyle(
                    color: canCapture
                        ? Colors.white
                        : colorScheme.onSurface.withOpacity(0.4),
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCapturedPhotosStrip(
      BuildContext context, ColorScheme colorScheme) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colorScheme.outlineVariant.withOpacity(0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.collections_outlined,
                  size: 16, color: colorScheme.primary),
              const SizedBox(width: 8),
              Text(
                'Captured Photos',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: colorScheme.onSurface,
                ),
              ),
              const Spacer(),
              Text(
                '${_capturedPhotos.length} / ${conditions.length}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: colorScheme.onSurface.withOpacity(0.5),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 88,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _capturedPhotos.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (context, index) {
                final photo = _capturedPhotos[index];
                return Column(
                  children: [
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: const Color(0xFF43A047).withOpacity(0.4),
                              width: 2,
                            ),
                            image: DecorationImage(
                              image: MemoryImage(photo['bytes'] as Uint8List),
                              fit: BoxFit.cover,
                            ),
                          ),
                        ),
                        Positioned(
                          top: -6,
                          right: -6,
                          child: GestureDetector(
                            onTap: () {
                              setState(() {
                                _capturedPhotos.removeAt(index);
                              });
                            },
                            child: Container(
                              decoration: const BoxDecoration(
                                color: Colors.white,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.cancel,
                                color: Colors.redAccent,
                                size: 20,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      (photo['condition'] as String).split(' ').last,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w500,
                        color: colorScheme.onSurface.withOpacity(0.6),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSubmitButton(BuildContext context, ColorScheme colorScheme) {
    final bool canSubmit =
        _capturedPhotos.isNotEmpty && !isProcessing;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: canSubmit ? _submitRegistration : null,
        borderRadius: BorderRadius.circular(16),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          padding: const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: canSubmit
                ? const LinearGradient(
                    colors: [Color(0xFF43A047), Color(0xFF2E7D32)],
                  )
                : null,
            color: canSubmit ? null : colorScheme.surfaceContainerHighest.withOpacity(0.5),
            boxShadow: canSubmit
                ? [
                    BoxShadow(
                      color: const Color(0xFF43A047).withOpacity(0.25),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (isProcessing)
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: Colors.white,
                  ),
                )
              else
                Icon(
                  Icons.how_to_reg_rounded,
                  color: canSubmit
                      ? Colors.white
                      : colorScheme.onSurface.withOpacity(0.3),
                  size: 22,
                ),
              const SizedBox(width: 10),
              Text(
                isProcessing
                    ? 'Registering…'
                    : canSubmit
                        ? 'Submit Registration'
                        : 'Capture photos to continue',
                style: TextStyle(
                  color: canSubmit
                      ? Colors.white
                      : colorScheme.onSurface.withOpacity(0.3),
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                  letterSpacing: 0.3,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
