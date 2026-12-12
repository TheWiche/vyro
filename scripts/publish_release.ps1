# Publish ONE platform's release to GitHub. Each platform has its own tag, so
# shipping a fix for one never shows an update prompt on the others:
#   android -> tag android-vX.Y.Z   (APKs for phones/tablets)
#   tv      -> tag tv-vX.Y.Z        (APKs for Android TV / Google TV / Fire TV)
#   windows -> tag windows-vX.Y.Z   (installer .exe)
#   all     -> tag vX.Y.Z           (combined legacy release; also updates
#                                    installs older than the per-platform scheme)
#
# Build first:  scripts\build_all_releases.ps1 -Platform <p>
# Notes live in release_notes\<platform>-<version>.md (all: <version>.md).
# Push your commits before publishing: the tag is created on origin/main.
param(
  [Parameter(Mandatory = $true)]
  [ValidateSet("android", "tv", "windows", "all")]
  [string]$Platform,
  [string]$Version = "",
  [string]$NotesFile = "",
  [switch]$Draft
)

$ErrorActionPreference = "Stop"
$Repo = "TheWiche/vyro"

if (-not $Version) {
  $line = Select-String -Path "pubspec.yaml" -Pattern "^version:\s*([^\+\s]+)"
  if (-not $line) { throw "Could not determine version from pubspec.yaml" }
  $Version = $line.Matches[0].Groups[1].Value
}

$AssetDir = "build\release_assets"
switch ($Platform) {
  "android" {
    $Tag = "android-v$Version"; $Title = "VYRO v$Version (Android)"
    $Assets = @("vyro_v${Version}_arm64.apk", "vyro_v${Version}_armeabi-v7a.apk", "vyro_v${Version}_x86_64.apk", "vyro_v${Version}_universal.apk")
    $NotesDefault = "release_notes\android-$Version.md"
  }
  "tv" {
    $Tag = "tv-v$Version"; $Title = "VYRO v$Version (Android TV)"
    $Assets = @("vyro_tv_v${Version}_arm64.apk", "vyro_tv_v${Version}_armeabi-v7a.apk", "vyro_tv_v${Version}_universal.apk")
    $NotesDefault = "release_notes\tv-$Version.md"
  }
  "windows" {
    $Tag = "windows-v$Version"; $Title = "VYRO v$Version (Windows)"
    $Assets = @("vyro_v${Version}_windows_x64_setup.exe")
    $NotesDefault = "release_notes\windows-$Version.md"
  }
  "all" {
    $Tag = "v$Version"; $Title = "VYRO v$Version (Android + Windows)"
    $Assets = @("vyro_v${Version}_arm64.apk", "vyro_v${Version}_armeabi-v7a.apk", "vyro_v${Version}_x86_64.apk", "vyro_v${Version}_universal.apk", "vyro_v${Version}_windows_x64_setup.exe")
    $NotesDefault = "release_notes\$Version.md"
  }
}

if (-not $NotesFile) { $NotesFile = $NotesDefault }
if (-not (Test-Path $NotesFile)) { throw "Missing release notes: $NotesFile (see RELEASING.md for the format)" }

$Files = @()
foreach ($a in $Assets) {
  $path = Join-Path $AssetDir $a
  if (-not (Test-Path $path)) { throw "Missing asset: $path. Run scripts\build_all_releases.ps1 -Platform $Platform first." }
  $Files += $path
}

git fetch origin main --quiet
$local = (git rev-parse HEAD).Trim()
$remote = (git rev-parse origin/main).Trim()
if ($local -ne $remote) { throw "HEAD ($($local.Substring(0,7))) is not origin/main ($($remote.Substring(0,7))). Push first so the tag points at the shipped code." }

$ErrorActionPreference = "Continue"
gh release view $Tag --repo $Repo *> $null
$alreadyExists = ($LASTEXITCODE -eq 0)
$ErrorActionPreference = "Stop"
if ($alreadyExists) { throw "Release $Tag already exists. Bump the version in pubspec.yaml." }

$ghArgs = @("release", "create", $Tag) + $Files + @("--repo", $Repo, "--target", "main", "--title", $Title, "--notes-file", $NotesFile)
# Per-platform releases must not become GitHub's "Latest": older app builds
# read /releases/latest and would mix platforms. Only the combined one is Latest.
if ($Platform -ne "all") { $ghArgs += "--latest=false" }
if ($Draft) { $ghArgs += "--draft" }

Write-Host "==> Publishing $Tag ($($Files.Count) assets)..."
& gh @ghArgs
if ($LASTEXITCODE -ne 0) { throw "gh release create failed" }
Write-Host "==> Done: https://github.com/$Repo/releases/tag/$Tag"
