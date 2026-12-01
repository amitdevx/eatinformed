import 'dart:async';
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:eatinformed/screens/scanner_sheet.dart';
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

void main() {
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
}
