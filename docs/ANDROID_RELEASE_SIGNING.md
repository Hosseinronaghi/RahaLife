# Android persistent release signing

Raha Life can only be upgraded in place reliably when future Android release APK/AAB files use the same persistent signing key. The private keystore must not be committed to this source package.

## One-time GitHub repository secrets

For upgrades, use the original keystore that signed the installed APK. Generate a new key only for a new distribution lineage. Keep that keystore permanently and configure its values as GitHub Actions repository secrets:

- `RAHA_ANDROID_KEYSTORE_BASE64`
- `RAHA_ANDROID_KEYSTORE_PASSWORD`
- `RAHA_ANDROID_KEY_ALIAS`
- `RAHA_ANDROID_KEY_PASSWORD`

Set the GitHub Actions repository variable `RAHA_ANDROID_RELEASE_CERT_SHA256` to the SHA-256 fingerprint of the original published APK signer. Obtain it with `apksigner verify --print-certs previous.apk`. The certificate fingerprint is public; the keystore and passwords are not.

`RAHA_ANDROID_KEYSTORE_BASE64` is the base64 representation of the binary `.jks` file. Keep the original `.jks` and its passwords in a separate secure backup. Losing or changing the production signing key can prevent future builds from updating an already installed production app.

## Workflow behavior

`.github/workflows/build-release.yml` detects whether the keystore secret exists. If present, it reconstructs a temporary `android/app/raha-release.jks`, writes temporary `android/key.properties`, and runs `tool/configure_android_release_signing.py` after Flutter generates the Android platform.

The keystore and key properties are generated only inside CI and are not included in the source ZIP.

The pipeline validates the pinned certificate before delivering every permanently signed APK, even on branch builds. Version tags and manual runs with `require_android_release_signing` enabled fail when the original signing configuration is absent. Ordinary CI builds without that configuration use explicitly named Preview files and artifacts; their signatures are not a supported update lineage.

Each Android artifact includes `SIGNING_STATUS.txt`. Before distributing an update, compare the exact previous and new APKs with `python3 tool/verify_android_upgrade.py previous.apk new.apk` and verify in-place installation with preserved data. This check is separate from the emulator test that uses a test signing key.
