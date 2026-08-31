param(
  [Parameter(Mandatory=$true)][ValidatePattern('^[a-zA-Z0-9][a-zA-Z0-9.-]*$')][string]$LinuxHost,
  [Parameter(Mandatory=$true)][ValidatePattern('^[a-zA-Z0-9_][a-zA-Z0-9_.-]*$')][string]$LinuxUser
)
$ErrorActionPreference = 'Stop'
$ssh = (Get-Command ssh -ErrorAction Stop).Source
Write-Host "Connecting to ${LinuxUser}@${LinuxHost}"
Write-Host 'Keep this window open. No output after authentication normally means the tunnel is running.'
Write-Host 'ClipBridge server: http://127.0.0.1:8787'
Write-Host 'On first connection, compare the displayed fingerprint with this command on Linux:'
Write-Host 'ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub'
& $ssh -N -T -o StrictHostKeyChecking=ask -o ExitOnForwardFailure=yes -o ServerAliveInterval=30 -o ServerAliveCountMax=3 -L 127.0.0.1:8787:127.0.0.1:8787 "${LinuxUser}@${LinuxHost}"
if ($LASTEXITCODE -ne 0) { throw "SSH tunnel exited with code $LASTEXITCODE. Check the error above." }
