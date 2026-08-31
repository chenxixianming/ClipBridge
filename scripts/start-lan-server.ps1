param([switch]$NoPause)
$ErrorActionPreference = 'Stop'
$sid = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$mutex = [System.Threading.Mutex]::new($false, "Local\ClipBridgeLAN-$sid")
$held = $false
$serverProcess = $null
try {
    try { $held = $mutex.WaitOne(0) } catch [System.Threading.AbandonedMutexException] { $held = $true }
    if (-not $held) { throw 'A LAN server is already running for this user.' }
    $dataDir = Join-Path $env:LOCALAPPDATA 'ClipBridgeLAN'
    New-Item -ItemType Directory -Force -Path $dataDir | Out-Null
    # Windows does not enforce Go's Unix 0600 mode. Restrict the directory ACL
    # explicitly so newly created database files inherit the same protection.
    $acl = [System.Security.AccessControl.DirectorySecurity]::new()
    $identity = [System.Security.Principal.WindowsIdentity]::GetCurrent().User
    $system = [System.Security.Principal.SecurityIdentifier]::new('S-1-5-18')
    $acl.SetOwner($identity)
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($principal in @($identity, $system)) {
        $rule = [System.Security.AccessControl.FileSystemAccessRule]::new($principal, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow')
        $acl.AddAccessRule($rule)
    }
    # Use the filesystem API directly: a PowerShell 5 child can inherit a
    # PowerShell 7 module path, which breaks Security module autoloading.
    $directory = [System.IO.DirectoryInfo]::new($dataDir)
    if ($PSVersionTable.PSEdition -eq 'Desktop') {
        $directory.SetAccessControl($acl)
    } else {
        [System.IO.FileSystemAclExtensions]::SetAccessControl($directory, $acl)
    }
    $env:CLIPBRIDGE_DB = Join-Path $dataDir 'clipbridge.json'
    $env:CLIPBRIDGE_ADDR = '0.0.0.0:8788'
    if ($env:CLIPBRIDGE_LAN_ADDR) { $env:CLIPBRIDGE_ADDR = $env:CLIPBRIDGE_LAN_ADDR }
    $env:CLIPBRIDGE_REGISTRATION = 'open'
    if ($env:CLIPBRIDGE_LAN_REGISTRATION) { $env:CLIPBRIDGE_REGISTRATION = $env:CLIPBRIDGE_LAN_REGISTRATION }
    $env:CLIPBRIDGE_LAN_ONLY = 'true'
    Write-Host "ClipBridge LAN server: $env:CLIPBRIDGE_ADDR"
    Write-Host "Database: $env:CLIPBRIDGE_DB"
    Write-Host 'Private LAN only. Do not configure port forwarding or a public tunnel. Close this window to stop.'
    # Start directly so Windows PowerShell 5.1 does not treat the server's
    # normal stderr log messages as terminating PowerShell errors.
    $serverProcess = Start-Process -FilePath (Join-Path $PSScriptRoot 'clipbridge-server.exe') -NoNewWindow -PassThru
    $serverProcess.WaitForExit()
    if ($serverProcess.ExitCode -ne 0) { throw "Server exited: $($serverProcess.ExitCode)" }
} catch {
    Write-Host ($_.Exception.ToString()) -ForegroundColor Red
    if (-not $NoPause) { Read-Host 'Press Enter to close' }
    exit 1
} finally {
    if ($serverProcess -and -not $serverProcess.HasExited) {
        $serverProcess.Kill()
        $serverProcess.WaitForExit()
    }
    if ($held) { $mutex.ReleaseMutex() }
    $mutex.Dispose()
}
