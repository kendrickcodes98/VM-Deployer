# KENDRICK CODES — VM Deployer

A Bash-based VM deployment project built around Docker and QEMU/KVM.

**Status: Work in progress**

The project is being developed to provide an interactive way to deploy and manage virtual machine environments from a Linux host.

## Planned deployments

- Windows 10 — RDP environment
- Proxmox VE
- Ubuntu 22.04 / 24.04
- Debian 12 / 13

## Planned features

- Interactive deployment menu
- Configurable CPU and RAM
- Custom disk allocation
- Storage selection
- Port configuration
- Docker container management
- KVM acceleration when available

## Requirements

- Debian or Ubuntu-based Linux host
- Root access
- Docker
- CPU virtualization support
- Sufficient RAM and storage

## Installation

Once the deployment script is complete:

```bash
curl -fsSL https://raw.githubusercontent.com/kendrickcodes98/VM-Deployer/refs/heads/main/script.sh -o script.sh
chmod +x script.sh
sudo ./script.sh
```

## Project

**Author:** KENDRICK CODES

**GitHub:** https://github.com/kendrickcodes98

**Repository:** https://github.com/kendrickcodes98/VM-Deployer

## Disclaimer

This project is under development. Features listed as planned are not necessarily available in the current script. Do not use the current incomplete script for production deployments.
