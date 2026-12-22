build {
  sources = ["source.proxmox-iso.windows-11"]

  provisioner "powershell" {
    script = "scripts/install-guest-tools.ps1"
  }

  # rgl windows-update installs updates and restarts the guest as needed.
  # VERIFY: pinned plugin version and option names (search_criteria, filters, timeout).
  provisioner "windows-update" {
    search_criteria = "IsInstalled=0"
    filters = [
      "exclude:$_.Title -like '*Preview*'",
      "include:$true"
    ]
    timeout = "2h"
  }

  provisioner "powershell" {
    script = "scripts/install-cloudbase-init.ps1"
  }

  # shell + expect_disconnect: sysprep shuts the VM down, dropping the WinRM session.
  provisioner "shell" {
    script            = "scripts/sysprep.ps1"
    expect_disconnect = true
    skip_clean        = true
    execute_command   = "powershell -ExecutionPolicy Bypass -File \"{{ .Path }}\""
  }
}
