import 'dart:async';
import 'dart:io';
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:eatinformed/models/food_contracts.dart';
import 'package:eatinformed/screens/scanner_sheet.dart';
import 'package:eatinformed/services/food_auth_service.dart';
import 'package:eatinformed/services/food_scan_service.dart';
import 'package:eatinformed/theme/app_colors.dart';
import 'package:eatinformed/theme/app_theme.dart';

class PermissionCamera extends CameraPlatform {
  final initialized = StreamController<CameraInitializedEvent>.broadcast();
  final errors = StreamController<CameraErrorEvent>.broadcast();
  int created = 0;
  int disposed = 0;
  @override
  Future<List<CameraDescription>> availableCameras() async => [
    const CameraDescription(
      name: 'test-back',
      lensDirection: CameraLensDirection.back,
      sensorOrientation: 90,
    ),
  ];
  @override
  Future<int> createCamera(
    CameraDescription description,
    ResolutionPreset? preset, {
    bool enableAudio = false,
  }) async => ++created;
  @override
  Future<void> initializeCamera(
    int id, {
    ImageFormatGroup imageFormatGroup = ImageFormatGroup.unknown,
  }) async {}
  @override
  Stream<CameraInitializedEvent> onCameraInitialized(int id) => initialized.stream;
  @override
  Stream<CameraErrorEvent> onCameraError(int id) => errors.stream;
  @override
  Stream<DeviceOrientationChangedEvent> onDeviceOrientationChanged() => const Stream.empty();
  @override
  Future<void> dispose(int id) async {
    disposed++;
  }

  @override
  Widget buildPreview(int id) => const SizedBox(key: Key('live-camera'));
}

class PickerProbe extends ImagePickerPlatform {
  int calls = 0;

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async {
    calls++;
    return null;
  }
}

class LostDataPicker extends ImagePickerPlatform {
  LostDataPicker(this.lostPath);
  final String lostPath;

  @override
  Future<LostDataResponse> getLostData() async => LostDataResponse(file: XFile(lostPath));
}

class _UnavailableCamera extends CameraPlatform {
  @override
  Future<List<CameraDescription>> availableCameras() async => const [];
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({
      'auth_session':
          '{"v":1,"token":"tok","expiresAt":${DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch},"uid":"scanner-quota","isGuest":true}',
    });
  });

  testWidgets('unavailable shutter does not launch the gallery picker', (tester) async {
    final previousCamera = CameraPlatform.instance;
    final previousPicker = ImagePickerPlatform.instance;
    final camera = PermissionCamera();
    final picker = PickerProbe();
    CameraPlatform.instance = camera;
    ImagePickerPlatform.instance = picker;
    addTearDown(() async {
      CameraPlatform.instance = previousCamera;
      ImagePickerPlatform.instance = previousPicker;
      await camera.initialized.close();
      await camera.errors.close();
    });
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(theme: AppTheme.light, home: const Scaffold(body: ScannerSheet())));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Capture photo'));
    await tester.pump();
    expect(picker.calls, 0);
    camera.initialized.add(
      const CameraInitializedEvent(1, 1920, 1080, ExposureMode.auto, true, FocusMode.auto, true),
    );
    await tester.pump();
    camera.errors.add(const CameraErrorEvent(1, 'test teardown'));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('permission pause and resume keeps one pending camera and displays preview', (tester) async {
    final previous = CameraPlatform.instance;
    final camera = PermissionCamera();
    CameraPlatform.instance = camera;
    addTearDown(() async {
      CameraPlatform.instance = previous;
      await camera.initialized.close();
      await camera.errors.close();
    });
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(body: ScannerSheet()),
      ),
    );
    await tester.pump();
    expect(camera.created, 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(camera.created, 1);
    camera.initialized.add(
      const CameraInitializedEvent(1, 1920, 1080, ExposureMode.auto, true, FocusMode.auto, true),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('live-camera')), findsOneWidget);
    expect(find.text('Camera unavailable on this device.'), findsNothing);
    // This plugin version retains a .first error listener after disposal.
    camera.errors.add(const CameraErrorEvent(1, 'test teardown'));
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(camera.disposed, 1);
  });

  testWidgets('scanner fits 320x568 and landscape without overflow, recovers lost data, and blocks exhausted quota', (tester) async {
    await FoodRepository.instance.setAccount(const FoodAccount(uid: 'scanner-quota', isGuest: true));
    FoodScanService.instance.testQuotaHandler = () async => {
      'status': 'success',
      'quota': {'remaining': 0, 'limit': 4, 'retryAfterSeconds': 180},
    };

    final tempDir = Directory.systemTemp.createTempSync('eatinformed-scanner-test-');
    final lostFile = File('${tempDir.path}/lost.jpg')
      ..writeAsBytesSync(img.encodeJpg(img.Image(width: 12, height: 12)));

    final previousCamera = CameraPlatform.instance;
    final previousPicker = ImagePickerPlatform.instance;
    CameraPlatform.instance = _UnavailableCamera();
    ImagePickerPlatform.instance = LostDataPicker(lostFile.path);
    addTearDown(() async {
      FoodScanService.instance.testQuotaHandler = null;
      FoodAuthService.instance.testHandler = null;
      CameraPlatform.instance = previousCamera;
      ImagePickerPlatform.instance = previousPicker;
      await FoodRepository.instance.reset();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    for (final size in [const Size(320, 568), const Size(800, 360)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(MaterialApp(theme: AppTheme.light, home: const Scaffold(body: ScannerSheet())));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull);
      expect(find.text('0 scans remaining of 4'), findsOneWidget);
      expect(find.text('Next scan available in 3 min'), findsOneWidget);
      expect(find.text('Allowance reached'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    }
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('RE-012/RE-013/RE-015/RE-020: sticky green Analyze footer stays reachable, blocks double tap & close while analyzing', (tester) async {
    FlutterSecureStorage.setMockInitialValues({
      'auth_session':
          '{"v":1,"token":"tok-active","expiresAt":${DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch},"uid":"scanner-active","isGuest":true}',
    });
    FoodAuthService.instance.testHandler = (_, {guestToken}) async => {
      'status': 'success',
      'token': 'tok-active',
      'expiresAt': DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch,
      'user': {'uid': 'scanner-active', 'isAnonymous': true},
    };
    await FoodRepository.instance.setAccount(const FoodAccount(uid: 'scanner-active', isGuest: true));
    FoodScanService.instance.testQuotaHandler = () async => {
      'status': 'success',
      'quota': {'remaining': 3, 'limit': 4, 'nextAvailableAt': null},
    };
    final tempDir = Directory.systemTemp.createTempSync('eatinformed-scanner-re012-');
    final lostFile = File('${tempDir.path}/label.jpg')
      ..writeAsBytesSync(img.encodeJpg(img.Image(width: 24, height: 24)));
    final previousCamera = CameraPlatform.instance;
    final previousPicker = ImagePickerPlatform.instance;
    CameraPlatform.instance = _UnavailableCamera();
    ImagePickerPlatform.instance = LostDataPicker(lostFile.path);
    var scanCalls = 0;
    final scanStarted = Completer<void>();
    final pendingScan = Completer<Map<String, dynamic>>();
    FoodScanService.instance.testHandler = (_, _) {
      scanCalls++;
      if (!scanStarted.isCompleted) scanStarted.complete();
      return pendingScan.future;
    };
    addTearDown(() async {
      FoodScanService.instance.testQuotaHandler = null;
      FoodScanService.instance.testHandler = null;
      CameraPlatform.instance = previousCamera;
      ImagePickerPlatform.instance = previousPicker;
      await FoodRepository.instance.reset();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: MediaQuery(
          data: const MediaQueryData(size: Size(320, 568), textScaler: TextScaler.linear(2.0)),
          child: const Scaffold(body: ScannerSheet()),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final analyzeFinder = find.text('Analyze label');
    final closeFinder = find.bySemanticsLabel('Close scanner');
    expect(analyzeFinder, findsOneWidget);
    expect(closeFinder, findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Analyze selected photo')), findsOneWidget);
    expect(tester.getRect(analyzeFinder).bottom, lessThanOrEqualTo(568));
    expect(AppColors.dark.primaryAction, const Color(0xFF22C55E));

    // Rapid double tap sets _analyzing synchronously before awaits and dispatches only 1 scan request.
    await tester.tap(analyzeFinder);
    await tester.tap(analyzeFinder);
    await tester.pump();
    expect(find.text('Analyzing label...'), findsOneWidget);
    for (int i = 0; i < 30 && !scanStarted.isCompleted; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
    expect(scanCalls, 1);

    // Tapping Close while analyzing does NOT dismiss the sheet.
    await tester.tap(closeFinder);
    await tester.pump();
    expect(find.byType(ScannerSheet), findsOneWidget);

    pendingScan.completeError(const FoodScanFailure('Upstream timed out', terminal: false, requestId: 'req-123'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(seconds: 4));
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
