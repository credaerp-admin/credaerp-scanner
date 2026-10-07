# CredaERP mobile release process

The scanner source repository remains private. The signed APK is published to the separate public repository `credaerp-admin/credaerp-mobile-releases`. The desktop QR code points to:

`https://github.com/credaerp-admin/credaerp-mobile-releases/releases/latest/download/credaerp-mobile.apk`

That URL must remain unchanged.

## One-time signing setup

Create the upload keystore once on a secure computer. Do not commit it, email it, or store it in the repository:

```bash
keytool -genkeypair -v \
  -keystore credaerp-upload.jks \
  -alias credaerp-upload \
  -keyalg RSA -keysize 4096 -validity 10000
```

Convert it to a single-line Base64 value for the GitHub secret:

```bash
base64 -i credaerp-upload.jks | tr -d '\n'
```

In GitHub repository settings, add these Actions secrets:

- `ANDROID_KEYSTORE_BASE64`
- `ANDROID_KEYSTORE_PASSWORD`
- `ANDROID_KEY_ALIAS`
- `ANDROID_KEY_PASSWORD`
- `MOBILE_RELEASE_TOKEN`

`MOBILE_RELEASE_TOKEN` must be a fine-grained GitHub token with **Contents: Read and write** access only to `credaerp-admin/credaerp-mobile-releases`. It is used only to publish the APK release to the public distribution repository.

The workflow writes the keystore only inside the temporary GitHub Actions runner. The repository uses a release signing configuration and will refuse to build a release APK without `android/key.properties`.

## Publishing an update

Preferred flow:

```bash
git add .
git commit -m "Add mobile feature"
git push origin main
git tag mobile-v1.0.1
git push origin mobile-v1.0.1
```

The tag starts GitHub Actions. The workflow runs analysis and tests, builds a signed universal APK, verifies its signature, calculates a SHA-256 checksum, and publishes a GitHub Release.

Alternatively, open GitHub Actions, select **Build and publish CredaERP Android app**, choose **Run workflow**, and enter a semantic version such as `1.0.1`.

## Important rules

- Always increase the version for a user-facing update.
- Never change or lose the upload keystore.
- Never upload a debug APK to a release.
- Never rename `credaerp-mobile.apk`; the desktop QR depends on that asset name.
- Test the public `releases/latest/download/credaerp-mobile.apk` URL after every release.
