import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/glass.dart';
import '../widgets/liquid_notch.dart';
import '../widgets/ui_kit.dart';

void showScannerSheet(BuildContext context) {
  showAppSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => const ScannerSheet(),
  );
}

class ScannerSheet extends StatefulWidget {
  const ScannerSheet({super.key});

  @override
  State<ScannerSheet> createState() => _ScannerSheetState();
}

class _ScannerSheetState extends State<ScannerSheet> with SingleTickerProviderStateMixin {
  late final AnimationController _scanAnim =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1800))..repeat(reverse: true);
  final TextEditingController _manualInput = TextEditingController();
  String? _capturedPath;
  Timer? _hapticTimer;

  @override
  void dispose() {
    _hapticTimer?.cancel();
    _scanAnim.dispose();
    _manualInput.dispose();
    super.dispose();
  }

  Future<void> _pickHardwarePhoto(ImageSource source) async {
    HapticFeedback.selectionClick();
    try {
      final picker = ImagePicker();
      final file = await picker.pickImage(
        source: source,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 85,
        preferredCameraDevice: CameraDevice.rear,
      );
      if (file == null || !mounted) return;
      setState(() => _capturedPath = file.path);
      _unavailable();
    } catch (_) {
      if (!mounted) return;
      showNotchToast(context, 'Could not open the photo. Please try again.',
          icon: PhosphorIconsFill.warningOctagon, accent: context.gc.danger);
    }
  }

  void _unavailable() {
    showNotchToast(context, 'Analysis is not connected. No food assessment was made.',
        icon: PhosphorIconsRegular.info, accent: context.gc.accent);
  }

  void _simulateScan({required bool clean}) {
    if (clean) {
      HapticFeedback.lightImpact();
      showNotchToast(
        context,
        'Sample only: Rolled oats · NOVA 1',
        icon: PhosphorIconsFill.checkCircle,
        accent: context.gc.sage,
      );
    } else {
      HapticFeedback.heavyImpact();
      _hapticTimer?.cancel();
      _hapticTimer = Timer(const Duration(milliseconds: 140), () {
        HapticFeedback.heavyImpact();
      });
      showNotchToast(
        context,
        'Sample only: Peanuts and Red 40 listed',
        icon: PhosphorIconsFill.warningOctagon,
        accent: context.gc.danger,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final h = MediaQuery.sizeOf(context).height;

    return Container(
      constraints: BoxConstraints(maxHeight: h * 0.88),
      padding: sheetPad(context),
      decoration: sheetDecoration(gc),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetHandle(),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Food Label Preview',
                        style: AppTheme.f(22, weight: FontWeight.w800, color: gc.text),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Preview only · analysis is not connected',
                        style: AppTheme.f(12.5, weight: FontWeight.w500, color: gc.textSecondary),
                      ),
                    ],
                  ),
                ),
                RoundAction(
                  size: 38,
                  label: 'Pick from Gallery',
                  onTap: () => _pickHardwarePhoto(ImageSource.gallery),
                  child: Icon(
                    PhosphorIconsRegular.image,
                    size: 18,
                    color: gc.text,
                  ),
                ),
                const SizedBox(width: 6),
                RoundAction(
                  size: 38,
                  label: 'Live Camera Capture',
                  onTap: () => _pickHardwarePhoto(ImageSource.camera),
                  child: Icon(
                    PhosphorIconsFill.camera,
                    size: 18,
                    color: gc.accent,
                  ),
                ),
                const SizedBox(width: 6),
              ],
            ),
            const SizedBox(height: 20),
            // Viewfinder reticle box with real camera stream hook
            AspectRatio(
              aspectRatio: 1.25,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _pickHardwarePhoto(ImageSource.camera),
                  child: Container(
                    color: Colors.black.withValues(alpha: 0.85),
                    child: Stack(
                      children: [
                        if (_capturedPath != null)
                          Positioned.fill(
                            child: Image.file(
                              File(_capturedPath!),
                              fit: BoxFit.cover,
                            ),
                          ),
                        // Viewfinder corner marks
                        Center(
                          child: Container(
                            width: 220,
                            height: 150,
                            decoration: BoxDecoration(
                              border: Border.all(color: gc.accent.withValues(alpha: 0.8), width: 2),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Center(
                              child: Icon(
                                PhosphorIconsRegular.textT,
                                size: 48,
                                color: Colors.white.withValues(alpha: 0.3),
                              ),
                            ),
                          ),
                        ),
                        // Animated scanning laser line
                        AnimatedBuilder(
                          animation: _scanAnim,
                          builder: (context, _) {
                            return Positioned(
                              top: 40 + _scanAnim.value * 120,
                              left: 50,
                              right: 50,
                              child: Container(
                                height: 2.5,
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [
                                      gc.accent.withValues(alpha: 0.1),
                                      gc.accent,
                                      gc.accent.withValues(alpha: 0.1),
                                    ],
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: gc.accent.withValues(alpha: 0.8),
                                      blurRadius: 10,
                                      spreadRadius: 2,
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                        // Retake button if photo captured
                        if (_capturedPath != null)
                          Positioned(
                            top: 12,
                            right: 12,
                            child: GestureDetector(
                              onTap: () => setState(() => _capturedPath = null),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.7),
                                  borderRadius: BorderRadius.circular(100),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(PhosphorIconsRegular.arrowCounterClockwise, size: 13, color: Colors.white),
                                    const SizedBox(width: 4),
                                    Text('Retake', style: AppTheme.f(11, weight: FontWeight.w700, color: Colors.white)),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        // Bottom status hint in viewfinder
                        Positioned(
                          bottom: 12,
                          left: 0,
                          right: 0,
                          child: Center(
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.65),
                                borderRadius: BorderRadius.circular(100),
                              ),
                              child: Text(
                                _capturedPath != null
                                    ? 'Photo selected · not analyzed'
                                    : 'Tap to capture camera photo',
                                style: AppTheme.f(11, weight: FontWeight.w600, color: Colors.white70),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            // Fast test buttons
            Row(
              children: [
                Expanded(
                  child: Pressable(
                    scale: 0.96,
                    onTap: () => _simulateScan(clean: true),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      decoration: BoxDecoration(
                        color: gc.sage.withValues(alpha: 0.15),
                        border: Border.all(color: gc.sage.withValues(alpha: 0.4)),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(PhosphorIconsBold.checkCircle, size: 16, color: gc.sage),
                          const SizedBox(width: 6),
                          Flexible(child: Text('Sample: Oats', style: AppTheme.f(12.5, weight: FontWeight.w700, color: gc.sage))),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Pressable(
                    scale: 0.96,
                    onTap: () => _simulateScan(clean: false),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      decoration: BoxDecoration(
                        color: gc.danger.withValues(alpha: 0.15),
                        border: Border.all(color: gc.danger.withValues(alpha: 0.4)),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(PhosphorIconsBold.warningOctagon, size: 16, color: gc.danger),
                          const SizedBox(width: 6),
                          Flexible(child: Text('Sample: Allergens', style: AppTheme.f(12.5, weight: FontWeight.w700, color: gc.danger))),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            // Manual barcode / search input
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: gc.bgRaised,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Icon(PhosphorIconsRegular.magnifyingGlass, size: 18, color: gc.textTertiary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _manualInput,
                      style: AppTheme.f(13.5, weight: FontWeight.w600, color: gc.text),
                      decoration: InputDecoration(
                        hintText: 'Enter barcode or ingredient name manually...',
                        hintStyle: AppTheme.f(13, weight: FontWeight.w500, color: gc.textTertiary),
                        border: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      onSubmitted: (txt) {
                        if (txt.trim().isNotEmpty) {
                          _unavailable();
                        }
                      },
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            // Start Basket Shopping Trip button
            Pressable(
              scale: 0.97,
              onTap: () {
                Navigator.of(context).pop();

              },
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 15),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [gc.accent, gc.brass],
                  ),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(color: gc.accent.withValues(alpha: 0.35), blurRadius: 14, offset: const Offset(0, 4)),
                  ],
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(PhosphorIconsBold.check, size: 18, color: gc.bg),
                    const SizedBox(width: 8),
                    Text(
                      'DONE',
                      style: AppTheme.f(13, weight: FontWeight.w800, color: gc.bg, letterSpacing: 0.5),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }
}
