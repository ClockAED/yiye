# Build the Android home screen widget plugin (release AAR) and copy it to
# addons\yiye_widget\yiye_widget.aar so Godot's Android exporter can bundle it.
#
# Usage:
#   powershell -ExecutionPolicy Bypass -File tools\build_widget_plugin.ps1
#   powershell -ExecutionPolicy Bypass -File tools\build_widget_plugin.ps1 -Clean
param(
    [switch]$Clean
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$projectDir = Join-Path $root "native\android_widget"
$gradlew = Join-Path $projectDir "gradlew.bat"
$aarSource = Join-Path $projectDir "build\outputs\aar\yiye_widget-release.aar"
$aarTargetDir = Join-Path $root "addons\yiye_widget"
$aarTarget = Join-Path $aarTargetDir "yiye_widget.aar"

# Android SDK / JDK: keep existing environment, otherwise fall back to local defaults.
if (-not $env:ANDROID_HOME -and -not $env:ANDROID_SDK_ROOT) {
    $sdk = "C:\Users\ZhaoQinpan\AppData\Local\Android\Sdk"
    if (Test-Path -LiteralPath $sdk) { $env:ANDROID_HOME = $sdk; $env:ANDROID_SDK_ROOT = $sdk }
}
if (-not $env:ANDROID_HOME -and -not $env:ANDROID_SDK_ROOT) {
    throw "ANDROID_HOME / ANDROID_SDK_ROOT is not set and no local Android SDK was found."
}
if (-not $env:JAVA_HOME) {
    $jdk = "C:\Users\ZhaoQinpan\Desktop\Tools\Java\jdk17.0.21_1"
    if (Test-Path -LiteralPath $jdk) { $env:JAVA_HOME = $jdk }
}
if (-not $env:JAVA_HOME) {
    throw "JAVA_HOME is not set and no local JDK 17 was found."
}

$godotLib = Join-Path $root "android\build\libs\release\godot-lib.template_release.aar"
if (-not (Test-Path -LiteralPath $godotLib)) {
    throw "Godot Android build template is missing: $godotLib. In Godot use Project > Install Android Build Template first."
}

$tasks = @("assembleRelease")
if ($Clean) { $tasks = @("clean") + $tasks }

Write-Host "Building Yiye widget plugin AAR..."
& $gradlew -p $projectDir @tasks
if ($LASTEXITCODE -ne 0) {
    throw "Gradle build failed with exit code $LASTEXITCODE."
}
if (-not (Test-Path -LiteralPath $aarSource)) {
    throw "Gradle finished but the AAR was not found at $aarSource"
}
if (-not (Test-Path -LiteralPath $aarTargetDir)) { New-Item -ItemType Directory -Force -Path $aarTargetDir | Out-Null }
Copy-Item -LiteralPath $aarSource -Destination $aarTarget -Force
$aar = Get-Item -LiteralPath $aarTarget
Write-Host ("Widget plugin ready: {0} ({1:N0} bytes)" -f $aar.FullName, $aar.Length)
