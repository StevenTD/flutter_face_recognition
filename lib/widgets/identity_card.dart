import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class IdentityCard extends StatelessWidget {
  final String username;
  final Uint8List? imageBytes;
  final DateTime timestamp;

  const IdentityCard({
    super.key,
    required this.username,
    this.imageBytes,
    required this.timestamp,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 600,
          maxHeight: MediaQuery.of(context).size.height * 0.9,
        ),
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Card(
            elevation: 24,
            shadowColor: Colors.black54,
            color: colorScheme.surfaceContainerHigh,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(32),
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Top Success Header
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 40),
                    decoration: BoxDecoration(
                      color: colorScheme.primaryContainer.withOpacity(0.5),
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(32),
                      ),
                    ),
                    child: Column(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: colorScheme.primary,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: colorScheme.primary.withOpacity(0.4),
                                blurRadius: 30,
                                spreadRadius: 5,
                              ),
                            ],
                          ),
                          child: const Icon(
                            Icons.check,
                            color: Colors.white,
                            size: 60,
                          ),
                        ),
                        const SizedBox(height: 20),
                        Text(
                          "Verification Successful",
                          textAlign: TextAlign.center,
                          style: textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: colorScheme.onPrimaryContainer,
                          ),
                        ),
                      ],
                    ),
                  ),

                  // User Content
                  Padding(
                    padding: const EdgeInsets.all(32.0),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        bool isVertical = constraints.maxWidth < 450;

                        Widget userBadge = Container(
                          width: 140,
                          height: 140,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: colorScheme.primary,
                              width: 4,
                            ),
                            image: imageBytes != null
                                ? DecorationImage(
                                    image: MemoryImage(imageBytes!),
                                    fit: BoxFit.cover,
                                  )
                                : null,
                          ),
                          child: imageBytes == null
                              ? const Icon(Icons.person, size: 70)
                              : null,
                        );

                        Widget userDetails = Column(
                          crossAxisAlignment: isVertical
                              ? CrossAxisAlignment.center
                              : CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              username,
                              textAlign: isVertical
                                  ? TextAlign.center
                                  : TextAlign.start,
                              style: textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: colorScheme.onSurface,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              "IDENTITY VERIFIED",
                              style: textTheme.labelLarge?.copyWith(
                                color: colorScheme.primary,
                                letterSpacing: 2,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        );

                        return Column(
                          children: [
                            if (isVertical) ...[
                              userBadge,
                              const SizedBox(height: 24),
                              userDetails,
                            ] else ...[
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  userBadge,
                                  const SizedBox(width: 24),
                                  Expanded(child: userDetails),
                                ],
                              ),
                            ],
                            const SizedBox(height: 32),
                            _buildInfoRow(
                              context,
                              "RECORDED TIME",
                              DateFormat('hh:mm:ss a').format(timestamp),
                              isLarge: true,
                            ),
                            const SizedBox(height: 12),
                            _buildInfoRow(
                              context,
                              "LOCATION",
                              "MAIN ENTRANCE KIOSK",
                            ),
                            const SizedBox(height: 8),
                            _buildInfoRow(
                              context,
                              "DEPARTMENT",
                              "ENVIRONMENTAL SCIENCE",
                            ),
                          ],
                        );
                      },
                    ),
                  ),

                  // Bottom Instruction
                  Padding(
                    padding: const EdgeInsets.only(bottom: 24),
                    child: Text(
                      "You may proceed now. Closing automatically...",
                      textAlign: TextAlign.center,
                      style: textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildInfoRow(
    BuildContext context,
    String label,
    String value, {
    bool isLarge = false,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: textTheme.labelMedium?.copyWith(
              color: colorScheme.secondary,
              fontWeight: FontWeight.bold,
            ),
          ),
          Text(
            value,
            style: isLarge
                ? textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: colorScheme.primary,
                  )
                : textTheme.titleMedium?.copyWith(
                    color: colorScheme.onSurface,
                    fontWeight: FontWeight.w500,
                  ),
          ),
        ],
      ),
    );
  }
}
