param([switch]$ValidateOnly)
$ErrorActionPreference = 'Stop'
$make = Get-ChildItem "${env:ProgramFiles(x86)}\Windows Kits\10\bin\10.*\x64\makeappx.exe" |
    Sort-Object { [version]$_.Directory.Parent.Name } -Descending | Select-Object -First 1
if (!$make) { throw 'Install the Windows 10 or 11 SDK first' }
[xml]$xml = Get-Content "$PSScriptRoot/AppxManifest.xml" -Raw -Encoding UTF8
$file = 'validation-only.msix'
if (!$ValidateOnly) {
    $name = (Read-Host 'Package/Identity/Name').Trim()
    $publisher = (Read-Host 'Package/Identity/Publisher including CN=').Trim()
    $display = (Read-Host 'Package/Properties/PublisherDisplayName').Trim()
    if ($name -notmatch '^[a-zA-Z0-9.-]{3,50}$' -or $publisher -notmatch '^CN=.+' -or !$display -or
        $name -eq $xml.Package.Identity.Name -or $publisher -eq $xml.Package.Identity.Publisher) { throw 'Missing or invalid Partner Center identity' }
    $xml.Package.Identity.Name = $name
    $xml.Package.Identity.Publisher = $publisher
    $xml.Package.Properties.PublisherDisplayName = $display
    $file = 'RahaLife-2.1.4059.0-x64.msix'
}
$xml.Save("$PSScriptRoot/layout/AppxManifest.xml")
& $make.FullName pack /d "$PSScriptRoot/layout" /p "$PSScriptRoot/$file" /o
if ($LASTEXITCODE) { throw 'MakeAppx failed' }
Get-FileHash "$PSScriptRoot/$file"
