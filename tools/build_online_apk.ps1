param([string]$ConfigFile = '')
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$geoFlutterRoot = Split-Path $PSScriptRoot -Parent
. (Join-Path $PSScriptRoot 'online_tools.ps1')
if ($ConfigFile -eq '') { $ConfigFile = Join-Path $geoFlutterRoot 'config/production.json' }
$geoOrigin = Read-GeoOnlineConfig $ConfigFile
$geoConfigPath = (Resolve-Path -LiteralPath $ConfigFile).Path
$geoManifest = Join-Path $geoFlutterRoot 'android/app/src/main/AndroidManifest.xml'
if (!(Test-Path $geoManifest)) { throw 'The Android project is missing.' }
[xml]$geoAndroid = Get-Content -Raw $geoManifest
$geoHasInternet = @($geoAndroid.manifest.'uses-permission') | Where-Object { $_.GetAttribute('name', 'http://schemas.android.com/apk/res/android') -eq 'android.permission.INTERNET' }
if (!$geoHasInternet) { throw 'Add android.permission.INTERNET to android/app/src/main/AndroidManifest.xml as shown in the guide.' }
if (!(Test-Path (Join-Path $geoFlutterRoot 'android/key.properties'))) { throw 'Configure the release signing key and android/key.properties first.' }
Write-Host "Checking backend: $geoOrigin/health/ready"
$geoReady = Invoke-RestMethod -Uri "$geoOrigin/health/ready" -TimeoutSec 90
if ($geoReady.status -ne 'ok') { throw 'The online backend is not ready.' }
Push-Location $geoFlutterRoot
try {
    & flutter pub get
    if ($LASTEXITCODE -ne 0) { throw 'flutter pub get failed.' }
    & flutter build apk --release --no-pub "--dart-define-from-file=$geoConfigPath"
    if ($LASTEXITCODE -ne 0) { throw 'APK build failed.' }
    Write-Host 'APK ready: build/app/outputs/flutter-apk/app-release.apk'
    Write-Host 'Install this APK on the phone. The PC and USB cable are not needed to run it.'
} finally { Pop-Location }