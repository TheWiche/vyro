# Build release assets. Each platform is released and updated independently:
#   -Platform android  -> vyro_v{V}_{arm64,armeabi-v7a,x86_64,universal}.apk
#   -Platform tv       -> vyro_tv_v{V}_{arm64,armeabi-v7a,universal}.apk
#   -Platform windows  -> vyro_v{V}_windows_x64_setup.exe
#   -Platform all      -> android + windows (combined legacy release)
param(
  [string]$Version = "",
  [ValidateSet("all", "android", "tv", "windows")]
  [string]$Platform = "all"
)

$ErrorActionPreference = "Stop"

if (-not $Version) {
  $pubspecLine = Select-String -Path "pubspec.yaml" -Pattern "^version:\s*([^\+\s]+)"
  if ($pubspecLine) {
    $Version = $pubspecLine.Matches[0].Groups[1].Value
  } else {
    throw "Could not determine version from pubspec.yaml"
  }
}

$ShazamProxy = "https://still-cherry-c45e.cotesyepez2.workers.dev"
$OutDir = "build\release_assets"
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

# 1. Android APKs (split-per-abi + universal) using JDK 17
if ($Platform -in @("all", "android", "tv")) {
  $env:JAVA_HOME = 'C:\Users\cotes\.gradle\jdks\eclipse_adoptium-17-amd64-windows.2'
  $env:PATH = "$env:JAVA_HOME\bin;$env:PATH"

  Write-Host "==> Building Android split-per-abi APKs (v$Version)..."
  flutter build apk --release --split-per-abi --no-pub --dart-define=SHAZAM_PROXY_URL=$ShazamProxy
  if ($LASTEXITCODE -ne 0) { throw "Android split-per-abi build failed" }

  Write-Host "==> Building Android universal APK (v$Version)..."
  flutter build apk --release --no-pub --dart-define=SHAZAM_PROXY_URL=$ShazamProxy
  if ($LASTEXITCODE -ne 0) { throw "Android universal APK build failed" }

  $Apk = "build\app\outputs\flutter-apk"
  if ($Platform -in @("all", "android")) {
    Copy-Item "$Apk\app-arm64-v8a-release.apk"   "$OutDir\vyro_v${Version}_arm64.apk" -Force
    Copy-Item "$Apk\app-armeabi-v7a-release.apk" "$OutDir\vyro_v${Version}_armeabi-v7a.apk" -Force
    Copy-Item "$Apk\app-x86_64-release.apk"      "$OutDir\vyro_v${Version}_x86_64.apk" -Force
    Copy-Item "$Apk\app-release.apk"             "$OutDir\vyro_v${Version}_universal.apk" -Force
  }
  if ($Platform -eq "tv") {
    # Same APK, separate release stream: TV boxes are mostly arm64 / 32-bit arm.
    Copy-Item "$Apk\app-arm64-v8a-release.apk"   "$OutDir\vyro_tv_v${Version}_arm64.apk" -Force
    Copy-Item "$Apk\app-armeabi-v7a-release.apk" "$OutDir\vyro_tv_v${Version}_armeabi-v7a.apk" -Force
    Copy-Item "$Apk\app-release.apk"             "$OutDir\vyro_tv_v${Version}_universal.apk" -Force
  }
}

if ($Platform -in @("all", "windows")) {
  # 2. Windows Release (.exe) + bundled FFmpeg + Inno Setup installer
  Write-Host "==> Building Windows desktop Release (v$Version)..."
  flutter build windows --release --no-pub --dart-define=SHAZAM_PROXY_URL=$ShazamProxy
  if ($LASTEXITCODE -ne 0) { throw "Windows build failed" }

  $WinReleaseDir = "build\windows\x64\runner\Release"
  $FfmpegExe = (Get-Command ffmpeg -ErrorAction SilentlyContinue).Source
  if (-not $FfmpegExe) {
    $FfmpegExe = (Get-ChildItem "$env:LOCALAPPDATA\Microsoft\WinGet\Packages" -Filter "ffmpeg.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty FullName)
  }
  if ($FfmpegExe -and (Test-Path $FfmpegExe)) {
    Copy-Item $FfmpegExe "$WinReleaseDir\ffmpeg.exe" -Force
  }

  $Iscc = (Get-ChildItem "${env:LOCALAPPDATA}\Programs\Inno Setup 6","${env:ProgramFiles(x86)}\Inno Setup 6" -Filter "ISCC.exe" -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty FullName)
  if (-not $Iscc) { throw "Inno Setup 6 (ISCC.exe) not found" }

  Write-Host "==> Packaging Windows installer vyro_v${Version}_windows_x64_setup.exe..."
  & $Iscc "/DAppVersion=$Version" "windows\installer\vyro_setup.iss"
  if ($LASTEXITCODE -ne 0) { throw "Inno Setup packaging failed" }
}

Write-Host "==> Release assets ready in ${OutDir}:"
Get-ChildItem $OutDir | Format-Table Name, Length
