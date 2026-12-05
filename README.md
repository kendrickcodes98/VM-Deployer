# KENDRICK CODES — VM Deployer

Deploy and manage virtual machines through an interactive Bash installer powered by Docker and QEMU/KVM.

Create Windows 10 RDP environments, Proxmox VE instances, Ubuntu VMs, and Debian VMs from one script.

## Features

- Interactive menu for creating and managing deployments
- Windows 10 environment with RDP access
- Proxmox VE deployment
- Ubuntu 22.04 and 24.04 options
- Debian 12 and 13 options
- Docker-based deployment
- QEMU/KVM virtualization support
- Configurable RAM, CPU, and disk allocation
- Custom storage and port selection
- Container restart policies
- View, stop, and remove managed containers
- Containers remain accessible through normal Docker commands

## Supported systems

| System | Available options |
|---|---|
| Windows | Windows 10 |
| Proxmox | Proxmox VE |
| Ubuntu | 22.04 / 24.04 |
| Debian | 12 / 13 |

## Requirements

- Debian or Ubuntu-based Linux host
- Root access
- Docker
- CPU virtualization support
- `/dev/kvm` recommended for better performance
- Sufficient RAM and disk space for your selected VM

The installer checks for required dependencies and can install Docker if it isn't already available.

## Installation

Download the script:

```bash
curl -fsSL https://raw.githubusercontent.com/kendrickcodes98/VM-Deployer/refs/heads/main/script.sh -o script.sh
```

Make it executable:

```bash
chmod +x script.sh
```

Run it as root:

```bash
sudo ./script.sh
```

Or, if you're already logged in as root:

```bash
bash script.sh
```

## How to use

1. Run the script.
2. Select the deployment you want.
3. Choose the available OS version.
4. Configure the VM resources.
5. Select storage and networking options when prompted.
6. Confirm the configuration.
7. Follow the deployment output and connection details.

## Managing deployments

The script provides an interactive management menu. You can also manage containers directly with Docker.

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

## Storage and performance

VM performance depends on your host hardware and allocated resources.

KVM acceleration is recommended. If `/dev/kvm` is unavailable, virtualization may be slower or may not work as expected.

Make sure the selected storage location has enough free space for the VM disk and its associated files.

## Important notes

- Run the installer only on systems you administer.
- VM images may require time to download and initialize.
- Windows and Linux installations may require additional setup after deployment.
- Exposing RDP or other management ports to the public internet can create security risks. Use a trusted private network or VPN where possible.
- Resource usage depends on the operating system and configuration selected.

## License

Add your preferred license before redistributing this project.

---

**KENDRICK CODES**

GitHub: https://github.com/kendrickcodes98

Project: https://github.com/kendrickcodes98/VM-Deployer
