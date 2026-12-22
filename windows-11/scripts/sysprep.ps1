$ErrorActionPreference = 'Stop'

$username = $env:USERNAME
if (-not $username) { $username = 'packer' }

# Remove the temporary build account and its profile.
# VERIFY: removing the account the active WinRM session runs as; profile cleanup may fail while loaded.
Remove-LocalUser -Name $username -ErrorAction SilentlyContinue
Get-CimInstance Win32_UserProfile |
  Where-Object { $_.LocalPath -like "*\$username" } |
  Remove-CimInstance -ErrorAction SilentlyContinue
Remove-Item (Join-Path $env:SystemDrive "Users\$username") -Recurse -Force -ErrorAction SilentlyContinue

# Remove the WinRM HTTP listener created for the build.
# VERIFY: deleting the listener before sysprep must not drop the Packer WinRM session; expect_disconnect handles the shutdown.
winrm delete winrm/config/Listener?Address=*+Transport=HTTP 2>$null | Out-Null

$unattend = Join-Path $env:ProgramFiles 'Cloudbase Solutions\Cloudbase-Init\conf\unattend.xml'
if (-not (Test-Path $unattend)) { throw "Cloudbase-Init unattend not found: $unattend" }

# Generalize and shut down so Packer can convert the VM to a template.
$unattendArg = '/unattend:"' + $unattend + '"'
& "$env:SystemRoot\System32\Sysprep\sysprep.exe" /generalize /oobe /shutdown $unattendArg
