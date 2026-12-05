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
  String? _inlineError;
  Map<String, dynamic>? _quota;
  bool _quotaLoading = false;
  bool _quotaUnavailable = false;
  int _quotaRequestEpoch = 0;
  Timer? _quotaResetTimer;

  bool get _canDismiss => !_analyzing;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_recoverLostImage());
    _initCamera();
    _loadQuota();
  }

  void _applyQuota(Map<String, dynamic> quota) {
    _quotaResetTimer?.cancel();
    _quotaResetTimer = null;
    _quota = quota;
    final remaining = quota['remaining'];
    final nextAt = quota['nextAvailableAt'];
    if (remaining is num && remaining <= 0 && nextAt is num) {
      final resetAt = DateTime.fromMillisecondsSinceEpoch(nextAt.toInt());
      final delay = resetAt.difference(DateTime.now()) + const Duration(seconds: 1);
      if (delay <= Duration.zero) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_loadQuota());
        });
      } else {
        _quotaResetTimer = Timer(delay, () {
          if (mounted) unawaited(_loadQuota());
        });
      }
    }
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
    final epoch = ++_quotaRequestEpoch;
    final ownerUid = FoodRepository.instance.account.uid;
    final ownerGen = FoodRepository.instance.accountGeneration;
    if (mounted) {
      setState(() {
        _quotaLoading = true;
        _quotaUnavailable = false;
      });
    }
    try {
      final quota = await FoodScanService.instance.loadQuota();
      if (mounted &&
          epoch == _quotaRequestEpoch &&
          FoodRepository.instance.account.uid == ownerUid &&
          FoodRepository.instance.accountGeneration == ownerGen) {
        setState(() {
          _applyQuota(quota);
          _quotaLoading = false;
          _quotaUnavailable = false;
        });
      }
    } catch (_) {
      if (mounted &&
          epoch == _quotaRequestEpoch &&
          FoodRepository.instance.account.uid == ownerUid &&
          FoodRepository.instance.accountGeneration == ownerGen) {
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
      unawaited(_loadQuota());
      if (_controller == null || !_controller!.value.isInitialized) {
        _initCamera();
      }
    }
  }

  @override
  void dispose() {
    _quotaResetTimer?.cancel();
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
                  ? t.foodCameraDeniedGallery
                  : t.foodCameraUnavailable)
            : t.foodCameraStartFailed;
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
          t.foodTorchUnavailable,
          icon: PhosphorIconsRegular.info,
          accent: context.gc.primaryAction,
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
        _inlineError = null;
      });
      await _disposeCamera();
      if (!mounted) return;
      _notifyPhotoReady();
    } catch (_) {
      if (mounted) {
        setState(() => _inlineError = t.foodCaptureFailedTryGallery);
      }
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }

  Future<void> _pickGallery() async {
    if (_picking || _capturing || _analyzing) return;
    setState(() {
      _picking = true;
      _inlineError = null;
    });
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
        _inlineError = null;
      });
      _notifyPhotoReady();
    } catch (_) {
      if (!mounted) return;
      setState(() => _inlineError = t.foodGalleryPickFailed);
    } finally {
      if (mounted) {
        setState(() => _picking = false);
        _initCamera();
      }
    }
  }

  void _notifyPhotoReady() {
    // UI-027: Keep capture-ready status inline inside the active scanner sheet
    // instead of firing a redundant notch toast over the receded background.
  }

  void _showAnalysisInProgressToast() {
    showNotchToast(
      context,
      t.foodAnalysisInProgress,
      icon: PhosphorIconsRegular.info,
      accent: context.gc.info,
    );
  }

  Future<void> _analyzePhoto() async {
    if (_analyzing) return;
    final path = _capturedPath;
    if (path == null) {
      setState(() => _inlineError = t.foodChooseReadablePhoto);
      return;
    }
    if (_quotaExhausted) {
      setState(() => _inlineError = t.foodQuotaWaitToast);
      return;
    }
    // Set analyzing gate synchronously before the first await to prevent double-tap/retake races (RE-015).
    setState(() {
      _analyzing = true;
      _inlineError = null;
    });
    final ownerUid = FoodRepository.instance.account.uid;
    final ownerGeneration = FoodRepository.instance.accountGeneration;

    final rootNav = Navigator.of(context, rootNavigator: true);
    final navContext = rootNav.context;

    FoodScanSubmission? submission;
    try {
      final fileExists = await File(path).exists();
      if (!mounted || _capturedPath != path) return;
      if (!fileExists) {
        setState(() => _inlineError = t.foodChooseReadablePhoto);
        return;
      }
      if (FoodRepository.instance.account.state == AccountState.signedOut) {
        throw Exception(t.foodSignInRequiredScan);
      }
      if (FoodRepository.instance.account.isGuest) {
        await FoodAuthService.instance.createGuestSession();
      }
      if (!mounted || _capturedPath != path) return;
      // The server stores terminal failures for a key, so each explicit retry
      // needs a fresh key while this selected photo remains the same.
      _submissionKey ??= FoodScanService.instance.newSubmissionKey();
      final effectiveUid = FoodRepository.instance.account.uid;
      final effectiveGen = FoodRepository.instance.accountGeneration;
      submission = await FoodScanService.instance.submitScan(File(path), idempotencyKey: _submissionKey);
      if (FoodRepository.instance.account.uid != effectiveUid ||
          FoodRepository.instance.accountGeneration != effectiveGen) {
        return;
      }
      FoodRepository.instance.commitCompletedScan(
        submission.result,
        expectedUid: submission.ownerUid,
        expectedGeneration: submission.accountGeneration,
        totalScans: submission.totalScans,
        lifetimeScans: submission.lifetimeScans,
        serverMilestones: submission.serverMilestones,
      );
      if (submission.quota != null && mounted) {
        setState(() => _applyQuota(submission!.quota!));
      } else if (mounted) {
        unawaited(_loadQuota());
      }
    } catch (err) {
      if (err is FoodScanFailure && err.terminal) _submissionKey = null;
      if (mounted &&
          FoodRepository.instance.account.uid == ownerUid &&
          FoodRepository.instance.accountGeneration == ownerGeneration) {
        unawaited(_loadQuota());
        final msg = err is FoodScanFailure ? err.displayMessage : err.toString().replaceFirst('Exception: ', '');
        setState(() => _inlineError = msg);
      }
      return;
    } finally {
      if (mounted) setState(() => _analyzing = false);
    }

    if (!mounted) return;
    final resolvedResult = submission.result;
    Navigator.of(context).pop();

    rootNav.push(
      MaterialPageRoute<void>(
        builder: (_) => FoodResultScreen(
          result: resolvedResult,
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
      _inlineError = null;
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

    return PopScope(
      canPop: _canDismiss,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_analyzing) _showAnalysisInProgressToast();
      },
      child: Container(
        constraints: BoxConstraints(maxHeight: h * 0.90),
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        decoration: sheetDecoration(gc),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SheetHandle(),
                const SizedBox(height: 12),
                Flexible(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final boundedMax = constraints.hasBoundedHeight
                          ? (constraints.maxHeight - 108).clamp(110.0, previewMaxHeight)
                          : previewMaxHeight;
                      return SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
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
                                          t.foodQuotaRemaining(
                                            (_quota!['remaining'] as num).toInt(),
                                            (_quota!['limit'] as num).toInt(),
                                          ),
                                          style: AppTheme.f(12, weight: FontWeight.w600, color: gc.textSecondary),
                                        ),
                                        if (_quotaExhausted && _quota?['nextAvailableAt'] is num)
                                          Text(
                                            t.foodQuotaNextAt(
                                              DateFormat.jm(intlLocale).format(
                                                DateTime.fromMillisecondsSinceEpoch(
                                                  (_quota!['nextAvailableAt'] as num).toInt(),
                                                ).toLocal(),
                                              ),
                                            ),
                                            style: AppTheme.f(12, weight: FontWeight.w600, color: gc.warn),
                                          )
                                        else if (_quotaExhausted && _quota?['retryAfterSeconds'] is num)
                                          Text(
                                            t.foodQuotaNextInMin(((_quota!['retryAfterSeconds'] as num) / 60).ceil()),
                                            style: AppTheme.f(12, weight: FontWeight.w600, color: gc.warn),
                                          ),
                                      ] else if (_quotaLoading) ...[
                                        const SizedBox(height: 3),
                                        Text(
                                          t.foodCheckingAllowance,
                                          style: AppTheme.f(12, color: gc.textSecondary),
                                        ),
                                      ],
                                      if (_quotaUnavailable)
                                        TextButton(
                                          onPressed: _loadQuota,
                                          style: TextButton.styleFrom(
                                            padding: EdgeInsets.zero,
                                            minimumSize: const Size(0, 32),
                                          ),
                                          child: Text(
                                            t.foodAllowanceUnavailableRetry,
                                            style: AppTheme.f(12, weight: FontWeight.w600, color: gc.warn),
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
                                      color: _torchOn ? gc.primaryAction : gc.text,
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            ConstrainedBox(
                              constraints: BoxConstraints(maxHeight: boundedMax),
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
                                            child: Image.file(
                                              File(_capturedPath!),
                                              fit: BoxFit.contain,
                                              cacheWidth: 1080,
                                            ),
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
                                                CircularProgressIndicator(strokeWidth: 2.5, color: gc.primaryAction),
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
                                                            color: gc.primaryAction,
                                                            borderRadius: BorderRadius.circular(100),
                                                          ),
                                                          child: Row(
                                                            mainAxisSize: MainAxisSize.min,
                                                            children: [
                                                              Icon(
                                                                PhosphorIconsRegular.image,
                                                                size: 14,
                                                                color: gc.onPrimaryAction,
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
                                                                    color: gc.onPrimaryAction,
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
                                                            style: AppTheme.f(12, weight: FontWeight.w700, color: gc.primaryAction),
                                                          ),
                                                        ),
                                                    ],
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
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
                                                      border: Border.all(
                                                        color: gc.primaryAction.withValues(alpha: 0.85),
                                                        width: 2,
                                                      ),
                                                      borderRadius: BorderRadius.circular(16),
                                                    ),
                                                  ),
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
                            if (_inlineError != null || (_capturedPath != null && !_analyzing)) ...[
                              const SizedBox(height: 10),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                decoration: BoxDecoration(
                                  color: _inlineError != null
                                      ? gc.danger.withValues(alpha: 0.14)
                                      : gc.primaryActionSoft,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: _inlineError != null
                                        ? gc.danger.withValues(alpha: 0.45)
                                        : gc.primaryAction.withValues(alpha: 0.35),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      _inlineError != null
                                          ? PhosphorIconsFill.warningOctagon
                                          : PhosphorIconsRegular.checkCircle,
                                      size: 16,
                                      color: _inlineError != null ? gc.danger : gc.primaryAction,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        _inlineError ?? t.foodPhotoReadyToast,
                                        style: AppTheme.body(
                                          12.5,
                                          weight: FontWeight.w600,
                                          color: gc.text,
                                          height: 1.35,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: AppSpacing.minTarget,
                      height: AppSpacing.minTarget,
                      child: _capturedPath != null
                          ? Semantics(
                              button: true,
                              label: t.foodRetakeSemantics,
                              child: Pressable(
                                onTap: _analyzing ? null : _retakePhoto,
                                scale: 0.92,
                                child: Container(
                                  width: AppSpacing.minTarget,
                                  height: AppSpacing.minTarget,
                                  decoration: BoxDecoration(
                                    color: gc.bgRaised,
                                    shape: BoxShape.circle,
                                    border: Border.all(color: gc.border),
                                  ),
                                  child: Icon(PhosphorIconsRegular.arrowCounterClockwise, size: 20, color: gc.text),
                                ),
                              ),
                            )
                          : Semantics(
                              button: true,
                              label: t.foodGallerySemantics,
                              child: Pressable(
                                onTap: _pickGallery,
                                scale: 0.92,
                                child: Container(
                                  width: AppSpacing.minTarget,
                                  height: AppSpacing.minTarget,
                                  decoration: BoxDecoration(
                                    color: gc.bgRaised,
                                    shape: BoxShape.circle,
                                    border: Border.all(color: gc.border),
                                  ),
                                  child: Icon(PhosphorIconsRegular.image, size: 22, color: gc.text),
                                ),
                              ),
                            ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Center(
                        child: _capturedPath != null
                            ? Semantics(
                                button: true,
                                enabled: !_analyzing && !_quotaExhausted,
                                label: t.foodAnalyzeSemantics,
                                child: Pressable(
                                  onTap: _analyzing || _quotaExhausted ? null : _analyzePhoto,
                                  scale: 0.93,
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(minHeight: AppSpacing.minTarget),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                                      decoration: BoxDecoration(
                                        color: _quotaExhausted && !_analyzing ? gc.bgRaised2 : gc.primaryAction,
                                        borderRadius: BorderRadius.circular(100),
                                        border: _quotaExhausted && !_analyzing
                                            ? Border.all(color: gc.border)
                                            : null,
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        children: [
                                          if (_analyzing)
                                            SizedBox(
                                              width: 16,
                                              height: 16,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: gc.onPrimaryAction,
                                              ),
                                            )
                                          else
                                            Icon(
                                              PhosphorIconsBold.scan,
                                              size: 18,
                                              color: _quotaExhausted ? gc.textSecondary : gc.onPrimaryAction,
                                            ),
                                          const SizedBox(width: 8),
                                          Flexible(
                                            child: Text(
                                              _analyzing
                                                  ? t.foodAnalyzingLabel
                                                  : _quotaExhausted
                                                  ? t.foodAllowanceReached
                                                  : t.foodAnalyzeLabel,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              textAlign: TextAlign.center,
                                              style: AppTheme.f(
                                                13.5,
                                                weight: FontWeight.w800,
                                                color: _quotaExhausted && !_analyzing
                                                    ? gc.textSecondary
                                                    : gc.onPrimaryAction,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              )
                            : Semantics(
                                button: true,
                                label: t.foodCaptureSemantics,
                                child: Pressable(
                                  onTap: () {
                                    if (_capturing) return;
                                    if (hasCamera) {
                                      _takePhoto();
                                    } else {
                                      setState(() => _inlineError = t.foodCameraUnavailable);
                                    }
                                  },
                                  scale: 0.93,
                                  child: Container(
                                    width: 72,
                                    height: 72,
                                    padding: const EdgeInsets.all(4),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      border: Border.all(color: gc.primaryAction, width: 3.5),
                                    ),
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: _capturing ? gc.primaryAction.withValues(alpha: 0.5) : gc.primaryAction,
                                        shape: BoxShape.circle,
                                      ),
                                      child: _capturing
                                          ? Center(
                                              child: SizedBox(
                                                width: 22,
                                                height: 22,
                                                child: CircularProgressIndicator(
                                                  strokeWidth: 2,
                                                  color: gc.onPrimaryAction,
                                                ),
                                              ),
                                            )
                                          : const SizedBox.shrink(),
                                    ),
                                  ),
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: AppSpacing.minTarget,
                      height: AppSpacing.minTarget,
                      child: Semantics(
                        button: true,
                        enabled: _canDismiss,
                        label: t.foodCloseScannerSemantics,
                        child: Pressable(
                          onTap: _canDismiss
                              ? () => Navigator.of(context).maybePop()
                              : _showAnalysisInProgressToast,
                          scale: 0.92,
                          child: Opacity(
                            opacity: _canDismiss ? 1.0 : 0.45,
                            child: Container(
                              width: AppSpacing.minTarget,
                              height: AppSpacing.minTarget,
                              decoration: BoxDecoration(
                                color: gc.bgRaised,
                                shape: BoxShape.circle,
                                border: Border.all(color: gc.border),
                              ),
                              child: Icon(PhosphorIconsRegular.x, size: 20, color: gc.text),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
