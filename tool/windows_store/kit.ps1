$ErrorActionPreference = 'Stop'
mkdir kit
Copy-Item payload kit/layout -Recurse
Copy-Item "$PSScriptRoot/Pack.ps1","$PSScriptRoot/AppxManifest.xml","$PSScriptRoot/README.md" kit
mkdir kit/layout/Assets
Add-Type -AssemblyName System.Drawing
$icon = [Drawing.Image]::FromFile((Resolve-Path assets/branding/icon-512.png).Path)
foreach ($size in 44,50,150) {
    $name = if ($size -eq 50) { 'StoreLogo' } else { "Square$($size)x$($size)Logo" }
    $bitmap = [Drawing.Bitmap]::new($icon,$size,$size)
    $bitmap.Save("$pwd/kit/layout/Assets/$name.png",[Drawing.Imaging.ImageFormat]::Png)
    $bitmap.Dispose()
}
$icon.Dispose()
./kit/Pack.ps1 -ValidateOnly
[IO.Compression.ZipFile]::ExtractToDirectory("$pwd/kit/validation-only.msix","$pwd/unpacked")
Remove-Item kit/validation-only.msix,kit/layout/AppxManifest.xml
Compress-Archive kit/* out/RahaLife-2.0.0-4058-Windows-x64-StoreKit.zip
