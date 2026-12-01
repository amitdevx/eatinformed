import '../l10n/l10n.dart';
import 'dart:async';
import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../models/food_contracts.dart';
import '../services/food_scan_service.dart';
import '../services/food_auth_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/glass.dart';
import '../widgets/liquid_notch.dart';
import '../widgets/ui_kit.dart';
import 'food_result_screen.dart';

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

class _ScannerSheetState extends State<ScannerSheet> with WidgetsBindingObserver {
  CameraController? _controller;
  bool _initializing = false;
  bool _capturing = false;
  bool _picking = false;
  bool _analyzing = false;
  int _cameraGeneration = 0;
  bool _backgrounded = false;
  Future<void> _cameraDisposal = Future<void>.value();
  String? _cameraError;
  bool _torchOn = false;
  bool _cameraPermissionDenied = false;
  String? _capturedPath;
  String? _submissionKey;
  Map<String, dynamic>? _quota;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initCamera();
    _loadQuota();
  }

  Future<void> _loadQuota() async {
    try {
      final quota = await FoodScanService.instance.loadQuota();
      if (mounted) setState(() => _quota = quota);
    } catch (_) {
      // Quota read is informative; scan submission still enforces the server limit.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _backgrounded = state != AppLifecycleState.resumed;
    // Permission prompts may emit both inactive and paused. Keep the single
    // pending initialization; dispose its result if we are still backgrounded.
    if (_initializing) return;
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      _disposeCamera();
    } else if (state == AppLifecycleState.resumed) {
      if (_controller == null || !_controller!.value.isInitialized) {
        _initCamera();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _disposeCamera();
    super.dispose();
  }

  Future<void> _disposeCamera() async {
    _cameraGeneration++;
    final c = _controller;
    _controller = null;
    _torchOn = false;
    if (c != null) {
      _cameraDisposal = c.dispose().catchError((Object _) {});
      await _cameraDisposal;
    }
  }

  Future<void> _initCamera() async {
    if (_initializing || !mounted || _backgrounded || _picking || _capturedPath != null) return;
    final generation = ++_cameraGeneration;
    setState(() {
      _initializing = true;
      _cameraError = null;
    });

    CameraController? next;
    try {
      await _cameraDisposal;
      if (!mounted || generation != _cameraGeneration) return;
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        throw CameraException('unavailable', 'No camera detected on this device.');
      }
      final backCamera = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      next = CameraController(backCamera, ResolutionPreset.high, enableAudio: false);
      await next.initialize();
      if (!mounted || generation != _cameraGeneration) {
        await next.dispose();
        return;
      }
      if (_backgrounded) {
        await next.dispose();
        return;
      }
      setState(() {
        _controller = next;
        _cameraError = null;
        _cameraPermissionDenied = false;
      });
    } catch (e) {
      await next?.dispose();
      if (mounted && generation == _cameraGeneration) {
        _cameraError = e is CameraException
            ? (e.code == 'CameraAccessDenied' || e.code == 'CameraAccessDeniedWithoutPrompt'
                  ? 'Camera permission denied. Choose a photo from gallery.'
                  : 'Camera unavailable on this device.')
            : 'Camera could not be started.';
        _cameraPermissionDenied = e is CameraException && e.code.toLowerCase().contains('denied');
      }
    } finally {
      if (mounted) {
        setState(() => _initializing = false);
        if (generation != _cameraGeneration) _initCamera();
      }
    }
  }

  Future<void> _openCameraSettings() async {
    try {
      await const MethodChannel('eatinformed/app_settings').invokeMethod<bool>('open');
    } on PlatformException {
      if (mounted) {
        showNotchToast(
          context,
          'Could not open app settings.',
          icon: PhosphorIconsRegular.info,
          accent: context.gc.accent,
        );
      }
    } on MissingPluginException {
      if (mounted) {
        showNotchToast(
          context,
          'Camera settings are available in Android App info.',
          icon: PhosphorIconsRegular.info,
          accent: context.gc.accent,
        );
      }
    }
  }

  Future<void> _toggleTorch() async {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    HapticFeedback.selectionClick();
    try {
      final next = !_torchOn;
      await c.setFlashMode(next ? FlashMode.torch : FlashMode.off);
      if (mounted) setState(() => _torchOn = next);
    } catch (_) {
      if (mounted) {
        showNotchToast(
          context,
          'Torch not supported on this device',
          icon: PhosphorIconsRegular.info,
          accent: context.gc.accent,
        );
      }
    }
  }

  Future<void> _takePhoto() async {
    final c = _controller;
    if (c == null || !c.value.isInitialized || _capturing || _picking || _analyzing) return;
    setState(() => _capturing = true);
    HapticFeedback.mediumImpact();
    try {
      final file = await c.takePicture();
      if (!mounted) return;
      setState(() {
        _capturedPath = file.path;
        _submissionKey = null;
      });
      await _disposeCamera();
      if (!mounted) return;
      _notifyPhotoReady();
    } catch (_) {
      if (mounted) {
        showNotchToast(
          context,
          'Could not capture photo. Try gallery instead.',
          icon: PhosphorIconsFill.warningOctagon,
          accent: context.gc.danger,
        );
      }
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }

  Future<void> _pickGallery() async {
    if (_picking || _capturing || _analyzing) return;
    setState(() => _picking = true);
    HapticFeedback.selectionClick();
    try {
      await _disposeCamera();
      if (!mounted) return;
      final picker = ImagePicker();
      final file = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 85,
      );
      if (file == null || !mounted) return;
      setState(() {
        _capturedPath = file.path;
        _submissionKey = null;
      });
      _notifyPhotoReady();
    } catch (_) {
      if (!mounted) return;
      showNotchToast(
        context,
        'Could not select photo from gallery.',
        icon: PhosphorIconsFill.warningOctagon,
        accent: context.gc.danger,
      );
    } finally {
      if (mounted) {
        setState(() => _picking = false);
        _initCamera();
      }
    }
  }

  void _notifyPhotoReady() {
    showNotchToast(
      context,
      'Photo ready · Tap Analyze to inspect food label',
      icon: PhosphorIconsRegular.info,
      accent: context.gc.accent,
    );
  }

  Future<void> _analyzePhoto() async {
    if (_analyzing) return;
    final path = _capturedPath;
    if (path == null || !File(path).existsSync()) {
      showNotchToast(
        context,
        'Choose a readable food label photo first.',
        icon: PhosphorIconsFill.warningOctagon,
        accent: context.gc.danger,
      );
      return;
    }
    setState(() => _analyzing = true);
    late final String ownerUid;

    final rootNav = Navigator.of(context, rootNavigator: true);
    final navContext = rootNav.context;

    late final FoodScanResult result;
    try {
      if (FoodRepository.instance.account.isGuest) {
        await FoodAuthService.instance.ensureGuestSession();
      }
      ownerUid = FoodRepository.instance.account.uid;
      _submissionKey ??= FoodScanService.instance.newSubmissionKey();
      result = await FoodScanService.instance.scanImage(File(path), idempotencyKey: _submissionKey);
      if (!mounted || FoodRepository.instance.account.uid != ownerUid) return;
      FoodRepository.instance.addScan(result);
    } catch (err) {
      if (mounted) {
        showNotchToast(
          context,
          err.toString().replaceFirst('Exception: ', ''),
          icon: PhosphorIconsFill.warningOctagon,
          accent: context.gc.danger,
        );
      }
      return;
    } finally {
      if (mounted) setState(() => _analyzing = false);
    }

    if (!mounted) return;
    Navigator.of(context).pop();

    rootNav.push(
      MaterialPageRoute<void>(
        builder: (_) => FoodResultScreen(
          result: result,
          onRetake: () {
            showScannerSheet(navContext);
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final h = MediaQuery.sizeOf(context).height;
    final c = _controller;
    final hasCamera = c != null && c.value.isInitialized;

    return Container(
      constraints: BoxConstraints(maxHeight: h * 0.90),
      padding: sheetPad(context),
      decoration: sheetDecoration(gc),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetHandle(),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t.foodScanLabel,
                      style: AppTheme.f(22, weight: FontWeight.w800, color: gc.text),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Aim at ingredients or nutrition facts',
                      style: AppTheme.f(12.5, weight: FontWeight.w500, color: gc.textSecondary),
                    ),
                    if (_quota?['remaining'] is num && _quota?['limit'] is num) ...[
                      const SizedBox(height: 3),
                      Text(
                        '${_quota!['remaining']} scans remaining of ${_quota!['limit']}',
                        style: AppTheme.f(11.5, weight: FontWeight.w600, color: gc.textTertiary),
                      ),
                    ],
                  ],
                ),
              ),
              if (hasCamera)
                RoundAction(
                  size: 38,
                  label: _torchOn ? 'Turn off torch' : 'Turn on torch',
                  onTap: _toggleTorch,
                  child: Icon(
                    _torchOn ? PhosphorIconsFill.flashlight : PhosphorIconsRegular.flashlight,
                    size: 18,
                    color: _torchOn ? gc.accent : gc.text,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          // Viewfinder Camera Preview
          AspectRatio(
            aspectRatio: 1.15,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(22),
              child: Container(
                color: Colors.black,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (_capturedPath != null)
                      Image.file(File(_capturedPath!), fit: BoxFit.cover)
                    else if (hasCamera)
                      ClipRect(
                        child: FittedBox(
                          fit: BoxFit.cover,
                          child: SizedBox(
                            width: MediaQuery.orientationOf(context) == Orientation.portrait
                                ? c.value.previewSize!.height
                                : c.value.previewSize!.width,
                            height: MediaQuery.orientationOf(context) == Orientation.portrait
                                ? c.value.previewSize!.width
                                : c.value.previewSize!.height,
                            child: CameraPreview(c),
                          ),
                        ),
                      )
                    else if (_initializing)
                      Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircularProgressIndicator(strokeWidth: 2.5, color: gc.accent),
                            const SizedBox(height: 12),
                            Text('Starting camera...', style: AppTheme.f(12.5, color: Colors.white70)),
                          ],
                        ),
                      )
                    else
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(PhosphorIconsRegular.cameraSlash, size: 42, color: Colors.white38),
                              const SizedBox(height: 12),
                              Text(
                                _cameraError ?? 'Camera unavailable on this device.',
                                textAlign: TextAlign.center,
                                style: AppTheme.f(13, color: Colors.white70, height: 1.4),
                              ),
                              const SizedBox(height: 14),
                              Wrap(
                                alignment: WrapAlignment.center,
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  Pressable(
                                    onTap: _pickGallery,
                                    scale: 0.95,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                      decoration: BoxDecoration(
                                        color: gc.accent,
                                        borderRadius: BorderRadius.circular(100),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(
                                            PhosphorIconsRegular.image,
                                            size: 14,
                                            color: Colors.black,
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            'Pick from gallery',
                                            style: AppTheme.f(
                                              12,
                                              weight: FontWeight.w700,
                                              color: Colors.black,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  Pressable(
                                    onTap: _initCamera,
                                    scale: 0.95,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                      decoration: BoxDecoration(
                                        color: Colors.white12,
                                        borderRadius: BorderRadius.circular(100),
                                        border: Border.all(color: Colors.white24),
                                      ),
                                      child: Text(
                                        'Retry camera',
                                        style: AppTheme.f(12, weight: FontWeight.w700, color: Colors.white),
                                      ),
                                    ),
                                  ),
                                  if (_cameraPermissionDenied)
                                    TextButton(
                                      onPressed: _openCameraSettings,
                                      child: Text(
                                        'Open app settings',
                                        style: AppTheme.f(12, weight: FontWeight.w700, color: gc.accent),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),

                    // Reticle Corner Marks (visible only when viewfinder is live)
                    if (_capturedPath == null)
                      IgnorePointer(
                        child: Center(
                          child: Container(
                            width: 240,
                            height: 160,
                            decoration: BoxDecoration(
                              border: Border.all(color: gc.accent.withValues(alpha: 0.85), width: 2),
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                        ),
                      ),

                    // Retake pill if a photo was captured/selected
                    if (_capturedPath != null)
                      Positioned(
                        top: 12,
                        right: 12,
                        child: GestureDetector(
                          onTap: _analyzing
                              ? null
                              : () {
                                  setState(() {
                                    _capturedPath = null;
                                    _submissionKey = null;
                                  });
                                  _initCamera();
                                },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.75),
                              borderRadius: BorderRadius.circular(100),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  PhosphorIconsRegular.arrowCounterClockwise,
                                  size: 13,
                                  color: Colors.white,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  'Retake',
                                  style: AppTheme.f(11.5, weight: FontWeight.w700, color: Colors.white),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          // Bottom Shutter & Gallery Controls
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              if (_capturedPath != null) ...[
                // Retake / Reset Button
                Semantics(
                  button: true,
                  label: 'Retake or choose another photo',
                  child: Pressable(
                    onTap: _analyzing
                        ? null
                        : () => setState(() {
                            _capturedPath = null;
                            _submissionKey = null;
                          }),
                    scale: 0.92,
                    child: Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: gc.bgRaised,
                        shape: BoxShape.circle,
                        border: Border.all(color: gc.text.withValues(alpha: 0.1)),
                      ),
                      child: Icon(PhosphorIconsRegular.arrowCounterClockwise, size: 20, color: gc.text),
                    ),
                  ),
                ),

                // Analyze Action Button
                Semantics(
                  button: true,
                  label: 'Analyze selected photo',
                  child: Pressable(
                    onTap: _analyzing ? null : _analyzePhoto,
                    scale: 0.93,
                    child: Container(
                      height: 48,
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      decoration: BoxDecoration(color: gc.accent, borderRadius: BorderRadius.circular(100)),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_analyzing)
                            const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                            )
                          else
                            const Icon(PhosphorIconsBold.scan, size: 18, color: Colors.black),
                          const SizedBox(width: 8),
                          Text(
                            _analyzing ? 'Analyzing label...' : 'Analyze label',
                            style: AppTheme.f(13.5, weight: FontWeight.w800, color: Colors.black),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ] else ...[
                // Gallery Button
                Semantics(
                  button: true,
                  label: 'Choose photo from gallery',
                  child: Pressable(
                    onTap: _pickGallery,
                    scale: 0.92,
                    child: Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: gc.bgRaised,
                        shape: BoxShape.circle,
                        border: Border.all(color: gc.text.withValues(alpha: 0.1)),
                      ),
                      child: Icon(PhosphorIconsRegular.image, size: 22, color: gc.text),
                    ),
                  ),
                ),

                // Capture Shutter Button
                Semantics(
                  button: true,
                  label: 'Capture photo',
                  child: Pressable(
                    onTap: () {
                      if (_capturing) return;
                      if (hasCamera) {
                        _takePhoto();
                      } else if (_capturedPath != null) {
                        _analyzePhoto();
                      } else {
                        showNotchToast(
                          context,
                          'Choose photo from gallery or tap Pick from gallery above.',
                          icon: PhosphorIconsRegular.image,
                          accent: gc.accent,
                        );
                        _pickGallery();
                      }
                    },
                    scale: 0.93,
                    child: Container(
                      width: 72,
                      height: 72,
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: gc.accent, width: 3.5),
                      ),
                      child: Container(
                        decoration: BoxDecoration(
                          color: _capturing ? gc.accent.withValues(alpha: 0.5) : gc.accent,
                          shape: BoxShape.circle,
                        ),
                        child: _capturing
                            ? const Center(
                                child: SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ),
                  ),
                ),
              ],

              // Close / Back Button
              Semantics(
                button: true,
                label: 'Close scanner',
                child: Pressable(
                  onTap: () => Navigator.of(context).pop(),
                  scale: 0.92,
                  child: Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: gc.bgRaised,
                      shape: BoxShape.circle,
                      border: Border.all(color: gc.text.withValues(alpha: 0.1)),
                    ),
                    child: Icon(PhosphorIconsRegular.x, size: 20, color: gc.text),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
        ],
      ),
    );
  }
}
