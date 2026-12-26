# رها لایف | Raha Life 2.2.0+4060

[امکانات و محدودیت‌های ۲٫۲٫۰](docs/RELEASE_220_FA.md)

این شاخه روند انتقال از [۱٫۰٫۰](https://github.com/Hosseinronaghi/RahaLife/releases/tag/v1.0.0) به هستهٔ مشترک Rust و رابط Flutter را ثبت می‌کند. شمارهٔ نسخهٔ سورس به‌تنهایی تأیید انتشار پایدار نیست. وضعیت هر ساخت را در [گزارش اجراها](https://github.com/Hosseinronaghi/RahaLife/actions) با شناسهٔ همان کامیت بررسی کنید.

شناسهٔ اندروید، گواهی عمومی، مسیر داده، نسخهٔ طرح پایگاه و قالب پشتیبان تغییر نکرده‌اند. هرگز برای رفع مشکل امضا برنامه را حذف نکنید. پیش از ارتقا یک نسخهٔ پشتیبان مستقل و کلید بازیابی را جداگانه نگه دارید. پیش‌نمایش بازیابی اطلاعات را تغییر نمی‌دهد. بازیابی نیازمند تأیید است.

## Native checks

Use the pinned Flutter SDK below. Run these checks after code generation on Linux.

```bash
cargo test --locked --offline --manifest-path native/Cargo.toml
cargo build --release --locked --offline --manifest-path native/Cargo.toml
flutter test --dart-define=EXPECT_RUST=true --dart-define=RAHA_CORE_TEST_PATH="$PWD/native/target/release/libraha_core.so"
flutter test
```

Android and Apple builds run tool/build_rust.py before Flutter packaging. Windows and Linux run it afterwards to copy and probe the library inside the bundle. The ABI exchanges integers only. Flutter retains exact monetary amounts, document storage, key access and restore approval. Search normalization leaves text unchanged. The JSON encoder checks the byte budget incrementally. Large archives stream through AES-GCM into the final ciphertext buffer. Database encryption requires consent and a cold restart. Keep an independent backup and recovery key before converting. Previous snapshots and preferences outside SQLite are not converted.

Before publishing, verify the production Android certificate against tool/android_release_cert.sha256, test an in-place update on a backed-up ARM64 device and validate older encrypted archives. Emulator evidence uses a disposable signing identity. Apple development archives require separate signing and provisioning. Validate notifications, offline edits and conflict resolution on each target.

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
