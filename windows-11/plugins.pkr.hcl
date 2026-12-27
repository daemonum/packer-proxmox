packer {
  required_plugins {
    proxmox = {
      source  = "github.com/hashicorp/proxmox"
      version = "1.2.3"
    }
    git = {
      version = ">= 0.4.2"
      source  = "github.com/ethanmdavidson/git"
    }
    windows-update = {
      version = "0.16.0"
      source  = "github.com/rgl/windows-update"
    }
  }
}
