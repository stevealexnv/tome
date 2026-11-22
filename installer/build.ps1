# Builds the Tome installer: release build, then Inno Setup.
# Run from anywhere: powershell -ExecutionPolicy Bypass -File installer\build.ps1
# Output: installer\Output\Tome-Setup-<version>.exe
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent

# Version from pubspec.yaml ("version: 0.1.0+1" -> 0.1.0), and a check that
# lib/app_info.dart agrees, since Settings -> About shows that one.
$pubspec = Get-Content (Join-Path $root 'pubspec.yaml') -Raw
if ($pubspec -notmatch '(?m)^version:\s*([0-9]+\.[0-9]+\.[0-9]+)') { throw 'No version: line in pubspec.yaml' }
$version = $Matches[1]
$appInfo = Get-Content (Join-Path $root 'lib\app_info.dart') -Raw
if ($appInfo -notmatch "appVersion = '$([regex]::Escape($version))'") {
  throw "lib/app_info.dart appVersion doesn't match pubspec.yaml version $version"
}

$iscc = @(
  (Get-Command iscc -ErrorAction SilentlyContinue).Source,
  "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe",
  "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe",
  "$env:ProgramFiles\Inno Setup 6\ISCC.exe"
) | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
if (-not $iscc) { throw 'Inno Setup 6 not found. Install it: winget install JRSoftware.InnoSetup' }

Push-Location $root
try {
  Write-Host "Building Tome $version (release)..."
  flutter build windows --release
  if ($LASTEXITCODE -ne 0) { throw 'flutter build failed' }

  Write-Host 'Packaging with Inno Setup...'
  & $iscc "/DAppVersion=$version" (Join-Path $PSScriptRoot 'tome.iss')
  if ($LASTEXITCODE -ne 0) { throw 'Inno Setup failed' }
  Write-Host "Done: installer\Output\Tome-Setup-$version.exe"
} finally {
  Pop-Location
}
