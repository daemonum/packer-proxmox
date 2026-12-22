$ErrorActionPreference = 'Stop'

$virtioRoot = Get-PSDrive -PSProvider FileSystem |
  Where-Object { Test-Path (Join-Path $_.Root 'virtio-win-gt-x64.msi') } |
  Select-Object -First 1 -ExpandProperty Root
if (-not $virtioRoot) {
  throw 'VirtIO ISO with virtio-win-gt-x64.msi not found on any drive'
}

foreach ($msi in @('virtio-win-gt-x64.msi', 'guest-agent\qemu-ga-x86_64.msi')) {
  $process = Start-Process msiexec.exe -Wait -PassThru -ArgumentList "/i `"$virtioRoot$msi`" /qn /norestart"
  if ($process.ExitCode -notin 0, 3010) {
    throw "msiexec failed for $msi with exit code $($process.ExitCode)"
  }
}
