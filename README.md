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

The first launch asks for the POS server address and pairing details. Keep the phone and POS machine on the same LAN. LAN discovery fills the desktop address only; use the desktop pairing QR code or enter the current PIN manually. The PIN is not broadcast over UDP.

## Checks and builds

```bash
flutter analyze
flutter test
flutter build apk --release
```

For a production-signed artifact, store the protected upload keystore outside
the repository, copy `android/key.properties.example` to
`android/key.properties`, fill it with the release credentials, and run:

```bash
scripts/build_release.sh
```

The script fails closed when the signing configuration or Android `apksigner`
is missing, verifies the resulting APK signature, checks camera permission and
the absence of app-wide cleartext traffic, confirms the APK certificate matches
the configured upload keystore, and prints its SHA-256 checksum.

For a TLS-enabled desktop, scan the desktop pairing QR code. It carries the
`wss://` selection automatically; the certificate must be trusted by the phone
and include the desktop address in its subject alternative names.

For production Android deployments, use WSS rather than weakening the app-wide
cleartext network policy. iOS declares the local-network permission required
for desktop discovery and pairing.

The pairing handshake includes a scanner protocol version. A mismatched current
client is rejected with an update message before catalog or procurement traffic
starts; older desktops that do not advertise the field remain compatible.

## Repository notes

Generated Flutter, Gradle, IDE, local configuration, and signing files are intentionally excluded from version control. The dependency lockfile is committed for repeatable builds.
