$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$geoFlutterRoot = Split-Path $PSScriptRoot -Parent
$geoSigning = Join-Path $geoFlutterRoot 'signing'
$geoKeyFile = Join-Path $geoSigning 'geocapture-upload.jks'
if (Test-Path $geoKeyFile) { throw 'The signing key already exists. Keep using it for future updates.' }
$geoCandidates = @()
$geoCommand = Get-Command keytool -ErrorAction SilentlyContinue
if ($geoCommand) { $geoCandidates += $geoCommand.Source }
if ($env:JAVA_HOME) { $geoCandidates += Join-Path $env:JAVA_HOME 'bin/keytool.exe' }
if ($env:ProgramFiles) { $geoCandidates += Join-Path $env:ProgramFiles 'Android/Android Studio/jbr/bin/keytool.exe' }
$geoKeyTool = $geoCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
if (!$geoKeyTool) { throw 'keytool was not found. Set JAVA_HOME to the Java installation shown by flutter doctor -v, then run again.' }
New-Item -ItemType Directory -Force -Path $geoSigning | Out-Null
& $geoKeyTool -genkeypair -v -keystore $geoKeyFile -storetype JKS -keyalg RSA -keysize 3072 -validity 10000 -alias geocapture
if ($LASTEXITCODE -ne 0) { throw 'Signing key creation failed.' }
Write-Host 'Key created. Keep this key and its password: future APK updates must use the same key.'
Write-Host 'Fill android/key.properties using the example in the guide.'