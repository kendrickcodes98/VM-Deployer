# KENDRICK CODES — VM Deployer

A simple interactive script for deploying virtual machines and remote desktop environments using Docker, QEMU and KVM.

## Supported Systems

- Windows 10 (RDP)
- Proxmox VE 9.3
- Ubuntu 24.04
- Ubuntu 22.04
- Debian 13
- Debian 12

## Features

- Interactive deployment menu
- Custom RAM, CPU and disk allocation
- Choose where VM data is stored
- Automatic port assignment
- Random password generation
- List, stop and remove deployed VMs
- Automatic container restart
- Docker installation when required
- KVM availability detection

## Quick Install

Run this command as root:

```bash
curl -fsSL https://raw.githubusercontent.com/kendrickcodes98/VM-Deployer/refs/heads/main/script.sh | tr -d '\r' | bash
```

The command automatically handles Windows-style line endings before running the script.

## Manual Installation

Download the script:

```bash
curl -fsSL https://raw.githubusercontent.com/kendrickcodes98/VM-Deployer/refs/heads/main/script.sh -o script.sh
```

Fix line endings:

```bash
sed -i 's/\r$//' script.sh
```

Make it executable and run it:

```bash
chmod +x script.sh
./script.sh
```

## Requirements

- Linux-based host
- Root or sudo access
- Docker
- KVM support for hardware-accelerated virtualization
- Sufficient CPU, RAM and disk space for your selected VM

## Usage

Start the script and follow the interactive menu.

Choose the operating system you want, configure the resources, select storage and let the script handle deployment.

## Access

The script displays the connection details and assigned ports after deployment.

For Windows, connect using an RDP client with the displayed address, port and credentials.

## Credits

This project uses work from:

- [dockur/windows](https://github.com/dockur/windows)
- [dockur/proxmox](https://github.com/dockur/proxmox)
- [qemux/qemu](https://github.com/qemus/qemu)

## Disclaimer

This project is provided as-is, without any warranty or guarantee.

Use it at your own risk. I'm not responsible for data loss, server issues, downtime, misconfiguration or any damage caused by using this script.

If your server explodes, don't come crying to me lol.
