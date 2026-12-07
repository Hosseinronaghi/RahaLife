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

All distributed APK and AAB artifacts require the original Android signing key and the pinned certificate. If the configuration is missing or the certificate does not match, GitHub Actions stops the Android release job without publishing a preview substitute. APKs from the private emulator test use a test key and are never delivered as updates.

Before distributing an update, compare the **actual installed build** and the new APK with `python3 tool/verify_android_upgrade.py previous.apk new.apk`. Confirm that the package ID is unchanged, the version code increases, and the signing certificate matches. Verify in-place installation and data preservation. This is a permanent release requirement. The emulator test is complementary, not proof of compatibility with APKs signed with a different key.

An AAB signed here uses the configured release key. If Google Play App Signing is used, its upload key and the signer of APKs served by Play can differ; validate that distribution channel separately.
