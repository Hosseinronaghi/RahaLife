# Raha Life • Windows x64 • 2.2.4060.0

این پوشه ابزار ساخت بسته است. برای نصب مستقیم از نسخهٔ پرتابل استفاده کنید.

۱. در ویندوز دارای Windows SDK پوشه را کامل از حالت فشرده خارج کنید.

۲. در همین پوشه در PowerShell دستور زیر را اجرا کنید.

    .\Pack.ps1

۳. سه مقدار زیر را به ترتیب از صفحه Product identity در Partner Center وارد کنید.

- Package/Identity/Name
- Package/Identity/Publisher (CN=...)
- Package/Properties/PublisherDisplayName

۴. خروجی MSIX برای ارسال به فروشگاه است. برای آزمایش نصب محلی از بستهٔ امضاشده روی سیستم آزمایشی استفاده کنید. پیش از انتشار، گزارش Windows App Certification Kit و ارتقا از نسخه قبلی را بررسی کنید. با همان حساب ویندوز، نسخهٔ قبلی را بسته و پشتیبان مستقل معتبر بگیرید. باز شدن پایگاه رمزدار، تنظیمات، پیوست‌ها و امکان خواندن تغییرات بعد از اجرای مجدد را بررسی کنید. هر دو نسخه را هم‌زمان باز نکنید.

## Notes for certification

Raha Life uses runFullTrust for its Flutter Win32 desktop runner, native Rust library and SQLite. It uses unvirtualizedResources to keep using its existing per-user application data files across portable and packaged installations. File system virtualization would risk separating the SQLite database from its journal and existing settings. The app does not require elevation. Existing profile data may remain after uninstall.

The validation-only identity in the template must never be submitted. Keep the assigned identity stable across updates and increase the package version. Do not start the app from the layout folder. Never add user profiles, keys or certificates to this directory.
