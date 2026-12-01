param([string]$BackendProject = '', [switch]$Offline)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$geoFlutterRoot = Split-Path $PSScriptRoot -Parent
if ($BackendProject -eq '') {
    $BackendProject = Join-Path (Split-Path $geoFlutterRoot -Parent) 'geo_capture_backend/GeoCapture.Api/GeoCapture.Api.csproj'
}
if (!(Test-Path -LiteralPath $BackendProject)) { throw 'Backend project not found. Run with -BackendProject followed by the path to GeoCapture.Api.csproj.' }
$geoApiFolder = Split-Path (Resolve-Path -LiteralPath $BackendProject).Path -Parent
$geoWebRoot = Join-Path $geoApiFolder 'wwwroot'
Push-Location $geoFlutterRoot
try {
    if ($Offline) { & flutter pub get --offline } else { & flutter pub get }
    if ($LASTEXITCODE -ne 0) { throw 'flutter pub get failed.' }
    & flutter build web --release --no-pub
    if ($LASTEXITCODE -ne 0) { throw 'Flutter web build failed.' }
    New-Item -ItemType Directory -Force -Path $geoWebRoot | Out-Null
    Copy-Item -Path (Join-Path $geoFlutterRoot 'build/web/*') -Destination $geoWebRoot -Recurse -Force
    Write-Host "Web build copied to: $geoWebRoot"
    Write-Host 'Commit the wwwroot web files in the backend repository before deploying.'
} finally { Pop-Location }