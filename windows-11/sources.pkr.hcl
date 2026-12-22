source "proxmox-iso" "windows-11" {
  communicator             = local.communicator
  winrm_username           = local.winrm_username
  winrm_password           = local.winrm_password
  winrm_timeout            = local.winrm_timeout
  proxmox_url              = local.proxmox_url
  username                 = local.proxmox_id
  token                    = local.proxmox_secret
  node                     = var.node
  vm_id                    = var.vm_id
  vm_name                  = local.vm_name
  template_name            = local.vm_name
  template_description     = local.build_description
  os                       = var.os
  cores                    = var.cpu
  cpu_type                 = var.cpu_type
  memory                   = var.memory
  insecure_skip_tls_verify = true
  boot_command             = var.boot_command
  boot_wait                = var.boot_wait
  cloud_init               = var.vm_cloudinit
  cloud_init_storage_pool  = var.disk_storage

  boot_iso {
    iso_file         = var.iso_file
    iso_checksum     = var.iso_checksum
    iso_storage_pool = var.iso_storage
    unmount          = var.unmount
  }

  additional_iso_files {
    type             = "sata"
    iso_file         = var.virtio_iso_file
    iso_checksum     = var.virtio_iso_checksum
    iso_storage_pool = var.iso_storage
    unmount          = var.unmount
  }

  # Packer builds this CD with xorriso/mkisofs/hdiutil/oscdimg; plugin 1.2.3 takes cd_content inside additional_iso_files.
  additional_iso_files {
    type             = "sata"
    iso_storage_pool = var.iso_storage
    cd_content = {
      "autounattend.xml" = local.autounattend_content
    }
    cd_label = "OEM"
    unmount  = true
  }

  bios    = var.bios
  machine = var.machine

  efi_config {
    efi_storage_pool  = var.disk_storage
    pre_enrolled_keys = true
  }

  tpm_config {
    tpm_storage_pool = var.disk_storage
    tpm_version      = "v2.0"
  }

  scsi_controller = var.scsi_controller

  disks {
    disk_size    = var.disk_size
    storage_pool = var.disk_storage
    format       = var.disk_format
    type         = var.disk_type
  }

  network_adapters {
    model    = var.network_model
    bridge   = var.network_bridge
    firewall = var.network_firewall
  }
}
