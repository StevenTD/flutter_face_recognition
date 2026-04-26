import 'package:flutter/material.dart';

class ScannerOverlay extends StatelessWidget {
  final Map<String, double>? box;
  final int? countdown;
  final bool awaitingBlink;
  final bool blinkDetected;
  final bool isTooFar;
  final bool isOutsideCropArea;
  final bool isMirrored;

  const ScannerOverlay({
    super.key,
    this.box,
    this.countdown,
    this.awaitingBlink = false,
    this.blinkDetected = false,
    this.isTooFar = false,
    this.isOutsideCropArea = false,
    this.isMirrored = true,
  });

  @override
  Widget build(BuildContext context) {
    if (box == null) return const SizedBox.shrink();

    final Color borderColor = (isTooFar || isOutsideCropArea)
        ? Colors.redAccent
        : awaitingBlink
            ? Colors.amber.shade400
            : (blinkDetected || (countdown == 0))
                ? Colors.greenAccent.shade400
                : Theme.of(context).colorScheme.primary;

    // Adjust X for mirroring
    double x = box!['x']!;
    if (isMirrored) {
      x = 1.0 - (box!['x']! + box!['width']!);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        return Stack(
          children: [
            Positioned(
              left: x * constraints.maxWidth,
              top: box!['y']! * constraints.maxHeight,
              width: box!['width']! * constraints.maxWidth,
              height: box!['height']! * constraints.maxHeight,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                decoration: BoxDecoration(
                  border: Border.all(
                    color: borderColor,
                    width: 4,
                  ), // Thicker border
                  borderRadius: BorderRadius.circular(
                    24,
                  ), // More rounded M3 style
                  boxShadow: [
                    BoxShadow(
                      color: borderColor.withOpacity(0.4),
                      blurRadius: 20,
                      spreadRadius: 2,
                    ),
                  ],
                ),
                child: Center(child: _buildInsideBoxContent(context)),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildInsideBoxContent(BuildContext context) {
    if (isTooFar || isOutsideCropArea) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.black54,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          isTooFar ? "MOVE CLOSER" : "CENTER FACE",
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
                color: Colors.redAccent,
                fontWeight: FontWeight.bold,
                letterSpacing: 2,
              ),
        ),
      );
    }
    if (countdown != null && countdown! > 0) {
      return Text(
        "$countdown",
        style: Theme.of(context).textTheme.displayLarge?.copyWith(
          fontSize: 120, // Huge display number
          color: Colors.white,
          shadows: [const Shadow(blurRadius: 30, color: Colors.black)],
        ),
      );
    }
    if (awaitingBlink && !blinkDetected) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.black54,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          "BLINK NOW",
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
            color: Colors.amber.shade400,
            fontWeight: FontWeight.bold,
            letterSpacing: 2,
          ),
        ),
      );
    }
    return const SizedBox.shrink();
  }
}
