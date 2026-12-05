# VM-Deployer
A universal Linux VM deployer for Windows 10, Proxmox VE, Ubuntu and Debian. Powered by Docker and QEMU/KVM with persistent storage and automatic restarts.

# VM Deployer

A universal VM deployment script by **KENDRICK CODES**.

Deploy and manage virtual machines on Linux using Docker and QEMU/KVM. No need to manually configure every container.

## Supported Operating Systems

| Operating System | Versions |
|---|---|
| Windows 10 | Windows 10 (RDP) |
| Proxmox VE | 9.3 |
| Ubuntu | 24.04 LTS / 22.04 LTS |
| Debian | 12 / 13 |

## Features

- Interactive terminal menu
- Automatic Docker installation
- KVM acceleration detection
- Automatic storage detection and selection
- Persistent VM storage
- Custom RAM, CPU and disk allocation
- Automatic port selection
- Random password generation
- Automatic container restart
- VM listing, stopping and removal
- Automatic ISO lookup for Ubuntu and Debian

## Requirements

- Linux host (Ubuntu/Debian recommended)
- Root access
- CPU virtualization support
- Docker (installed automatically if missing)
- Internet connection
- Sufficient RAM and disk space

## Installation

Clone the repository:

```bash
git clone https://github.com/YOUR_USERNAME/VM-Deployer.git
cd VM-Deployer
```

Make the script executable:

```bash
chmod +x vm-deployer.sh
```

Run it:

```bash
sudo ./vm-deployer.sh
```

## Usage

After launching, choose from the interactive menu:

1. Create a new VM
2. List existing VMs
3. Stop a VM
4. Remove a VM
5. Exit

Follow the prompts to configure your VM.

## Access

Depending on the operating system you choose, the script provides:

- Browser-based VM access through a web viewer.
- RDP access for Windows 10.
- Proxmox web interface for Proxmox deployments.

The script displays the connection details after deployment.

## Storage

VM data is stored persistently under the selected storage location in a `kendrick-vms` directory.

Removing a container does not automatically delete its disk files.

## Disclaimer

**USE AT YOUR OWN RISK.**

This project is provided for educational and experimental purposes.

I am not responsible for:

- Data loss or corrupted virtual machines.
- Server downtime or service interruptions.
- Security issues, unauthorized access or exposed ports.
- Hardware damage or resource exhaustion.
- Misuse of this software.
- Any direct or indirect damage resulting from its use.

The script may require privileged Docker access and exposes management services through configured ports. Review the code before running it, and secure your server appropriately.

**By using this project, you accept full responsibility for your actions.**

Or, in simpler terms: If something breaks, don't blame me lol.

## Credits

- [dockur/windows](https://github.com/dockur/windows)
- [dockur/qemu](https://github.com/dockur/qemu)
- [dockur/proxmox](https://github.com/dockur/proxmox)

## Author

**KENDRICK CODES**

GitHub: [@kendrickcodes98](https://github.com/kendrickcodes98)

---

Made for people who like deploying VMs without doing everything manually.
