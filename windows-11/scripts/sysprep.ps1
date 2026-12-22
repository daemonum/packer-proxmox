$ErrorActionPreference = 'Stop'

$username = $env:PACKER_USER
if (-not $username) { $username = 'packer' }

# Cached answer files contain the plain-text build password.
Remove-Item (Join-Path $env:SystemRoot 'Panther\unattend*.xml') -Force -ErrorAction SilentlyContinue

# Runs as SYSTEM on each clone's first boot; reverts build-only access and deletes itself.
# VERIFY: SetupComplete.cmd runs as SYSTEM before Cloudbase-Init's first-boot user setup and before the sign-in screen.
$setupComplete = @'
@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Set-Item WSMan:\localhost\Service\AllowUnencrypted -Value $false -ErrorAction SilentlyContinue; Set-Item WSMan:\localhost\Service\Auth\Basic -Value $false -ErrorAction SilentlyContinue; Stop-Service winrm -Force -ErrorAction SilentlyContinue; Set-Service winrm -StartupType Disabled -ErrorAction SilentlyContinue"
netsh advfirewall firewall delete rule name="Packer WinRM" >nul 2>&1
netsh advfirewall firewall delete rule name=all dir=in protocol=tcp localport=5985 >nul 2>&1
winrm delete winrm/config/Listener?Address=*+Transport=HTTP >nul 2>&1
reg delete "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System" /v LocalAccountTokenFilterPolicy /f >nul 2>&1
net user @USER@ /delete >nul 2>&1
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Get-CimInstance Win32_UserProfile | Where-Object { $_.LocalPath -like '*\@USER@' } | Remove-CimInstance -Force -ErrorAction SilentlyContinue"
rd /s /q "C:\Users\@USER@" >nul 2>&1
reg add "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon" /v AutoAdminLogon /t REG_SZ /d 0 /f >nul 2>&1
reg delete "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon" /v DefaultPassword /f >nul 2>&1
reg delete "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon" /v DefaultUserName /f >nul 2>&1
del /f /q "C:\Windows\Panther\unattend*.xml" >nul 2>&1
(goto) 2>nul & del "%~f0"
'@
$setupComplete = $setupComplete.Replace('@USER@', $username).Replace("`n", "`r`n")
$scriptsDir = Join-Path $env:SystemRoot 'Setup\Scripts'
New-Item -Path $scriptsDir -ItemType Directory -Force | Out-Null
Set-Content -Path (Join-Path $scriptsDir 'SetupComplete.cmd') -Value $setupComplete -Encoding ASCII

$unattend = Join-Path $env:ProgramFiles 'Cloudbase Solutions\Cloudbase-Init\conf\unattend.xml'
if (-not (Test-Path $unattend)) { throw "Cloudbase-Init unattend not found: $unattend" }

# Apps installed only for the build user block generalize; drop those not provisioned for all users. Log and continue.
$provisioned = @(Get-AppxProvisionedPackage -Online | ForEach-Object { $_.DisplayName })
$removed = 0
$failed = 0
Get-AppxPackage -AllUsers | Where-Object {
  $_.Name -notin $provisioned -and -not $_.IsFramework -and -not $_.NonRemovable -and $_.SignatureKind -ne 'System'
} | ForEach-Object {
  $package = $_
  try {
    Remove-AppxPackage -Package $package.PackageFullName -AllUsers -ErrorAction Stop
    $removed++
  } catch {
    $failed++
    Write-Warning "Appx cleanup: failed to remove $($package.PackageFullName): $_"
  }
}
Write-Output "Appx cleanup: removed $removed packages, $failed failed"

# Generalize and exit; Packer's proxmox builder shuts the VM down once this returns.
# VERIFY: Packer's proxmox builder shuts the VM down cleanly after sysprep /quit.
$sysprep = Join-Path $env:SystemRoot 'System32\Sysprep\sysprep.exe'
$stagedUnattend = Join-Path $env:SystemRoot 'Temp\cbi-unattend.xml'
Copy-Item -Path $unattend -Destination $stagedUnattend -Force
$sysprepArgs = '/generalize /oobe /quit /quiet /unattend:C:\Windows\Temp\cbi-unattend.xml'
Write-Output "Sysprep command: `"$sysprep`" $sysprepArgs"
$process = Start-Process -FilePath $sysprep -ArgumentList $sysprepArgs -PassThru
Wait-Process -Id $process.Id -Timeout 1800 -ErrorAction SilentlyContinue
$timedOut = -not $process.HasExited
if ($timedOut) {
  Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue
}

$state = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Setup\State').ImageState
if ($timedOut -or $state -ne 'IMAGE_STATE_GENERALIZE_RESEAL_TO_OOBE') {
  $panther = Join-Path $env:SystemRoot 'System32\Sysprep\Panther'
  $setuperr = Join-Path $panther 'setuperr.log'
  if (Test-Path $setuperr) {
    Write-Output '== Last 60 lines of setuperr.log =='
    Get-Content $setuperr -Tail 60 | Write-Output
  } else {
    Write-Output "setuperr.log not found: $setuperr"
  }
  $setupact = Join-Path $panther 'setupact.log'
  if (Test-Path $setupact) {
    Write-Output '== Error lines from setupact.log =='
    Get-Content $setupact | Where-Object { $_ -match 'Error' } | Write-Output
  } else {
    Write-Output "setupact.log not found: $setupact"
  }
  $reason = if ($timedOut) { 'timed out after 30 minutes' } else { "exit code $($process.ExitCode), ImageState $state" }
  throw "Sysprep failed: $reason"
}
