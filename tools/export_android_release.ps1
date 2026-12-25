# Export the signed Android RELEASE APK for "Yiye".
#
# Signing credentials are read from android\keystore\keystore.properties
# (local only, git-ignored) and passed to Godot through the official
# GODOT_ANDROID_KEYSTORE_RELEASE_* environment variables, so no password is
# stored in export_presets.cfg.
#
# The artifact name always carries the project version:
#   build\android\yiye-v<version>-release.apk
# The version is read from project.godot (config/version) and must match
# export_presets.cfg (version/name); custom -Output names are rejected unless
# they contain v<version>.
#
# Usage:
#   powershell -ExecutionPolicy Bypass -File tools\export_android_release.ps1
#   powershell -ExecutionPolicy Bypass -File tools\export_android_release.ps1 -Output build\android\yiye-v<version>-release.apk
param(
    [string]$Output = "",
    [string]$GodotExe = "",
    [switch]$SkipPluginBuild
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot

# Read the project version and keep the export filename in sync with it.
$projectPath = Join-Path $root "project.godot"
$projectText = [System.IO.File]::ReadAllText($projectPath, [System.Text.Encoding]::UTF8)
$versionMatch = [regex]::Match($projectText, '(?m)^config/version="([^"]+)"\s*$')
if (-not $versionMatch.Success) {
    throw "project.godot is missing config/version."
}
$version = $versionMatch.Groups[1].Value
$presetPath = Join-Path $root "export_presets.cfg"
$presetText = [System.IO.File]::ReadAllText($presetPath, [System.Text.Encoding]::UTF8)
$presetVersionMatch = [regex]::Match($presetText, '(?m)^version/name="([^"]+)"\s*$')
if (-not $presetVersionMatch.Success -or $presetVersionMatch.Groups[1].Value -ne $version) {
    throw "export_presets.cfg version/name does not match project.godot config/version ($version)."
}
$versionTag = "v$version"

if (-not $Output) {
    $Output = Join-Path $root "build\android\yiye-$versionTag-release.apk"
} elseif (-not [System.IO.Path]::IsPathRooted($Output)) {
    $Output = Join-Path $root $Output
}
$Output = [System.IO.Path]::GetFullPath($Output)
$outName = [System.IO.Path]::GetFileName($Output)
if ($outName.IndexOf($versionTag, [System.StringComparison]::OrdinalIgnoreCase) -lt 0 -or -not $outName.EndsWith(".apk", [System.StringComparison]::OrdinalIgnoreCase)) {
    throw "Export filename must include $versionTag and end with .apk (for example yiye-$versionTag-release.apk): $outName"
}

# Locate Godot: -GodotExe, then $env:GODOT_BIN, then common local install paths.
if (-not $GodotExe) { $GodotExe = $env:GODOT_BIN }
if (-not $GodotExe) {
    $candidates = @(
        "C:\Users\ZhaoQinpan\Desktop\Tools\Godot\Godot_v4.8-stable_win64_console.exe",
        "C:\Users\ZhaoQinpan\Desktop\Tools\Godot\Godot_v4.8-stable_win64.exe"
    )
    foreach ($c in $candidates) {
        if (Test-Path -LiteralPath $c) { $GodotExe = $c; break }
    }
}
if (-not $GodotExe) {
    $cmd = Get-Command godot_console, godot, godot4 -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { $GodotExe = $cmd.Source }
}
if (-not $GodotExe -or -not (Test-Path -LiteralPath $GodotExe)) {
    throw "Godot executable not found. Pass -GodotExe <path> or set GODOT_BIN."
}

# Android SDK / JDK: keep existing environment, otherwise fall back to local defaults.
if (-not $env:ANDROID_HOME -and -not $env:ANDROID_SDK_ROOT) {
    $sdk = "C:\Users\ZhaoQinpan\AppData\Local\Android\Sdk"
    if (Test-Path -LiteralPath $sdk) { $env:ANDROID_HOME = $sdk; $env:ANDROID_SDK_ROOT = $sdk }
}
if (-not $env:JAVA_HOME) {
    $jdk = "C:\Users\ZhaoQinpan\Desktop\Tools\Java\jdk17.0.21_1"
    if (Test-Path -LiteralPath $jdk) { $env:JAVA_HOME = $jdk }
}

# Load local release keystore credentials.
$ksDir = Join-Path $root "android\keystore"
$propsPath = Join-Path $ksDir "keystore.properties"
if (-not (Test-Path -LiteralPath $propsPath)) {
    throw "Missing $propsPath. Create a release keystore and keystore.properties first (see README.md)."
}
$props = @{}
foreach ($line in Get-Content -LiteralPath $propsPath -Encoding UTF8) {
    $trim = $line.Trim()
    if (-not $trim -or $trim.StartsWith("#")) { continue }
    $eq = $trim.IndexOf("=")
    if ($eq -lt 1) { continue }
    $props[$trim.Substring(0, $eq).Trim()] = $trim.Substring($eq + 1).Trim()
}
foreach ($key in @("storeFile", "storePassword", "keyAlias", "keyPassword")) {
    if (-not $props.ContainsKey($key) -or -not $props[$key]) {
        throw "keystore.properties is missing '$key'."
    }
}
$ksPath = $props["storeFile"]
if (-not [System.IO.Path]::IsPathRooted($ksPath)) { $ksPath = Join-Path $ksDir $ksPath }
$ksPath = [System.IO.Path]::GetFullPath($ksPath)
if (-not (Test-Path -LiteralPath $ksPath)) { throw "Release keystore not found: $ksPath" }

$env:GODOT_ANDROID_KEYSTORE_RELEASE_PATH = $ksPath
$env:GODOT_ANDROID_KEYSTORE_RELEASE_USER = $props["keyAlias"]
$env:GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD = $props["storePassword"]

$outDir = Split-Path -Parent $Output
if (-not (Test-Path -LiteralPath $outDir)) { New-Item -ItemType Directory -Force -Path $outDir | Out-Null }

# Make sure the Android library with the home screen widgets is up to date.
if (-not $SkipPluginBuild) {
    & (Join-Path $root "tools\build_widget_plugin.ps1")
    if (-not (Test-Path -LiteralPath (Join-Path $root "addons\yiye_widget\yiye_widget.aar"))) {
        throw "Widget plugin AAR is missing. Run tools\build_widget_plugin.ps1 first."
    }
}

Write-Host "Exporting signed Android release APK..."
Write-Host "  Godot    : $GodotExe"
Write-Host "  Keystore : $ksPath (alias: $($props['keyAlias']))"
Write-Host "  Version  : $version"
Write-Host "  Output   : $Output"

& $GodotExe --headless --path $root --export-release "Android" $Output
if ($LASTEXITCODE -ne 0) {
    throw "Godot export failed with exit code $LASTEXITCODE."
}
if (-not (Test-Path -LiteralPath $Output)) {
    throw "Export finished but no APK was written to $Output."
}
$apk = Get-Item -LiteralPath $Output
Write-Host ("Release APK ready: {0} ({1:N0} bytes)" -f $apk.FullName, $apk.Length)
