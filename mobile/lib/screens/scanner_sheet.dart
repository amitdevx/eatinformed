import '../l10n/l10n.dart';
import 'dart:async';
import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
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
  bool _torchBusy = false;
  bool _cameraPermissionDenied = false;
  String? _capturedPath;
  String? _submissionKey;
  Map<String, dynamic>? _quota;
  bool _quotaLoading = false;
  bool _quotaUnavailable = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_recoverLostImage());
    _initCamera();
    _loadQuota();
  }

  Future<void> _recoverLostImage() async {
    try {
      final response = await ImagePicker().retrieveLostData();
      if (!mounted || response.isEmpty || _capturedPath != null) return;
      final file = response.file;
      if (file != null) {
        setState(() {
          _capturedPath = file.path;
          _submissionKey = null;
        });
        await _disposeCamera();
        if (mounted) _notifyPhotoReady();
      }
    } catch (_) {
      // Platforms or test fakes without lost-data support safely skip recovery.
    }
  }

  bool get _quotaExhausted =>
      _quota?['remaining'] is num && (_quota!['remaining'] as num) <= 0;

  Future<void> _loadQuota() async {
    if (mounted) {
      setState(() {
        _quotaLoading = true;
        _quotaUnavailable = false;
      });
    }
    try {
      final quota = await FoodScanService.instance.loadQuota();
      if (mounted) {
        setState(() {
          _quota = quota;
          _quotaLoading = false;
          _quotaUnavailable = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _quotaLoading = false;
          _quotaUnavailable = true;
        });
      }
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
    if (c == null || !c.value.isInitialized || _torchBusy) return;
    final generation = _cameraGeneration;
    _torchBusy = true;
    HapticFeedback.selectionClick();
    try {
      final next = !_torchOn;
      await c.setFlashMode(next ? FlashMode.torch : FlashMode.off);
      if (mounted && generation == _cameraGeneration && identical(_controller, c)) {
        setState(() => _torchOn = next);
      }
    } catch (_) {
      if (mounted && generation == _cameraGeneration && identical(_controller, c)) {
        showNotchToast(
          context,
          'Torch not supported on this device',
          icon: PhosphorIconsRegular.info,
          accent: context.gc.accent,
        );
      }
    } finally {
      _torchBusy = false;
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
    if (path == null) {
      showNotchToast(
        context,
        'Choose a readable food label photo first.',
        icon: PhosphorIconsFill.warningOctagon,
        accent: context.gc.danger,
      );
      return;
    }
    final fileExists = await File(path).exists();
    if (!mounted) return;
    if (!fileExists) {
      showNotchToast(
        context,
        'Choose a readable food label photo first.',
        icon: PhosphorIconsFill.warningOctagon,
        accent: context.gc.danger,
      );
      return;
    }
    if (_quotaExhausted) {
      showNotchToast(
        context,
        'Scan allowance reached. Wait until the reset time shown above.',
        icon: PhosphorIconsRegular.clock,
        accent: context.gc.warn,
      );
      return;
    }
    setState(() => _analyzing = true);
    late final String ownerUid;

    final rootNav = Navigator.of(context, rootNavigator: true);
    final navContext = rootNav.context;

    late final FoodScanResult result;
    try {
      if (FoodRepository.instance.account.state == AccountState.signedOut) {
        throw Exception(t.foodSignInRequiredScan);
      }
      if (FoodRepository.instance.account.isGuest) {
        await FoodAuthService.instance.createGuestSession();
      }
      if (!mounted) return;
      ownerUid = FoodRepository.instance.account.uid;
      // The server stores terminal failures for a key, so each explicit retry
      // needs a fresh key while this selected photo remains the same.
      _submissionKey ??= FoodScanService.instance.newSubmissionKey();
      result = await FoodScanService.instance.scanImage(File(path), idempotencyKey: _submissionKey);
      if (FoodRepository.instance.account.uid != ownerUid) return;
      FoodRepository.instance.addScan(result);
    } catch (err) {
      if (err is FoodScanFailure && err.terminal) _submissionKey = null;
      if (mounted) {
        unawaited(_loadQuota());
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
    unawaited(_loadQuota());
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

  void _retakePhoto() {
    if (_analyzing) return;
    setState(() {
      _capturedPath = null;
      _submissionKey = null;
    });
    _initCamera();
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final h = MediaQuery.sizeOf(context).height;
    final c = _controller;
    final hasCamera = c != null && c.value.isInitialized;
    final previewSize = hasCamera ? c.value.previewSize : null;
    final previewOrientation = hasCamera
        ? (c.value.previewPauseOrientation ?? c.value.lockedCaptureOrientation ?? c.value.deviceOrientation)
        : DeviceOrientation.portraitUp;
    final previewIsLandscape =
        previewOrientation == DeviceOrientation.landscapeLeft ||
        previewOrientation == DeviceOrientation.landscapeRight;

    final intlLocale = Localizations.localeOf(context).toLanguageTag();
    final previewMaxHeight = (h * 0.90 - 220).clamp(130.0, 420.0);
    final previewAspect = h < 600
        ? 1.5
        : h < 760
        ? 1.15
        : 0.9;

    // Prevent dismissal while analyzing (EI-033): if user dismisses sheet during
    // analysis, avoid cutting short active inspection.
    return PopScope(
      canPop: !_analyzing,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_analyzing) {
          showNotchToast(
            context,
            'Analysis in progress. Please wait.',
            icon: PhosphorIconsRegular.info,
            accent: context.gc.info,
          );
        }
      },
      child: Container(
        constraints: BoxConstraints(maxHeight: h * 0.90),
        padding: sheetPad(context),
        decoration: sheetDecoration(gc),
        child: SingleChildScrollView(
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
                          t.foodScanSubtitle,
                          style: AppTheme.f(12.5, weight: FontWeight.w500, color: gc.textSecondary),
                        ),
                        if (_quota?['remaining'] is num && _quota?['limit'] is num) ...[
                          const SizedBox(height: 3),
                          Text(
                            '${_quota!['remaining']} scans remaining of ${_quota!['limit']}',
                            style: AppTheme.f(11.5, weight: FontWeight.w600, color: gc.textTertiary),
                          ),
                          if (_quotaExhausted && _quota?['nextAvailableAt'] is num)
                            Text(
                              'Next scan available at ${DateFormat.jm(intlLocale).format(DateTime.fromMillisecondsSinceEpoch((_quota!['nextAvailableAt'] as num).toInt()).toLocal())}',
                              style: AppTheme.f(11.5, color: gc.warn),
                            )
                          else if (_quotaExhausted && _quota?['retryAfterSeconds'] is num)
                            Text(
                              'Next scan available in ${((_quota!['retryAfterSeconds'] as num) / 60).ceil()} min',
                              style: AppTheme.f(11.5, color: gc.warn),
                            ),
                        ] else if (_quotaLoading) ...[
                          const SizedBox(height: 3),
                          Text(
                            t.foodCheckingAllowance,
                            style: AppTheme.f(11.5, color: gc.textTertiary),
                          ),
                        ],
                        if (_quotaUnavailable)
                          TextButton(
                            onPressed: _loadQuota,
                            style: TextButton.styleFrom(
                              padding: EdgeInsets.zero,
                              minimumSize: const Size(0, 28),
                            ),
                            child: Text(
                              t.foodAllowanceUnavailableRetry,
                              style: AppTheme.f(11.5, color: gc.warn),
                            ),
                          ),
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
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: previewMaxHeight),
                child: AspectRatio(
                  aspectRatio: previewAspect,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(22),
                    child: Container(
                      color: Colors.black,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (_capturedPath != null)
                            InteractiveViewer(
                              minScale: 1.0,
                              maxScale: 4.0,
                              child: Image.file(File(_capturedPath!), fit: BoxFit.contain),
                            )
                          else if (hasCamera && previewSize != null)
                          ClipRect(
                            child: FittedBox(
                              fit: BoxFit.cover,
                              child: SizedBox(
                                width: previewIsLandscape ? previewSize.width : previewSize.height,
                                height: previewIsLandscape ? previewSize.height : previewSize.width,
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
                                Text(t.foodStartingCamera, style: AppTheme.f(12.5, color: Colors.white70)),
                              ],
                            ),
                          )
                        else
                          Center(
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(PhosphorIconsRegular.cameraSlash, size: 36, color: Colors.white38),
                                  const SizedBox(height: 10),
                                  Text(
                                    _cameraError ?? t.foodCameraUnavailable,
                                    textAlign: TextAlign.center,
                                    style: AppTheme.f(13, color: Colors.white70, height: 1.4),
                                  ),
                                  const SizedBox(height: 12),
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
                                              Flexible(
                                                child: Text(
                                                  t.foodPickFromGallery,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: AppTheme.f(
                                                    12,
                                                    weight: FontWeight.w700,
                                                    color: Colors.black,
                                                  ),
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
                                            t.foodRetryCamera,
                                            style: AppTheme.f(
                                              12,
                                              weight: FontWeight.w700,
                                              color: Colors.white,
                                            ),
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
                              child: FractionallySizedBox(
                                widthFactor: 0.72,
                                heightFactor: 0.62,
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(maxWidth: 240, maxHeight: 160),
                                  child: Container(
                                    decoration: BoxDecoration(
                                      border: Border.all(color: gc.accent.withValues(alpha: 0.85), width: 2),
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                  ),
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
                              onTap: _analyzing ? null : _retakePhoto,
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
                                      t.foodRetake,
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
              ),
              const SizedBox(height: 16),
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
                        onTap: _analyzing ? null : _retakePhoto,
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
                    Flexible(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Semantics(
                          button: true,
                          enabled: !_analyzing && !_quotaExhausted,
                          label: 'Analyze selected photo',
                          child: Pressable(
                            onTap: _analyzing || _quotaExhausted ? null : _analyzePhoto,
                            scale: 0.93,
                            child: Opacity(
                              opacity: _quotaExhausted && !_analyzing ? 0.45 : 1.0,
                              child: Container(
                                height: 48,
                                padding: const EdgeInsets.symmetric(horizontal: 18),
                                decoration: BoxDecoration(
                                  color: gc.accent,
                                  borderRadius: BorderRadius.circular(100),
                                ),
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
                                    Flexible(
                                      child: Text(
                                        _analyzing
                                            ? t.foodAnalyzingLabel
                                            : _quotaExhausted
                                            ? t.foodAllowanceReached
                                            : t.foodAnalyzeLabel,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTheme.f(13.5, weight: FontWeight.w800, color: Colors.black),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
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
                          } else {
                            showNotchToast(
                              context,
                              'Camera unavailable. Use the gallery button or Retry camera.',
                              icon: PhosphorIconsRegular.cameraSlash,
                              accent: gc.accent,
                            );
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
        ),
      ),
    );
  }
}
