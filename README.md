<div align="center">

# VM Deployer

**Deploy Windows, Proxmox VE, Ubuntu and Debian from one interactive menu.**

A Bash-based VM deployment tool built around Docker, QEMU and KVM.

[![Bash](https://img.shields.io/badge/Bash-4%2B-121011?style=for-the-badge&logo=gnubash&logoColor=white)](https://www.gnu.org/software/bash/)
[![Docker](https://img.shields.io/badge/Docker-Required-2496ED?style=for-the-badge&logo=docker&logoColor=white)](https://www.docker.com/)
[![Linux](https://img.shields.io/badge/Linux-Debian%20%7C%20Ubuntu-FCC624?style=for-the-badge&logo=linux&logoColor=black)](https://www.debian.org/)
[![License](https://img.shields.io/badge/License-MIT-green?style=for-the-badge)](#license)

[Quick Start](#quick-start) · [Features](#features) · [Supported Systems](#supported-systems) · [Management](#managing-your-vms) · [Troubleshooting](#troubleshooting)

</div>

---

## What is VM Deployer?

VM Deployer is an interactive shell script that helps you launch and manage virtual machines on a Debian- or Ubuntu-based Linux host.

Instead of building every Docker command yourself, choose an operating system, enter its resources, select storage and let the script prepare the container.

VMs run in Docker containers and remain manageable through standard Docker commands. Their disk data is stored separately under the selected host storage location.

## Supported systems

| System | Deployment | Access |
|---|---|---|
| Windows 10 | `dockurr/windows` | Browser viewer + RDP |
| Proxmox VE 9.3 | `dockurr/proxmox` | HTTPS web interface + optional SSH |
| Ubuntu 24.04 LTS | `qemux/qemu` + official ISO | Browser viewer |
| Ubuntu 22.04 LTS | `qemux/qemu` + official ISO | Browser viewer |
| Debian 13 | `qemux/qemu` + official ISO | Browser viewer |
| Debian 12 | `qemux/qemu` + official ISO | Browser viewer |

Ubuntu offers Desktop and Server editions. Debian uses the netinst installer.

> **Note:** Ubuntu and Debian boot into their normal installation process. Open the browser viewer and complete the OS installation. Proxmox VE uses its prepared image and does not require the same installer flow.

## Features

- **Interactive menu** — create, list, stop and remove VMs.
- **Resource configuration** — choose RAM, CPU cores and disk size.
- **Flexible size input** — enter values such as `8`, `1.5`, `8G` or `512M`.
- **Storage selection** — detects mounted filesystems, ZFS pools and LVM volume groups.
- **Automatic port selection** — checks whether a requested port is already in use.
- **KVM support** — uses `/dev/kvm` when available; otherwise the VM may run through slower emulation.
- **Persistent VM data** — stores VM disks under the selected storage directory.
- **Automatic restart** — containers use Docker's `unless-stopped` restart policy.
- **Container labels** — identifies VMs created by this tool for safer management.
- **Boot checks** — checks whether a container is still running after launch and prints recent logs if it exits.
- **Generated passwords** — creates a random password when you leave the password prompt empty.
- **Current installer ISO lookup** — resolves the available Ubuntu and Debian ISO from their official download directories.

## Requirements

- A Debian- or Ubuntu-based Linux host with `apt-get`.
- Root access.
- Internet access to download packages and container images.
- Docker Engine (the script can install it if it is missing).
- Hardware virtualization enabled for best performance.
- Enough free storage and RAM for the VMs you plan to run.

KVM is recommended, but not mandatory. If `/dev/kvm` is unavailable, the script warns that virtual machines may run in emulation mode and be much slower. If the host is itself a VM, nested virtualization may need to be enabled in its hypervisor.

### Quick Start

Run this single command on your Linux server:

```bash
sudo bash -c 'bash <(curl -fsSL "https://raw.githubusercontent.com/kendrickcodes98/VM-Deployer/refs/heads/main/script.sh" | tr -d "\r")'
```

The installer will handle the required setup and launch the interactive VM Deployer menu.

**Requirements:** Root access (`root` or `sudo`), an internet connection, and a Debian- or Ubuntu-based Linux system.
On first launch, it checks the host, installs missing prerequisites, installs Docker if needed, enables the Docker service and checks for KVM.

## Using the menu

1. Choose **Create a new VM**.
2. Select Windows 10, Proxmox VE, Ubuntu or Debian.
3. Enter a container/VM name.
4. Set RAM, CPU cores and disk size where prompted.
5. Set a password, or press Enter to generate one.
6. Choose the host ports and storage location.
7. Wait for the container to start.

The script prints the connection address, ports and relevant login details after a successful launch.

### Resource input examples

| Prompt | Example | Meaning |
|---|---:|---|
| RAM | `8` | 8 GB |
| RAM | `1.5` | 1.5 GB |
| RAM | `512M` | 512 MB |
| Disk | `64` | 64 GB |
| Disk | `100G` | 100 GB |

For Windows and the Ubuntu/Debian QEMU deployments, RAM and disk values are passed to the selected container image. For Proxmox, RAM and CPU are Docker resource limits; its VM storage uses the selected host storage location.

## Ports and access

The script asks for host ports and checks for conflicts. If you leave a port blank, it starts from the suggested default and looks for an available port.

| Service | Suggested host port | Connection |
|---|---:|---|
| Browser viewer | `8006` | `http://HOST_IP:PORT` |
| Windows RDP | `3389` | `HOST_IP:PORT` |
| Proxmox web UI | `8006` | `https://HOST_IP:PORT` |
| Optional Proxmox SSH | `2222` | `ssh root@HOST_IP -p PORT` |

The actual port may be different if the suggested one is already in use. Use the port printed by the script.

Proxmox uses HTTPS with a self-signed certificate, so your browser may show a certificate warning on first access.

## Managing your VMs

VM Deployer labels the containers it creates. You can manage them from the menu or use Docker directly.

List all containers created by VM Deployer:

```bash
docker ps -a --filter "label=kendrick.vm=true"
```

View a VM's logs:

```bash
docker logs -f VM_NAME
```

Stop a VM:

```bash
docker stop VM_NAME
```

Start it again:

```bash
docker start VM_NAME
```

See its port mappings:

```bash
docker port VM_NAME
```

The script's **Remove a VM** option removes the managed container after asking you to confirm its name. **It keeps the VM disk files.** This is intentional, so removing a container does not automatically erase its stored data.

## Storage

The storage picker checks available mounted filesystems and, when the relevant tools are installed, ZFS pools and LVM volume groups.

VM data is placed under a `kendrick-vms` directory within the selected storage location. For ZFS or LVM selections, the script may create a dataset or logical volume and mount it.

Make sure you understand which storage location you select and that it has enough free space. Back up important VM data separately.

## Troubleshooting

### Docker is not starting

Check the Docker service:

```bash
systemctl status docker --no-pager
journalctl -u docker -n 80 --no-pager
```

### A VM container exits after launch

Check its logs:

```bash
docker logs --tail 100 VM_NAME
```

Also check the container state:

```bash
docker ps -a
```

### The selected port is already in use

Choose another host port when prompted. You can inspect listening ports with:

```bash
ss -ltnp
```

### KVM is unavailable

Check whether the device exists:

```bash
ls -l /dev/kvm
```

On a physical host, enable CPU virtualization in firmware settings. If this Linux host is itself a VM, enable nested virtualization in the parent hypervisor and make `/dev/kvm` available to it.

Without KVM, the VM may still start, but performance can be much slower.

### A container name already exists

Choose a different name, or inspect the existing container before deciding what to do:

```bash
docker ps -a --filter "name=VM_NAME"
```

Do not remove an existing container unless you are sure you no longer need it.

## Images and projects

VM Deployer uses these container images:

- [dockur/windows](https://github.com/dockur/windows) — Windows deployment.
- [dockur/proxmox](https://github.com/dockur/proxmox) — Proxmox VE deployment.
- [qemux/qemu](https://github.com/qemus/qemu) — Ubuntu and Debian QEMU deployments.

Ubuntu and Debian installer images are resolved from their official download directories when the script runs.

## Important notes

- Run this tool only on systems you own or are authorized to administer.
- VM performance depends on the host's CPU, RAM, storage and virtualization support.
- The script uses privileged containers and virtualization/network devices. Review the script before running it on a production host.
- Do not expose RDP, SSH or management interfaces directly to the public internet without suitable network controls.
- Keep passwords private and store generated passwords somewhere safe.
- Removing a VM container does not delete its disk directory. Remove disk data manually only after confirming you no longer need it.

## License

No license file is currently specified in this repository. Add a `LICENSE` file if you want to publish the project under a particular open-source license.

---

<div align="center">

**KENDRICK CODES**

Built for straightforward VM deployment.

[GitHub Repository](https://github.com/kendrickcodes98/VM-Deployer) · [Raw Script](https://raw.githubusercontent.com/kendrickcodes98/VM-Deployer/refs/heads/main/script.sh)

</div>
