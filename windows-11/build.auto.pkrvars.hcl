boot_wait           = "3s"
node                = "bael"
vm_id               = 9003
os                  = "win11"
cpu                 = 4
cpu_type            = "host"
memory              = "8192"
vm_os_name          = "windows"
vm_os_version       = "11"
iso_file            = "local:iso/Windows11_Client_x64_en-us_26300_9457.iso"
iso_checksum        = "sha256:BD4307DF32BC8AF33B39CCECB1174AEB345386630F89A2B86C7A4E36B55EA650"
virtio_iso_file     = "local:iso/virtio-win.iso"
virtio_iso_checksum = "sha256:303f7ae40dad495d6ae474fdc571df58958a4dbc5c37a522d80f9a203867949d"
iso_storage         = "local"
unmount             = true
vm_cloudinit        = true
bios                = "ovmf"
machine             = "q35"
disk_size           = "64G"
disk_storage        = "local-zfs"
disk_format         = "raw"
disk_type           = "scsi"
scsi_controller     = "virtio-scsi-single"
network_model       = "virtio"
network_bridge      = "vmbr0"
network_firewall    = "false"
# VERIFY: boot_command timing against this ISO (boot_wait 3s plus repeated spacebars).
boot_command = [
  "<spacebar><wait1>",
  "<spacebar><wait1>",
  "<spacebar><wait1>",
  "<spacebar><wait1>",
  "<spacebar><wait1>",
]
