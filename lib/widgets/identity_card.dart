import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class IdentityCard extends StatelessWidget {
  final String username; // Employee ID
  final String? fullname;
  final Uint8List? imageBytes;
  final DateTime timestamp;
  final String title;
  final String statusLabel;
  final String message;
  final IconData icon;
  final Color iconColor;
  final List<Map<String, dynamic>> history;
  final String? department;
  final String? designation;
  final String? office;

  static const List<Map<String, String>> _attendanceWindowLabels = [
    {'log_type': 'MI', 'label': 'Morning In'},
    {'log_type': 'MO', 'label': 'Morning Out'},
    {'log_type': 'AI', 'label': 'Afternoon In'},
    {'log_type': 'AO', 'label': 'Afternoon Out'},
  ];

  const IdentityCard({
    super.key,
    required this.username,
    this.fullname,
    this.imageBytes,
    required this.timestamp,
    this.title = 'Verification Successful',
    this.statusLabel = 'IDENTITY VERIFIED',
    this.message = 'You may proceed now. Closing automatically...',
    this.icon = Icons.check,
    this.iconColor = Colors.green,
    this.history = const [],
    this.department,
    this.designation,
    this.office,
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
                            color: iconColor,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: iconColor.withOpacity(0.4),
                                blurRadius: 30,
                                spreadRadius: 5,
                              ),
                            ],
                          ),
                          child: Icon(icon, color: Colors.white, size: 60),
                        ),
                        const SizedBox(height: 20),
                        Text(
                          title,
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
                    padding: const EdgeInsets.all(10.0),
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

                        final locationLabel = office ?? 'MAIN ENTRANCE KIOSK';
                        final departmentLabel = department ?? 'ENVIRONMENTAL SCIENCE';

                        Widget userDetails = Column(
                          crossAxisAlignment: isVertical
                              ? CrossAxisAlignment.center
                              : CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              fullname ?? username,
                              textAlign: isVertical
                                  ? TextAlign.center
                                  : TextAlign.start,
                              style: textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: colorScheme.onSurface,
                              ),
                            ),
                            if (fullname != null) ...[
                              const SizedBox(height: 4),
                              Text(
                                'Employee ID: $username',
                                textAlign: isVertical
                                    ? TextAlign.center
                                    : TextAlign.start,
                                style: textTheme.bodyMedium?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                            const SizedBox(height: 4),
                            Text(
                              statusLabel,
                              textAlign: isVertical
                                  ? TextAlign.center
                                  : TextAlign.start,
                              style: textTheme.labelLarge?.copyWith(
                                color: colorScheme.primary,
                                letterSpacing: 2,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 16),
                            Wrap(
                              spacing: 10,
                              runSpacing: 8,
                              alignment: isVertical
                                  ? WrapAlignment.center
                                  : WrapAlignment.start,
                              children: [
                                _buildCompactInfoChip(
                                  context,
                                  Icons.location_on,
                                  locationLabel,
                                ),
                                _buildCompactInfoChip(
                                  context,
                                  Icons.apartment,
                                  departmentLabel,
                                ),
                                if (designation != null && designation!.isNotEmpty)
                                  _buildCompactInfoChip(
                                    context,
                                    Icons.work,
                                    designation!,
                                  ),
                              ],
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
                            const SizedBox(height: 20),
                            _buildInfoRow(
                              context,
                              "RECORDED TIME",
                              DateFormat('hh:mm:ss a').format(timestamp),
                              isLarge: true,
                            ),
                            if (history.isNotEmpty) ...[
                              const SizedBox(height: 24),
                              _buildHistorySection(context),
                            ],
                          ],
                        );
                      },
                    ),
                  ),

                  // Bottom Instruction
                  Padding(
                    padding: const EdgeInsets.only(bottom: 24),
                    child: Text(
                      message,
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

  Widget _buildCompactInfoChip(
    BuildContext context,
    IconData icon,
    String text,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: colorScheme.surfaceVariant,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: colorScheme.primary),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 180),
            child: Text(
              text,
              overflow: TextOverflow.ellipsis,
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHistorySection(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Attendance History',
          style: textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
            color: colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: 8),
        GridView.count(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: 2,
          crossAxisSpacing: 6,
          mainAxisSpacing: 6,
          childAspectRatio: 2.5,
          children: _attendanceWindowLabels.map((window) {
            Map<String, dynamic>? entry;
            for (int i = history.length - 1; i >= 0; i--) {
              final item = history[i];
              final logType = item['log_type']?.toString();
              final logDisplay = item['log_display']?.toString();
              if (logType == window['log_type'] ||
                  logDisplay == window['label']) {
                entry = item;
                break;
              }
            }

            final value = entry?['time']?.toString() ?? '-';
            final action = entry?['action']?.toString() ?? '';

            return Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: colorScheme.surfaceVariant,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    window['label']!,
                    style: textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  Text(
                    value,
                    style: textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  Text(
                    action.isNotEmpty ? action.toUpperCase() : '-',
                    style: textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      fontWeight: action.isNotEmpty
                          ? FontWeight.bold
                          : FontWeight.normal,
                    ),
                  ),
                ],
              ),
            );
          }).toList(),
        ),
      ],
    );
  }
}
