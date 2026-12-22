build {
  sources = ["source.proxmox-iso.windows-11"]

  # rgl windows-update installs updates and restarts the guest as needed.
  # VERIFY: pinned plugin version and option names (search_criteria, filters, timeout).
  provisioner "windows-update" {
    search_criteria = "IsInstalled=0"
    filters = [
      "exclude:$_.Title -like '*Preview*'",
      "include:$true"
    ]
    timeout = "4h"
  }

  provisioner "powershell" {
    script = "scripts/install-cloudbase-init.ps1"
  }

  # VERIFY: Packer's proxmox builder shuts the VM down cleanly after sysprep /quit.
  # sysprep runs synchronously to /quit and Packer's proxmox builder shuts the VM down.
  provisioner "powershell" {
    script           = "scripts/sysprep.ps1"
    environment_vars = ["PACKER_USER=${var.winrm_username}"]
  }
}
