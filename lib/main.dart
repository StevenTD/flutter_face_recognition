import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:google_fonts/google_fonts.dart';
import 'views/home_view.dart';

late List<CameraDescription> _cameras;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  try {
    _cameras = await availableCameras();
  } catch (e) {
    _cameras = [];
    debugPrint("Error fetching cameras: $e");
  }

  runApp(const FaceRecognitionApp());
}

class FaceRecognitionApp extends StatelessWidget {
  const FaceRecognitionApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'DENR Face Attendance Kiosk',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF2D5A27), // DENR Forest Green
          brightness: Brightness.light,
          surface: const Color(0xFFF8FAF7), // Clean, bright surface
          secondary: const Color(0xFF006B96), // DENR Deep Blue
        ),
        textTheme: GoogleFonts.outfitTextTheme(ThemeData.light().textTheme)
            .copyWith(
              displayLarge: GoogleFonts.outfit(
                fontSize: 64,
                fontWeight: FontWeight.bold,
                letterSpacing: -1,
                color: const Color(0xFF1B231A),
              ),
              displayMedium: GoogleFonts.outfit(
                fontSize: 48,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF1B231A),
              ),
              headlineMedium: GoogleFonts.outfit(
                fontSize: 28,
                fontWeight: FontWeight.w500,
                color: Colors.black54,
              ),
            ),
        cardTheme: CardThemeData(
          elevation: 2,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
          ),
          color: Colors.white,
        ),
      ),
      home: HomeView(cameras: _cameras),
    );
  }
}
