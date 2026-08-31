param(
  [Parameter(Mandatory=$true)][string]$Archive,
  [Parameter(Mandatory=$true)][ValidatePattern('^[a-fA-F0-9]{64}$')][string]$ExpectedSha256,
  [Parameter(Mandatory=$true)][string]$Commit
)
$ErrorActionPreference = 'Stop'
$destination = 'D:\Application\ClipBridge'
$archivePath = (Resolve-Path -LiteralPath $Archive).Path
if ((Get-FileHash -LiteralPath $archivePath -Algorithm SHA256).Hash -ne $ExpectedSha256) {
  throw 'Artifact SHA256 mismatch.'
}
if (Test-Path -LiteralPath $destination) {
  if (Get-ChildItem -LiteralPath $destination -Force | Select-Object -First 1) {
    throw 'Installation directory is not empty; refusing to overwrite existing files.'
  }
}
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = [IO.Compression.ZipFile]::OpenRead($archivePath)
try {
  foreach ($entry in $zip.Entries) {
    $entryPath = [IO.Path]::GetFullPath((Join-Path $destination $entry.FullName))
    if (-not $entryPath.StartsWith($destination + '\', [StringComparison]::OrdinalIgnoreCase)) {
      throw 'Unsafe ZIP entry path.'
    }
  }
} finally { $zip.Dispose() }
New-Item -ItemType Directory -Path $destination -Force | Out-Null
Expand-Archive -LiteralPath $archivePath -DestinationPath $destination
foreach ($required in @('clipbridge.exe', 'flutter_windows.dll', 'data\icudtl.dat', 'data\app.so')) {
  if (-not (Test-Path -LiteralPath (Join-Path $destination $required))) {
    throw "Missing application component: $required"
  }
}
@{
  repository = 'https://github.com/chenxixianming/ClipBridge'
  commit = $Commit
  artifactSha256 = $ExpectedSha256
  installedAt = (Get-Date).ToString('o')
} | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $destination 'installation.json') -Encoding utf8
Write-Output "Installed ClipBridge to $destination"
