# On-device label reader decision

The Android build uses exactly one OCR and barcode stack: bundled ML Kit
Latin text recognition `16.0.1` and barcode scanning `17.3.0`, pinned in
`mobile/android/app/build.gradle.kts`. Google's guides list both bundled
coordinates and require minSdk 23; EatInformed remains minSdk 24. Bundled
models are available without a Play Services model download. Google estimates
about 4 MB per architecture for bundled Latin OCR and 2.4 MB for bundled
barcode recognition. The signed CI APK size is checked separately.

- [Text recognition Android guide](https://developers.google.com/ml-kit/vision/text-recognition/v2/android)
- [Barcode scanning Android guide](https://developers.google.com/ml-kit/vision/barcode-scanning/android)

`flutter_ocr_kit` was evaluated but not installed. Its Android OCR already
uses ML Kit, while its document layout path adds ONNX Runtime/OpenCV native
libraries and documents an optional 123 MB model. That layout model is outside
the app size budget and unnecessary for the conservative geometric parser.
The package README says MIT, while its [published license page](https://pub.dev/packages/flutter_ocr_kit/license)
displays Apache 2.0, so the exact license would also need reconciliation before
adoption. The [package page](https://pub.dev/packages/flutter_ocr_kit) documents
the native library and model setup.

The Android bridge makes one bounded pass over a captured photo, reports OCR
line geometry and barcode raw values, and closes recognizers after processing.
It does not run at startup. Device accuracy, API24 FTS fallback, and behavior
without Play Services still need physical-device checks; an APK compile alone
does not verify them.
