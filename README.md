# VM Deployer

A universal VM deployment script by **KENDRICK CODES**.

Deploy and manage virtual machines on Linux using Docker and QEMU/KVM. Create Windows, Proxmox, Ubuntu, and Debian environments through a simple interactive terminal menu.

## Supported Operating Systems

| Operating System | Versions |
|---|---|
| Windows | Windows 10 (RDP) |
| Proxmox VE | 9.3 |
| Ubuntu | 24.04 LTS / 22.04 LTS |
| Debian | 12 / 13 |

## Features

- Interactive terminal interface
- Automatic Docker installation
- KVM acceleration detection
- Automatic storage detection and selection
- Persistent VM storage
- Custom RAM, CPU, and disk allocation
- Automatic port selection
- Random password generation
- Automatic container restart
- VM listing, stopping, and removal
- Automatic ISO lookup for Ubuntu and Debian
- Container health verification after deployment

## Requirements

- Linux host (Ubuntu/Debian recommended)
- Root access
- CPU virtualization support (recommended)
- Internet connection
- Sufficient RAM and disk space
- Docker (installed automatically if missing)

## Quick Install

Run the following command as root:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/kendrickcodes98/VM-Deployer/refs/heads/main/script.sh)
```

That's it. The script handles the prerequisites and opens the interactive menu.

## Manual Installation

Clone the repository:

```bash
git clone https://github.com/kendrickcodes98/VM-Deployer.git
cd VM-Deployer
```

Make the script executable:

```bash
chmod +x script.sh
```

Run it:

```bash
sudo ./script.sh
```

## Usage

After launching, you'll see an interactive menu:

```text
[1] Create a new VM
[2] List your VMs
[3] Stop a VM
[4] Remove a VM
[5] Exit
```

Choose your preferred operating system and follow the configuration prompts.

You can customize:

- VM name
- RAM allocation
- CPU cores
- Disk size
- Account password
- Web viewer port
- RDP port (Windows)

## Access

Depending on the selected operating system, you'll get:

- Browser-based VM access through a web viewer.
- RDP access for Windows 10.
- Proxmox web interface for Proxmox deployments.

The script displays the connection details after deployment.

## Storage

VM data is stored persistently under the selected storage location inside:

```text
kendrick-vms/
```

Removing a container does not automatically delete its disk files. This allows you to retain VM data even after removing the container.

## Container Management

All deployed VMs are regular Docker containers with recognizable names and labels.

Useful commands:

```bash
docker ps -a
docker logs -f CONTAINER_NAME
docker stop CONTAINER_NAME
docker start CONTAINER_NAME
docker restart CONTAINER_NAME
```

## Security Notice

Some VM configurations use privileged Docker containers and expose management services through host ports.

- Do not expose management interfaces directly to the public internet without proper protection.
- Use strong passwords.
- Configure firewall rules.
- Review the script before executing it.
- Only run it on systems you own or are authorized to administer.

## Disclaimer

**USE AT YOUR OWN RISK.**

This project is provided as-is for educational and experimental purposes.

I am not responsible for:

- Data loss or corrupted virtual machines.
- Server downtime or service interruptions.
- Security vulnerabilities or unauthorized access.
- Hardware damage or resource exhaustion.
- Misuse of this software.
- Any direct or indirect damages resulting from its use.

By using this project, you accept full responsibility for your actions and any consequences.

**If your server explodes, don't come crying to me lol.**

## Credits

This project uses the following projects:

- [dockur/windows](https://github.com/dockur/windows)
- [dockur/qemu](https://github.com/dockur/qemu)
- [dockur/proxmox](https://github.com/dockur/proxmox)

All credit for the underlying VM images goes to their respective developers.

## Author

**KENDRICK CODES**

GitHub: [@kendrickcodes98](https://github.com/kendrickcodes98)

Repository: [VM-Deployer](https://github.com/kendrickcodes98/VM-Deployer)

---

Made for people who like deploying VMs without doing everything manually.
