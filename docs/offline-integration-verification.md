# Offline integration verification record

Code revision tested: `1b11333` on `feat/local-cloud-hybrid`.
The workspace is a GitHub Codespace with approximately 2.1 GB free in the
workspace mount at verification time. Flutter and Dart were unavailable in the
local shell. No local SDK, emulator, or full APK build was installed or run.

## Results

- Local `git diff --check`: passed.
- Local `PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s scripts -p 'test_prepare_catalog_manifest.py' -v`: 1 passed.
- Local `npm run typecheck`, `npm run lint`, and `npm test`: exit 0; 42 unit tests passed.
- [Signed APK workflow](https://github.com/amitdevx/eatinformed/actions/runs/49266113415): all three jobs passed. Web/backend acceptance included integration and browser smoke tests. Flutter analyze and the supported mobile suite passed. The release job compiled universal and split APKs and checked package ID, minSdk 24, ABI contents, version codes, size, and APK signature. Universal: 114.1 MB; armv7: 36.2 MB; arm64: 43.9 MB; x86_64: 47.0 MB. Artifacts have seven-day retention.
- [Mobile compatibility workflow](https://github.com/amitdevx/eatinformed/actions/runs/49266118925): supported gate and inherited compatibility suite passed.
- The first integrated run on `7c5b0c9` failed Flutter analysis because the new capability resolver omitted its `FoodAccount` import. Commit `1b11333` fixed that error; both final workflows above passed.
- The published V4 archive returned HTTP 200 with `Content-Length: 29578995`. `latest.json` returned HTTP 400 and remains unpublished.

## Limits and blockers

- CI compiles the Android bridge but does not prove OCR/barcode accuracy, API24 platform SQLite behavior, JobScheduler timing, notification permissions, or interrupted install recovery on physical devices. Test on API24 and a current Android device before catalog manifest publication.
- No scanner test pack was found in the supplied ZIP files. Tiny fixture tests and source review do not replace device scans of real labels.
- The initial catalog cannot be downloaded by the app until a reviewed `latest.json` is published. Publication requires separate approval and compatibility checks. The full catalog is not bundled in the APK or tracked in Git.
- Supabase organization usage, the user's monthly budget, credential/token revocation status, and NIM provider production budget remain unverified. No privileged key was added to the app and no secret, Firebase, Vercel, or production database configuration was changed in this branch.
- Provider-wide attempt/cost caps need a verified NIM budget. Customer cloud quotas and request-level controls are implemented, but they do not substitute for a provider spending cap.
- New offline-related screen copy is currently English; existing localization resources and language behavior are preserved, but translation of the new copy is still pending.
- No production deployment, catalog manifest publication, or personal-data upload was performed.
