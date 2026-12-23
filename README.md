# رها لایف | Raha Life 1.0.0+4046

نسخهٔ اندروید ARM64 بر پایهٔ کد منتشرشدهٔ 0.12.1+4032 ساخته می‌شود. [راهنمای ارتقا، حریم خصوصی و محدودیت‌ها](docs/ANDROID_100_FA.md) و [تاریخچهٔ تغییرات](CHANGELOG.md) وضعیت این شاخه را توضیح می‌دهند.

This branch targets Android ARM64. Builds use Flutter 3.47.0, the committed dependency lockfile and the Android platform configuration in `tool/`. See [the build workflow](.github/workflows/android-offline-signing.yml) and [the upgrade check](.github/workflows/android-upgrade-preview.yml). Production signing takes place outside the build runner. An unsigned CI artifact cannot be installed. Verify the signed package against `tool/android_release_cert.sha256`.

## Run

Validated with Flutter 3.47.0 / Dart 3.13.0. Use the committed dependency lockfile. On Linux, native SQLite tests require `libsqlite3-dev` (providing `libsqlite3.so`).

```bash
flutter pub get
flutter gen-l10n
dart run build_runner build
bash tool/prepare_drift_web.sh
flutter analyze --fatal-infos
flutter test
flutter run -d chrome
```

For missing platform scaffolds, `bash tool/bootstrap.sh` generates supported platforms and runs setup and checks. Review generated platform settings before release. Android production upgrades require your original signing key; see `docs/ANDROID_RELEASE_SIGNING.md`. Apple platform setup is in `tool/configure_apple_platforms.py`.

[Upgrade contract and preview acceptance checks (فارسی)](docs/v010/AUDIT_DEV6_FA.md): preserve the application ID, original signing channel and user data, and increase the build number for every Android upgrade. A signed release tag requires the existing release certificate fingerprint.

```bash
flutter build web --no-web-resources-cdn
```

Serve `build/web/` through an HTTP server; opening index.html via `file://` is unsupported. No hosted deployment is included. Source UI captures with isolated demo data are in `docs/ui/`; regenerate via `flutter test test/ui_capture_test.dart`.

## Data and hosting

The local SQLite schema is version 8. Backups and record sync have separate credentials and recovery procedures. The PHP service is optional. See the [hosting guide](server/shared-hosting/README.md). External file providers support backup and restore. Only the Raha server and compatible HTTP APIs support incremental record sync.

See the latest commit's Flutter, server, Android package and emulator workflows for actual results. An emulator run uses synthetic records and a disposable test identity. It does not certify physical devices or other platforms.

## Historical documents

Earlier reports and screenshots in `docs/` refer to their named builds. Their validation scope does not extend to 1.0.
