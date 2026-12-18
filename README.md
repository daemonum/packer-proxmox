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

Both templates use 2 cores (`cpu_type = host`), 2048 MB RAM, virtio networking on `vmbr0` with firewall disabled, and cloud-init (`cloud_init = true`). The guest timezone is `America/Chicago` (Alma kickstart timezone, hardware clock in UTC; Arch `TIMEZONE` default in `install.sh`).

## Hardening and image hygiene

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

- Packer (tested with `packer init` against v1.16.3; `packer validate -syntax-only` passed in both folders). Plugins are declared in `plugins.pkr.hcl`: `hashicorp/proxmox` 1.2.3 and `ethanmdavidson/git >= 0.4.2`.
- A Proxmox API token (user ID and secret) with permissions to create/convert VMs on the target node; see the [hashicorp/proxmox plugin documentation](https://developer.hashicorp.com/packer/integrations/hashicorp/proxmox) for the required API permissions.
- ISOs uploaded to Proxmox storage `local` (`local:iso`) matching the `iso_file` names and `iso_checksum` values in each folder's `build.auto.pkrvars.hcl`:
  - `AlmaLinux-10.1-x86_64_v2-minimal.iso` (the x86_64_v2 build; needs `cpu_type = host` or another v2-capable CPU type)
  - `archlinux-2026.06.01-x86_64.iso`
- Storage `local-zfs` for the VM disk and EFI disk, network bridge `vmbr0`, and the target node name (`bael` in the defaults).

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
