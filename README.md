# packer-proxmox

Packer builds of baseline-hardened, cloud-init ready Proxmox VM templates.

[![Packer](https://img.shields.io/badge/Packer-1.16-02A8EF?logo=packer&logoColor=white)](https://www.packer.io/)
[![AlmaLinux 10](https://img.shields.io/badge/AlmaLinux-10-b1352c?logo=almalinux&logoColor=white)](https://almalinux.org/)
[![Arch Linux](https://img.shields.io/badge/Arch_Linux-rolling-1793D1?logo=archlinux&logoColor=white)](https://archlinux.org/)
[![proxmox plugin](https://img.shields.io/badge/hashicorp%2Fproxmox-1.2.3-blueviolet)](https://github.com/hashicorp/packer-plugin-proxmox)

## Build flow

```mermaid
flowchart LR
    ISO["ISO on Proxmox storage<br/>(local:iso)"] --> INSTALL["Unattended install<br/>(kickstart / install.sh over Packer HTTP)"]
    INSTALL --> PROV["SSH provisioners<br/>cleanup, then hardening"]
    PROV --> OFF["poweroff"]
    OFF --> TPL["Proxmox template"]
    TPL --> CLONE["Clone + cloud-init"]
```

## Templates

| Folder | OS | vm_id | Firmware | Disk | Install method | Notable packages |
| --- | --- | --- | --- | --- | --- | --- |
| `almalinux-10/` | AlmaLinux 10.1 (minimal) | 9001 | OVMF / q35 (UEFI, no pre-enrolled keys) | 30G raw virtio on `local-zfs` | Kickstart served at `/ks.cfg` via Packer `http_content`, booted with `inst.ks=...` | cloud-init, cloud-utils-growpart, qemu-guest-agent, audit, chrony, EPEL + htop, plus vim, git, jq, tcpdump, lsof, nfs-utils |
| `archlinux-2026-03-01/` | Arch Linux (vars build 2026.06.01) | 9002 | OVMF / q35 (UEFI, no pre-enrolled keys) | 30G raw virtio on `local-zfs` | `install.sh` served at `/install.sh`, fetched and run from the live ISO via `boot_command` | cloud-init, cloud-guest-utils, qemu-guest-agent, firewalld, reflector, plus vim, git, jq, htop, tcpdump, lsof, nfs-utils |
| `windows-11/` | Windows 11 Pro (Client x64) | 9003 | OVMF / q35 (UEFI, pre-enrolled keys, TPM 2.0) | 64G raw scsi on `local-zfs` (virtio-scsi-single) | `autounattend.xml` rendered by Packer into an extra CD (`cd_content` in `additional_iso_files`), with the VirtIO ISO attached as another extra ISO | VirtIO guest tools and QEMU guest agent installed during `autounattend.xml` `FirstLogonCommands`, Cloudbase-Init, latest Windows updates via the rgl `windows-update` provisioner (4h timeout) |

The AlmaLinux and Arch Linux templates use 2 cores (`cpu_type = host`), 2048 MB RAM, virtio networking on `vmbr0` with firewall disabled, and cloud-init (`cloud_init = true`). The guest timezone is `America/Chicago` (Alma kickstart timezone, hardware clock in UTC; Arch `TIMEZONE` default in `install.sh`).

The Windows 11 template uses 4 cores (`cpu_type = host`), 8192 MB RAM, a 64G scsi disk on `local-zfs` with `scsi_controller = "virtio-scsi-single"`, virtio networking on `vmbr0` with firewall disabled, TPM 2.0, OVMF with pre-enrolled keys, and cloud-init on `local-zfs`; see Windows notes below.

## Windows notes

- **Activation**: each clone must be activated with your own Windows 11 Pro key. The build only installs the Microsoft KMS client setup key (`W269N-WFGWX-YVC9B-4J6C9-T83GX`, from the [Microsoft KMS client activation keys](https://learn.microsoft.com/en-us/windows-server/get-started/kms-client-activation-keys) page) so Setup installs Windows 11 Pro; it does not activate Windows.
- **Build time**: the rgl `windows-update` provisioner installs updates and restarts the VM as needed (timeout raised to 4h), so a build takes 1-2 hours.
- **Cloudbase-Init**: installed from its official GitHub release MSI (versioned 1.1.9 URL, SHA256 checked with `Get-FileHash`) and configured with `metadata_services` for ConfigDrive/NoCloud in both configs and an explicit `plugins` list in `cloudbase-init.conf` that omits the WinRM listener and WinRM certificate plugins, since WinRM is disabled on clones (the unattend config keeps its default plugin list). On the first boot of a clone it sets hostname, password, network and SSH keys from the Proxmox Cloud-Init tab; the user name mapping is not checked.
- **Temporary build access**: `autounattend.xml` creates a temporary local admin `packer` via `oobeSystem` `LocalAccounts` plus `AutoLogon` (password from the sensitive `winrm_password` variable, default `packer`). In `FirstLogonCommands` it installs the VirtIO guest tools and QEMU guest agent from the VirtIO CD (so Packer can find the VM IP before WinRM connects) and configures WinRM over HTTP with Basic auth, `AllowUnencrypted`, and a 5985 firewall rule. `scripts/sysprep.ps1` deletes the cached `C:\Windows\Panther\unattend*.xml` answer file (which holds the plain-text build password), removes Appx packages not provisioned for all users (excluding framework, non-removable and `SignatureKind` System packages, and reporting how many were removed or failed), writes `C:\Windows\Setup\Scripts\SetupComplete.cmd`, copies the Cloudbase-Init unattend to `C:\Windows\Temp\cbi-unattend.xml` (a path without spaces) and runs `sysprep /generalize /oobe /quit /quiet /unattend:C:\Windows\Temp\cbi-unattend.xml`, waiting at most 30 minutes (stopping it on timeout), then checks `ImageState` is `IMAGE_STATE_GENERALIZE_RESEAL_TO_OOBE` and dumps `setuperr.log` and `setupact.log` errors before failing if sysprep times out or the state is wrong; Packer's proxmox builder then shuts the VM down for template conversion.
- **Clone first boot cleanup**: `SetupComplete.cmd` runs as SYSTEM on each clone's first boot, then deletes itself. It resets WinRM `AllowUnencrypted` and Basic auth to false, disables and stops the WinRM service, removes the WinRM firewall rules and HTTP listener added for the build, resets `LocalAccountTokenFilterPolicy`, deletes the `packer` user and its profile, and disables AutoLogon (clears `DefaultPassword`/`DefaultUserName`). The template still contains the packer account, build WinRM settings and AutoLogon registry values; each clone removes them once, as SYSTEM, at the end of its first-boot setup, before the sign-in screen.
- **Drivers**: VirtIO storage, network and serial drivers (`vioscsi`, `NetKVM`, `viostor`, `vioserial`) are loaded in the `windowsPE` pass from the VirtIO CD at `<drive>\<driver>\w11\amd64`, trying drive letters `D:`, `E:` and `F:`.
- **Answer file**: UEFI GPT layout on disk 0, image name `Windows 11 Pro`, en-US locale (`Microsoft-Windows-International-Core` in `oobeSystem`), OOBE screens hidden (no deprecated `SkipMachineOOBE`/`SkipUserOOBE`), BitLocker device encryption disabled via `PreventDeviceEncryption` in `specialize` so it does not break sysprep, automatic Store app updates disabled (`WindowsStore\AutoDownload = 2` in `specialize`), WinRM over HTTP with Basic auth and `AllowUnencrypted` for the build only.

## Hardening and image hygiene

The following applies to the AlmaLinux and Arch Linux builds; Windows 11 cleanup and sysprep are described in Windows notes.

| Step | Where | Why |
| --- | --- | --- |
| `cloud-init clean --logs --seed` (Alma also removes `/var/lib/cloud/*`) | Both builds | Image boots as a fresh instance; no stale instance data |
| `truncate -s 0 /etc/machine-id` (Arch also removes `/var/lib/dbus/machine-id`) | Both builds | Every clone gets its own machine identity |
| Persistent-net udev rule removal | Alma build | Avoids stale NIC naming on clones |
| Log cleanup (`audit.log`, `btmp`, `wtmp`, `lastlog`, plus boot/dnf/yum/messages/secure etc.) | Alma build | Smaller image, no build-time logs leaking data |
| Log cleanup (`btmp`, `wtmp`, `lastlog`) | Arch build | Smaller image, no build-time logs leaking data |
| `/var/log/pacman.log` removed | Arch `install.sh` (install time) | No package-manager log in the image |
| `/tmp` and `/var/tmp` emptied; `/root/.bash_history` removed | Both builds | No leftover build artifacts or command history |
| SSH hardening drop-in (`PermitRootLogin no`, `PasswordAuthentication no`, `PubkeyAuthentication yes`, `X11Forwarding no`, Arch adds `KbdInteractiveAuthentication no`) validated with `sshd -t` | Both builds (`99-hardening.conf` on Alma, `zz-hardening.conf` on Arch) | Key-only SSH, no root login (see Known limitations); Arch removes its temporary `10-packer.conf` first |
| SELinux set to `enforcing` in `/etc/selinux/config` and `setenforce 1` (permissive only during Alma build) | Alma kickstart + build | Enforcing at runtime on every clone |
| Packer account locked: `.ssh` removed, Packer sudo drop-in removed (`99-packer` on Alma, `zz-packer` on Arch), password locked, shell set to nologin (`/sbin/nologin` on Alma, `/usr/bin/nologin` on Arch) | Both builds | Build credentials cannot be used after templating; on Arch the user stays in `wheel` and `/etc/sudoers.d/wheel` remains, but login is disabled |
| `/etc/ssh/ssh_host_*` removed (Arch also enables `sshdgenkeys.service`) | Both builds | Clones generate unique host keys on first boot |
| `restorecon -RFv` on SSH/sudoers/home paths | Alma build | Correct SELinux labels before the template is saved |

## Baseline system settings

These are written at install time by the Alma kickstart (`%post`) and the Arch `install.sh` chroot, not by the Packer build provisioners.

| Setting | Where | Notes |
| --- | --- | --- |
| `/etc/sysctl.d/99-base.conf` (Alma) / `zz-base.conf` (Arch): `net.ipv4.ip_forward = 1`, `net.ipv4.tcp_syncookies = 1`, `vm.swappiness = 10`, `fs.file-max = 100000` | Alma kickstart / Arch `install.sh` | `net.ipv4.ip_forward = 1` is enabled for routing and containers; `fs.file-max = 100000` is a fixed cap on open files, not tuning |
| `/etc/security/limits.d/99-base.conf` (Alma) / `zz-base.conf` (Arch): `nofile` soft/hard 65536 | Alma kickstart / Arch `install.sh` | Per-user open-file limit |
| `/etc/cloud/cloud.cfg.d/99_pve.cfg` (Alma) / `zz-pve.cfg` (Arch): `datasource_list: [ConfigDrive, NoCloud]`, `growpart` on `/`, `resize_rootfs: true` | Alma kickstart / Arch `install.sh` | Works with Proxmox cloud-init and grows the root filesystem to the disk size |

Both builds enable `qemu-guest-agent`, `sshd`, and the cloud-init units, and shut down via `systemctl poweroff` so Packer converts the VM to a template. Arch additionally enables `NetworkManager`, `systemd-timesyncd`, and installs GRUB as a removable UEFI bootloader; Alma enables `chronyd`, `auditd`, and `NetworkManager`.

## Traceability

Each template's `template_description` is built in `local.pkr.hcl` from:

- git HEAD commit (`git-repository` data source, `github.com/ethanmdavidson/git`),
- build timestamp (`formatdate("DD-MM-YYYY hh:mm 'CST'", timestamp())`; the `CST` suffix is a literal label, the timestamp itself is UTC),
- Packer version (`packer.version`),
- whether cloud-init is enabled (`var.vm_cloudinit`).

## Prerequisites

- Packer (tested with `packer init` against v1.16.3; `packer validate -syntax-only` passed in all three folders). Plugins are declared in `plugins.pkr.hcl`: `hashicorp/proxmox` 1.2.3 and `ethanmdavidson/git >= 0.4.2`; `windows-11/` also uses `rgl/windows-update` 0.16.0.
- A Proxmox API token (user ID and secret) with permissions to create/convert VMs on the target node; see the [hashicorp/proxmox plugin documentation](https://developer.hashicorp.com/packer/integrations/hashicorp/proxmox) for the required API permissions.
- ISOs uploaded to Proxmox storage `local` (`local:iso`) matching the `iso_file` names and `iso_checksum` values in each folder's `build.auto.pkrvars.hcl`:
  - `AlmaLinux-10.1-x86_64_v2-minimal.iso` (the x86_64_v2 build; needs `cpu_type = host` or another v2-capable CPU type)
  - `archlinux-2026.06.01-x86_64.iso`
  - `Windows11_Client_x64_en-us_26300_9457.iso` (`sha256:BD4307DF32BC8AF33B39CCECB1174AEB345386630F89A2B86C7A4E36B55EA650`); build 26300 may be an Insider build (not checked)
  - `virtio-win.iso` (`sha256:303f7ae40dad495d6ae474fdc571df58958a4dbc5c37a522d80f9a203867949d`)
- Storage `local-zfs` for the VM disk and EFI disk, network bridge `vmbr0`, and the target node name (`bael` in the defaults).
- For the Windows build, one of `xorriso`, `mkisofs`, `hdiutil` (macOS) or `oscdimg` on the machine running Packer to build the `autounattend.xml` CD.

## Quick start

Credentials are **not** stored in the repo. `proxmox_id` and `proxmox_secret` are `sensitive` variables; supply them via environment variables:

```bash
export PKR_VAR_proxmox_url='https://pve.example.com:8006/api2/json'
export PKR_VAR_proxmox_id='user@pam!packer'
export PKR_VAR_proxmox_secret='xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx'
```

Then build a template:

```bash
cd almalinux-10
packer init .
packer validate .
packer build .
# or: cd archlinux-2026-03-01 && packer init . && packer validate . && packer build .
# or: cd windows-11 && packer init . && packer validate . && packer build .
```

Override any variable with `-var`, for example `packer build -var 'node=pve2' .`, or edit the folder's `build.auto.pkrvars.hcl`. Settings hardcoded in `sources.pkr.hcl` (such as `insecure_skip_tls_verify`) must be edited in that file.

## Repo layout

```text
.
├── almalinux-10/                 # AlmaLinux 10 template build
│   ├── build.auto.pkrvars.hcl    # Default values: node, vm_id, ISO, disk, network, boot_command
│   ├── build.pkr.hcl             # Provisioners: cleanup, then hardening + poweroff
│   ├── kickstart.pkrtpl.hcl      # Kickstart template served as /ks.cfg over HTTP
│   ├── local.pkr.hcl             # Locals: template name/description, SSH creds, http_content
│   ├── plugins.pkr.hcl           # Required Packer plugins and versions
│   ├── sources.pkr.hcl           # proxmox-iso source definition
│   └── variables.pkr.hcl         # Variable declarations
├── archlinux-2026-03-01/         # Arch Linux template build
│   ├── build.auto.pkrvars.hcl    # Default values (builds the 2026.06.01 ISO)
│   ├── build.pkr.hcl             # Provisioners: cleanup, then hardening + poweroff
│   ├── install.sh.pkrtpl.hcl     # Installation script served as /install.sh over HTTP
│   ├── local.pkr.hcl             # Locals: template name/description, SSH creds, http_content
│   ├── plugins.pkr.hcl           # Required Packer plugins and versions
│   ├── sources.pkr.hcl           # proxmox-iso source definition
│   └── variables.pkr.hcl         # Variable declarations
├── windows-11/                   # Windows 11 template build
│   ├── autounattend.xml.pkrtpl.hcl # Unattended answer file rendered into an extra CD
│   ├── build.auto.pkrvars.hcl    # Default values: node, vm_id, ISOs, disk, network, boot_command
│   ├── build.pkr.hcl             # Provisioners: updates, Cloudbase-Init, sysprep
│   ├── local.pkr.hcl             # Locals: template name/description, WinRM creds, autounattend content
│   ├── plugins.pkr.hcl           # Required Packer plugins and versions
│   ├── scripts/                  # PowerShell scripts: Cloudbase-Init, sysprep (writes SetupComplete.cmd)
│   ├── sources.pkr.hcl           # proxmox-iso source definition
│   └── variables.pkr.hcl         # Variable declarations
└── .gitignore                    # Ignores Packer caches/output and temp files
```

`build.auto.pkrvars.hcl` is loaded automatically by Packer; `*.pkr.hcl` files in a folder are combined into one build.

### How to add a distro

1. Copy an existing folder (e.g. `cp -r almalinux-10 mydistro`) and rename `source "proxmox-iso"` in `sources.pkr.hcl` and the `sources` reference in `build.pkr.hcl` if you want a distinct label.
2. Set `vm_os_name`, `vm_os_version`, a free `vm_id`, `iso_file`, `iso_checksum`, and `boot_command` in `build.auto.pkrvars.hcl`; `boot_command` must point at the HTTP path your `http_content` local serves.
3. Replace `kickstart.pkrtpl.hcl` or `install.sh.pkrtpl.hcl` with your unattended installer and update the `http_content` local in `local.pkr.hcl` (`kickstart_content` / `install_content`) to match the served path (`/ks.cfg` or `/install.sh`).
4. Keep the two provisioner stages in `build.pkr.hcl`: cleanup, then SSH hardening, account lock, and `systemctl poweroff`. The temporary `packer` user and its sudo drop-in are created by the unattended installer, not by a provisioner.
5. Run `packer init .`, `packer validate .`, and `packer build .`.

## Known limitations

- `insecure_skip_tls_verify = true` is hardcoded in both `sources.pkr.hcl` files; edit the file (it is not a variable) or use a trusted certificate before pointing at production.
- The `packer` user has a temporary password (`packer`) with passwordless sudo during the build only; before the template is saved its password is locked, `.ssh` and its Packer sudo drop-in are removed, and its shell is set to nologin. On Arch it stays in `wheel` and `/etc/sudoers.d/wheel` remains, but login is disabled.
- The Alma kickstart enables `cockpit.socket`, but cockpit is not in the package list, so that line likely fails silently.
- No host firewall is enabled: `firewalld` is installed on Arch but not enabled, and the Proxmox NIC firewall is off (`network_firewall = "false"`).
- SSH hardening drop-ins are named `99-hardening.conf` (Alma) and `zz-hardening.conf` (Arch), so earlier drop-ins (e.g. `50-redhat.conf`, `50-cloud-init.conf`) can override them; verify with `sshd -T` on a clone.
- Defaults assume a single-node homelab: node `bael`, storage `local-zfs`, bridge `vmbr0`, ISO storage `local`.
- The Arch folder is named `archlinux-2026-03-01`, but its vars build the `archlinux-2026.06.01-x86_64.iso` ISO.
- Windows 11 details marked `VERIFY:` in the files are unconfirmed against a live build: the `rgl/windows-update` 0.16.0 plugin options (`search_criteria`, `filters`, `timeout`), the Cloudbase-Init `metadata_services` and `plugins` class names, OOBE skip settings (including `BypassNRO`) on this Windows 11 build, the `Windows 11 Pro` image name in `autounattend.xml.pkrtpl.hcl`, the `boot_command` timing (`boot_wait = 3s` plus repeated spacebar), the QEMU-guest-agent-based IP discovery before WinRM, that Packer's proxmox builder shuts the VM down cleanly after sysprep `/quit`, and that `SetupComplete.cmd` runs as SYSTEM before Cloudbase-Init's first-boot OOBE user setup on clones. Grep for `VERIFY:` in `windows-11/`.
- The Windows build ISO name suggests build 26300, which may be a Windows Insider build (not checked); replace it with a release ISO for long-lived templates.
- The Windows build installs the KMS client setup key only; clones are not activated until you apply your own Windows 11 Pro key.
- WinRM during the Windows build is HTTP with Basic auth and `AllowUnencrypted`; the build configures it in `FirstLogonCommands` and `SetupComplete.cmd` reverts it (service disabled, rules and listener removed, Basic/AllowUnencrypted false) on each clone's first boot, but build traffic is unencrypted on the Proxmox network.
- Sysprep generalize on Windows 11 can fail if provisioned Store apps are updated during the build; the answer file disables automatic Store app updates (`WindowsStore\AutoDownload = 2` in `specialize`) and `scripts/sysprep.ps1` removes Appx packages not provisioned for all users before sysprep, logging per-package errors and continuing.
- The Windows `winrm_password` is a `sensitive` variable with a build-only default of `packer` (same pattern as the Linux builds' `packer`/`packer`); override it with `PKR_VAR_winrm_password`. Avoid XML/cmd-special characters in it because it is interpolated into `autounattend.xml`.
