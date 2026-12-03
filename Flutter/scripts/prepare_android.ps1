param([switch]$Offline)

$ErrorActionPreference = 'Stop'
$previousWindowsFlag = $env:FLUTTER_WINDOWS
$previousLinuxFlag = $env:FLUTTER_LINUX
Push-Location (Split-Path $PSScriptRoot -Parent)
try {
  # Android plugin registration must complete even when this Windows account
  # cannot create the symlinks needed only by the desktop runners.
  $env:FLUTTER_WINDOWS = 'false'
  $env:FLUTTER_LINUX = 'false'
  $pubArguments = @('pub', 'get')
  if ($Offline) { $pubArguments += '--offline' }
  & flutter @pubArguments
  if ($LASTEXITCODE -ne 0) { throw 'La préparation Android a échoué.' }
  $registrant = Get-Content -LiteralPath 'android/app/src/main/java/io/flutter/plugins/GeneratedPluginRegistrant.java' -Raw
  foreach ($requiredPlugin in @('FlutterSecureStoragePlugin','GoogleMobileAdsPlugin','UrlLauncherPlugin')) {
    if ($registrant -notmatch [regex]::Escape($requiredPlugin)) {
      throw "Plugin Android non enregistré : $requiredPlugin. Ne distribuez pas ce build."
    }
  }
  Write-Output 'Plugins Android régénérés : stockage sécurisé, publicités et liens.'
} finally {
  $env:FLUTTER_WINDOWS = $previousWindowsFlag
  $env:FLUTTER_LINUX = $previousLinuxFlag
  Pop-Location
}
