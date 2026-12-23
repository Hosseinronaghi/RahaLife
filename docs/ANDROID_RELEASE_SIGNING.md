# Android persistent release signing

Raha Life can only be upgraded in place reliably when future Android release APK/AAB files use the same persistent signing key. The private keystore must not be committed to this source package.

## Android 1.0 offline signing

The build job compiles an unsigned ARM64 release, checks alignment, the package ID, the bundled font and the version, and produces a short-lived internal artifact. It has no production signing step. Do not distribute that input. Never pass private credentials or a keystore to a workflow, a repository, or a chat message.

Use Android SDK Build Tools from a trusted source on the signing machine. Compare the artifact digest with the run and its inner hashes with the build log. Check the original APK with `apksigner verify --print-certs previous.apk` against `tool/android_release_cert.sha256`. Use the same keystore on the signing machine, supplying its password through a secure input channel. Then run the checks below on the actual signed output.

```bash
apksigner verify --verbose --print-certs new.apk
zipalign -c -P 16 4 new.apk
python3 tool/verify_android_upgrade.py previous.apk new.apk
```

Only publish a verified signed release whose sources match the tested commit. Keep the emulator identity separate. Legacy repository secrets are not needed for this path. If they exist, the repository owner should review access and retention without losing the original offline backup.

Before distributing an update, compare the **actual installed build** and the new APK with `python3 tool/verify_android_upgrade.py previous.apk new.apk`. Confirm that the package ID is unchanged, the version code increases, and the signing certificate matches. Verify in-place installation and data preservation. This is a permanent release requirement. The emulator test is complementary, not proof of compatibility with APKs signed with a different key.

An AAB signed here uses the configured release key. If Google Play App Signing is used, its upload key and the signer of APKs served by Play can differ; validate that distribution channel separately.

## Continuity for all future Raha Life builds

Always start with the latest verified source unless an older baseline is explicitly requested. Preserve the package ID, original signing key and pinned SHA-256 certificate. Never substitute a transient runner key. Store the original private keystore in two independent encrypted backups outside Git. Store its alias and passwords in a password manager. Verify each backup against the APK from the device's actual distribution channel before relying on it. Do not send private keys or passwords in chat.

To check a recovered keystore locally, install the Android SDK build tools, command-line tools and a JDK, then run

```sh
python3 tool/check_android_key.py /secure/original.jks --alias YOUR_ALIAS --previous installed.apk
```

This checks for a private key entry with the same leaf certificate. It never signs or installs an app. Release builds additionally check the resulting APK and AAB against the pin. The offline signing workflow is manual only. Its unsigned output is never an installable release.

Previously examined development APKs have distinct signer fingerprints. Compare with the installed APK before selecting a backup. These public identifiers cannot recover a lost private key.

| Build | SHA-256 certificate |
| --- | --- |
| dev.5 | 7c334d46dd3db67141d52e816a71d556771b49b8a5673e7115664eb02563343d |
| dev.6 | 1ab55308dd0dd8dd3a7b94c789b4e815219dfcfba0a281f48ccf70f85b4f35fe |
| dev.7 | 1442bbdd615716c2b608e7de8deff64480453643d2226ab08559dd946afa4fad |

## Permanent distribution key from build 4030

Package com.raha.raha_life. Use the existing encrypted PKCS12 backup with alias rahalife for every future update. The public fingerprint in tool/android_release_cert.sha256 must match the installed 4030 certificate. Never generate a replacement. Preserve two offline copies and store the password separately in a password manager.

To optionally register this existing key in GitHub Actions, use a trusted workstation with JDK 17+, Python and authenticated GitHub CLI. Run the following command only once. The helper checks the pin and refuses to replace existing Actions credentials.

```powershell
py tool/setup_android_signing.py "$HOME\RahaLife-4030.p12" --configure-github
```

For offline signing use tool/sign_offline_android.py with the signed 4030 or later APK, the new unsigned input, the same private backup, a fresh output path and --alias rahalife. Retain the package ID and increase versionCode. Do not distribute unsigned artifacts. Do not uninstall a legacy installation without first verifying a portable data backup.
