# EatInformed mobile app

This directory contains the Flutter Android application. The repository does not include an iOS application target. Project overview, supported features, privacy details, and CI builds are documented in the [root README](../README.md).

## Local development

```sh
flutter pub get
flutter run
```

The mobile app needs internet access for Firebase sign-in, account history, and food label analysis. When a user submits a label photo, the app sends it to the EatInformed API for analysis. See the [privacy notice](../src/app/privacy/page.tsx) for the data flow and retention summary.

## Legacy self-host code

`server/`, `selfhost/`, `packages/sync/`, `compose.yaml`, and `SELFHOST.md` are inherited GymMane self-host components. They do not implement the hosted EatInformed account or food-scanning backend and are not a supported EatInformed deployment path. The legacy server binds to loopback by default and rejects requests unless a password is configured. Do not expose it directly to a network.

## License and attribution

The mobile application includes code covered by [GPL-3.0-only](LICENSE) and the [additional terms](ADDITIONAL_TERMS.md). The required attribution is:

> Based on GymMane by InlitX

Third-party asset and library notices are retained in [CREDITS.md](CREDITS.md).
