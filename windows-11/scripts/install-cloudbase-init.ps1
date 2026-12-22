$ErrorActionPreference = 'Stop'

# VERIFY: Cloudbase-Init 1.1.9 release asset URL (cloudbase/cloudbase-init GitHub release).
$url = 'https://github.com/cloudbase/cloudbase-init/releases/download/1.1.9/CloudbaseInitSetup_1_1_9_x64.msi'
$msi = Join-Path $env:TEMP 'CloudbaseInitSetup_1_1_9_x64.msi'

Invoke-WebRequest -Uri $url -OutFile $msi -UseBasicParsing
$process = Start-Process msiexec.exe -Wait -PassThru -ArgumentList "/i `"$msi`" /qn /norestart /l*v `"$env:TEMP\cloudbase-init-install.log`""
if ($process.ExitCode -notin 0, 3010) {
  throw "Cloudbase-Init install failed with exit code $($process.ExitCode)"
}
Remove-Item $msi -Force -ErrorAction SilentlyContinue

# VERIFY: metadata_services class names for ConfigDrive / NoCloud (Cloudbase-Init config keys).
$metadataServices = 'cloudbaseinit.metadata.services.configdrive.ConfigDriveService,cloudbaseinit.metadata.services.nocloudservice.NoCloudConfigDriveService'
$confDir = Join-Path $env:ProgramFiles 'Cloudbase Solutions\Cloudbase-Init\conf'
foreach ($name in @('cloudbase-init.conf', 'cloudbase-init-unattend.conf')) {
  $path = Join-Path $confDir $name
  if (-not (Test-Path $path)) { throw "Cloudbase-Init config not found: $path" }
  $content = Get-Content -Path $path -Raw
  if ($content -match '(?m)^metadata_services\s*=') {
    $content = $content -replace '(?m)^metadata_services\s*=.*$', "metadata_services=$metadataServices"
  } else {
    $content = $content.TrimEnd() + "`nmetadata_services=$metadataServices`n"
  }
  Set-Content -Path $path -Value $content -Encoding ASCII
}
