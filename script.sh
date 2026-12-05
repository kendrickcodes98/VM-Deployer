# KENDRICK CODES — VM Deployer

A universal VM deployment script built with Bash, Docker, and QEMU/KVM.

Deploy and manage virtual machine environments through one interactive script.

## Supported operating systems

| OS | Versions |
|---|---|
| Windows | Windows 10 |
| Proxmox VE | Latest supported release |
| Ubuntu | 22.04 / 24.04 |
| Debian | 12 / 13 |

## Features

- Interactive VM deployment menu
- Configurable RAM, CPU, and disk
- Custom storage selection
- Port configuration
- Docker-based deployment
- KVM acceleration support
- Container management
- Restart policies
- Deployment logs and status information

## Requirements

- Linux host (Debian/Ubuntu recommended)
- Root access
- Docker
- CPU virtualization support
- `/dev/kvm` recommended
- Enough RAM and disk space for your selected VM

## Installation

Run these commands on your Linux server:

```bash
curl -fsSL https://raw.githubusercontent.com/kendrickcodes98/VM-Deployer/refs/heads/main/script.sh -o script.sh
```

Make the script executable:

```bash
chmod +x script.sh
```

Run it:

```bash
sudo ./script.sh
```

Alternatively, as root:

```bash
bash script.sh
```

## Direct script

[Download script.sh](https://raw.githubusercontent.com/kendrickcodes98/VM-Deployer/refs/heads/main/script.sh)

## Docker management

List containers:

```bash
docker ps -a
```

View logs:

```bash
docker logs -f CONTAINER_NAME
```

Stop a container:

```bash
docker stop CONTAINER_NAME
```

Start a container:

```bash
docker start CONTAINER_NAME
```

Remove a container:

```bash
docker rm -f CONTAINER_NAME
```

## Important notes

- KVM acceleration is recommended for better performance.
- VM performance depends on your host hardware and allocated resources.
- Initial deployment may take time while images are downloaded and initialized.
- Only deploy on systems you own or have permission to administer.
- Avoid exposing RDP or management ports directly to the public internet.

## Author

**KENDRICK CODES**

GitHub: https://github.com/kendrickcodes98

Repository: https://github.com/kendrickcodes98/VM-Deployer

Script: https://raw.githubusercontent.com/kendrickcodes98/VM-Deployer/refs/heads/main/script.sh

---

*Project status: Under development.*
