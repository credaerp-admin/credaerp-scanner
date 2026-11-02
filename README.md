# CredaERP POS Scanner

Mobile scanner companion for CredaERP POS. Scan product barcodes and send them to the POS billing screen over the local network. Scans are rejected immediately when the desktop POS is not connected.

## Requirements

- Flutter 3.x
- Dart SDK `>=3.4.0 <4.0.0`
- Android SDK for Android builds, or Xcode for iOS builds

## Setup

```bash
flutter pub get
flutter run
```

The first launch asks for the POS server address and pairing details. Keep the phone and POS machine on the same LAN.

## Checks and builds

```bash
flutter analyze
flutter test
flutter build apk --release
```

## Repository notes

Generated Flutter, Gradle, IDE, local configuration, and signing files are intentionally excluded from version control. The dependency lockfile is committed for repeatable builds.
