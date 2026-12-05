#!/usr/bin/env bash
# ============================================================================
# KENDRICK CODES — VM / RDP Deployer
# github.com/kendrickcodes98
#
# Deploys Windows 10, Proxmox VE, Ubuntu and Debian using Docker + QEMU/KVM.
# Containers remain visible and manageable with normal Docker commands.
# ============================================================================

# Do not enable `set -e`: several expected checks use non-zero return codes.
set -o nounset
IFS=$'\n\t'

# ---------------------------------------------------------------------------
# Style and messages
# ---------------------------------------------------------------------------
BOLD=$(tput bold 2>/dev/null || true)
DIM=$(tput dim 2>/dev/null || true)
RESET=$(tput sgr0 2>/dev/null || true)
CYAN=$(tput setaf 6 2>/dev/null || true)
GREEN=$(tput setaf 2 2>/dev/null || true)
YELLOW=$(tput setaf 3 2>/dev/null || true)
RED=$(tput setaf 1 2>/dev/null || true)
MAGENTA=$(tput setaf 5 2>/dev/null || true)
BLUE=$(tput setaf 4 2>/dev/null || true)

ok()    { printf '  %b\n' "${GREEN}✔${RESET} $*" >&2; }
info()  { printf '  %b\n' "${BLUE}➜${RESET} $*" >&2; }
warn()  { printf '  %b\n' "${YELLOW}⚠${RESET} $*" >&2; }
err()   { printf '  %b\n' "${RED}✘${RESET} $*" >&2; }
line()  { printf '%b\n' "${DIM}──────────────────────────────────────────────────────────────────${RESET}"; }

banner() {
  clear 2>/dev/null || true
  printf '%b\n' "${CYAN}${BOLD}"
  if command -v figlet >/dev/null 2>&1; then
    figlet -f slant "KENDRICK" 2>/dev/null || true
    figlet -f slant " CODES" 2>/dev/null || true
  else
    cat <<'BANNER'
 ╦╔═╔═╗╔╗╔╔╦╗╦═╗╦╔═╗╦╔═  ╔═╗╔═╗╔╦╗╔═╗╔═╗
 ╠╩╗║╣ ║║║ ║║╠╦╝║║  ╠╩╗  ║  ║ ║ ║║║╣ ╚═╗
 ╩ ╩╚═╝╝╚╝═╩╝╩╚═╩╚═╝╩ ╩  ╚═╝╚═╝═╩╝╚═╝╚═╝
BANNER
  fi
  printf '%b\n' "${RESET}${DIM}         VM / RDP Deployer  •  github.com/kendrickcodes98${RESET}"
  line
}

# ---------------------------------------------------------------------------
# Pre-flight
# ---------------------------------------------------------------------------
require_root() {
  if [[ ${EUID:-$(id -u)} -ne 0 ]]; then
    err "Run this as root (sudo $0)."
    exit 1
  fi
}

detect_os() {
  HOST_PRETTY="Unknown Linux"
  if [[ -f /etc/os-release ]]; then
    # shellcheck disable=SC1091
    . /etc/os-release
    HOST_PRETTY="${PRETTY_NAME:-Unknown Linux}"
  fi
  IS_PROXMOX="no"
  [[ -d /etc/pve ]] && IS_PROXMOX="yes"
  local suffix=""
  [[ "$IS_PROXMOX" == "yes" ]] && suffix=" (Proxmox VE node detected)"
  info "Host: ${BOLD}${HOST_PRETTY}${RESET}${suffix}"
}

APT_UPDATED="no"
apt_update_once() {
  [[ "$APT_UPDATED" == "yes" ]] && return 0
  if ! apt-get update -qq; then
    err "apt-get update failed. Check the host's network and package sources."
    return 1
  fi
  APT_UPDATED="yes"
}

ensure_prereqs() {
  if ! command -v apt-get >/dev/null 2>&1; then
    err "This installer currently supports Debian/Ubuntu-based hosts with apt-get."
    exit 1
  fi

  local need=() bin_pkg bin pkg
  for bin_pkg in "curl:curl" "wget:wget" "openssl:openssl" "ss:iproute2" "lsblk:util-linux"; do
    bin="${bin_pkg%%:*}"
    pkg="${bin_pkg##*:}"
    command -v "$bin" >/dev/null 2>&1 || need+=("$pkg")
  done

  if (( ${#need[@]} > 0 )); then
    info "Installing prerequisites: ${need[*]}"
    apt_update_once || exit 1
    if ! DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "${need[@]}"; then
      err "Could not install prerequisites."
      exit 1
    fi
  fi
  ok "Prerequisites present."
}

ensure_docker() {
  if command -v docker >/dev/null 2>&1; then
    ok "Docker already installed."
  else
    info "Docker not found — installing..."
    apt_update_once || exit 1
    if ! DEBIAN_FRONTEND=noninteractive apt-get install -y -qq ca-certificates curl; then
      err "Could not install Docker prerequisites."
      exit 1
    fi
    if ! curl -fsSL https://get.docker.com -o /tmp/get-docker.sh; then
      err "Could not download the Docker installer."
      exit 1
    fi
    if ! sh /tmp/get-docker.sh; then
      rm -f /tmp/get-docker.sh
      err "Docker installation failed."
      exit 1
    fi
    rm -f /tmp/get-docker.sh
    ok "Docker installed."
  fi

  if ! systemctl enable --now docker; then
    err "Could not start Docker. Check: systemctl status docker"
    exit 1
  fi
  ok "Docker service enabled."
}

KVM_AVAILABLE="no"
ensure_kvm() {
  if [[ -e /dev/kvm ]]; then
    KVM_AVAILABLE="yes"
    ok "KVM acceleration available (/dev/kvm present)."
    return
  fi

  warn "/dev/kvm not found — checking CPU virtualization support..."
  if grep -qE 'vmx|svm' /proc/cpuinfo 2>/dev/null; then
    if command -v modprobe >/dev/null 2>&1; then
      modprobe kvm 2>/dev/null || true
      grep -q 'vmx' /proc/cpuinfo && modprobe kvm_intel 2>/dev/null || true
      grep -q 'svm' /proc/cpuinfo && modprobe kvm_amd 2>/dev/null || true
    fi
    if [[ -e /dev/kvm ]]; then
      KVM_AVAILABLE="yes"
      ok "KVM module loaded."
    else
      warn "CPU supports virtualization, but /dev/kvm is unavailable."
      warn "If this host is itself a VM, enable nested virtualization in its hypervisor."
      warn "The selected image may run without acceleration, but performance can be very slow."
    fi
  else
    warn "No VT-x/AMD-V detected. Hardware acceleration is unavailable."
  fi
}

# ---------------------------------------------------------------------------
# Storage selection
# ---------------------------------------------------------------------------
declare -a STOR_LABEL STOR_FREE STOR_REF

human_gb() {
  awk -v b="$1" 'BEGIN { if (b !~ /^[0-9]+$/) b=0; printf "%.1f GB", b/1000000000 }'
}

collect_storage() {
  STOR_LABEL=()
  STOR_FREE=()
  STOR_REF=()

  # df's output columns can contain spaces in mount paths. Use findmnt's
  # escaped output and decode the common escaped-space sequence.
  if command -v findmnt >/dev/null 2>&1; then
    while IFS=' ' read -r mnt avail fstype; do
      [[ -z "${mnt:-}" || -z "${avail:-}" || -z "${fstype:-}" ]] && continue
      mnt="${mnt//\\040/ }"
      [[ "$avail" =~ ^[0-9]+$ ]] || continue
      case "$fstype" in
        tmpfs|devtmpfs|squashfs|overlay|efivarfs|proc|sysfs) continue ;;
      esac
      STOR_LABEL+=("$mnt (mounted, $fstype)")
      STOR_FREE+=("$avail")
      STOR_REF+=("DIR:$mnt")
    done < <(findmnt -rn -P -o TARGET,AVAIL,FSTYPE 2>/dev/null |
      sed -E 's/^TARGET="([^"]*)" AVAIL="([^"]*)" FSTYPE="([^"]*)".*$/\1\t\2\t\3/')
  else
    while read -r mnt avail fstype; do
      [[ -z "${mnt:-}" || -z "${avail:-}" ]] && continue
      STOR_LABEL+=("$mnt (mounted, ${fstype:-unknown})")
      STOR_FREE+=("$avail")
      STOR_REF+=("DIR:$mnt")
    done < <(df -B1 --output=target,avail,fstype 2>/dev/null | tail -n +2)
  fi

  if command -v zpool >/dev/null 2>&1; then
    while IFS=' ' read -r pool free; do
      [[ -z "${pool:-}" || ! "${free:-}" =~ ^[0-9]+$ ]] && continue
      STOR_LABEL+=("zfs pool: $pool (new dataset will be created)")
      STOR_FREE+=("$free")
      STOR_REF+=("ZFS:$pool")
    done < <(zpool list -Hp -o name,free 2>/dev/null)
  fi

  if command -v vgs >/dev/null 2>&1; then
    while IFS=' ' read -r vg free; do
      vg="${vg//[[:space:]]/}"
      free="${free//[[:space:]]/}"
      [[ -z "$vg" || ! "$free" =~ ^[0-9]+$ ]] && continue
      STOR_LABEL+=("lvm vg: $vg (new logical volume will be created)")
      STOR_FREE+=("$free")
      STOR_REF+=("LVM:$vg")
    done < <(vgs --noheadings --units b --nosuffix -o vg_name,vg_free 2>/dev/null)
  fi
}

choose_storage() {
  collect_storage
  if (( ${#STOR_LABEL[@]} == 0 )); then
    err "No usable storage found."
    return 1
  fi

  echo
  info "Storage locations found on this host:"
  local best=0 i
  for i in "${!STOR_LABEL[@]}"; do
    printf '    [%d] %-48s free: %s\n' "$((i+1))" "${STOR_LABEL[$i]}" "$(human_gb "${STOR_FREE[$i]}")"
    if (( STOR_FREE[i] > STOR_FREE[best] )); then best="$i"; fi
  done

  echo
  local pick idx
  read -rp "  Pick a number, or press Enter to auto-pick the most free space: " pick
  if [[ -z "$pick" ]]; then
    pick=$((best+1))
    info "Auto-selected [$pick] ${STOR_LABEL[$best]}"
  fi
  if [[ ! "$pick" =~ ^[0-9]+$ ]] || (( pick < 1 || pick > ${#STOR_LABEL[@]} )); then
    err "Invalid storage selection."
    return 1
  fi
  idx=$((pick-1))
  SELECTED_REF="${STOR_REF[$idx]}"
}

resolve_storage_dir() {
  case "${SELECTED_REF:-}" in
    ZFS:*)
      local pool="${SELECTED_REF#ZFS:}"
      if ! command -v zfs >/dev/null 2>&1; then
        err "ZFS tools are unavailable."
        return 1
      fi
      if ! zfs list "${pool}/kendrick-vms" >/dev/null 2>&1; then
        zfs create -p "${pool}/kendrick-vms" || {
          err "Could not create ZFS dataset ${pool}/kendrick-vms."
          return 1
        }
      fi
      STORAGE_DIR=$(zfs get -H -o value mountpoint "${pool}/kendrick-vms" 2>/dev/null)
      [[ -n "$STORAGE_DIR" && "$STORAGE_DIR" != "none" ]] || {
        err "Could not determine the ZFS dataset mountpoint."
        return 1
      }
      ;;
    LVM:*)
      local vg="${SELECTED_REF#LVM:}" lvname="kendrick_vms"
      if ! command -v lvs >/dev/null 2>&1 || ! command -v lvcreate >/dev/null 2>&1; then
        err "LVM tools are unavailable."
        return 1
      fi
      if ! lvs "/dev/${vg}/${lvname}" >/dev/null 2>&1; then
        warn "This creates an LVM logical volume using 90% of the VG's currently free extents."
        local confirm_lvm
        read -rp "  Continue with LVM volume creation? [y/N]: " confirm_lvm
        [[ "$confirm_lvm" =~ ^[Yy]$ ]] || {
          warn "LVM allocation cancelled."
          return 1
        }
        lvcreate -y -n "$lvname" -l 90%FREE "$vg" || {
          err "Could not create the LVM logical volume."
          return 1
        }
        if ! mkfs.ext4 -F "/dev/${vg}/${lvname}"; then
          err "Could not format the new LVM volume."
          return 1
        fi
      fi
      mkdir -p "/mnt/${lvname}"
      if ! mountpoint -q "/mnt/${lvname}"; then
        mount "/dev/${vg}/${lvname}" "/mnt/${lvname}" || {
          err "Could not mount the LVM volume."
          return 1
        }
      fi
      if ! grep -Fq "/dev/${vg}/${lvname} /mnt/${lvname}" /etc/fstab 2>/dev/null; then
        printf '/dev/%s/%s /mnt/%s ext4 defaults 0 2\n' "$vg" "$lvname" "$lvname" >> /etc/fstab
      fi
      STORAGE_DIR="/mnt/${lvname}"
      ;;
    DIR:*)
      local mnt="${SELECTED_REF#DIR:}"
      [[ "$mnt" == "/" ]] && STORAGE_DIR="/kendrick-vms" || STORAGE_DIR="${mnt%/}/kendrick-vms"
      ;;
    *)
      err "No valid storage location was selected."
      return 1
      ;;
  esac

  if ! mkdir -p "$STORAGE_DIR"; then
    err "Could not create storage directory: $STORAGE_DIR"
    return 1
  fi
  ok "VM disks will live under: ${BOLD}${STORAGE_DIR}${RESET}"
}

# ---------------------------------------------------------------------------
# Port selection
# ---------------------------------------------------------------------------
port_in_use() {
  local p="$1"
  ss -H -ltnu "sport = :${p}" 2>/dev/null | grep -q .
}

choose_port() {
  local default_port="$1" purpose="$2" p np
  while true; do
    read -rp "  Host port for ${purpose} [default ${default_port}, Enter = auto-pick]: " p
    if [[ -z "$p" ]]; then
      p="$default_port"
      while port_in_use "$p"; do
        ((p++))
        if (( p > 65535 )); then
          err "No available port found."
          return 1
        fi
      done
      info "Auto-selected port ${p} for ${purpose}."
      printf '%s\n' "$p"
      return 0
    fi

    if [[ ! "$p" =~ ^[0-9]+$ ]] || (( p < 1 || p > 65535 )); then
      warn "Enter a valid port between 1 and 65535."
      continue
    fi
    if port_in_use "$p"; then
      warn "Port ${p} is already in use."
      read -rp "  Enter another port (or press Enter to auto-pick next): " np
      if [[ -z "$np" ]]; then
        np="$p"
        while port_in_use "$np"; do
          ((np++))
          if (( np > 65535 )); then
            err "No available port found."
            return 1
          fi
        done
      fi
      p="$np"
      if [[ ! "$p" =~ ^[0-9]+$ ]] || (( p < 1 || p > 65535 )); then
        warn "Invalid port."
        continue
      fi
      port_in_use "$p" && { warn "Port ${p} is already in use."; continue; }
    fi
    printf '%s\n' "$p"
    return 0
  done
}

random_pass() {
  openssl rand -hex 10
}

normalize_size() {
  local raw num suffix mb
  raw=$(printf '%s' "$1" | tr -d '[:space:]')
  if [[ "$raw" =~ ^([0-9]+([.][0-9]+)?)[Gg]$ ]]; then
    num="${BASH_REMATCH[1]}"; suffix="G"
  elif [[ "$raw" =~ ^([0-9]+([.][0-9]+)?)[Mm]$ ]]; then
    num="${BASH_REMATCH[1]}"; suffix="M"
  elif [[ "$raw" =~ ^([0-9]+([.][0-9]+)?)$ ]]; then
    num="${BASH_REMATCH[1]}"; suffix="G"
  else
    return 1
  fi

  if [[ "$suffix" == "G" ]]; then
    if [[ "$num" =~ ^[0-9]+$ ]]; then
      (( num > 0 )) || return 1
      printf '%sG\n' "$num"
    else
      mb=$(awk -v g="$num" 'BEGIN {printf "%d", (g*1024)+0.5}')
      (( mb > 0 )) || return 1
      printf '%sM\n' "$mb"
    fi
  else
    mb=$(awk -v m="$num" 'BEGIN {printf "%d", m+0.5}')
    (( mb > 0 )) || return 1
    printf '%sM\n' "$mb"
  fi
}

valid_vm_name() {
  [[ "$1" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]{0,62}$ ]]
}

# ---------------------------------------------------------------------------
# ISO lookups
# ---------------------------------------------------------------------------
latest_ubuntu_iso() {
  local ver="$1" kind="$2"
  local idx="https://releases.ubuntu.com/${ver}/" pattern file
  if [[ "$kind" == "server" ]]; then
    pattern="ubuntu-${ver//./\\.}\\.[0-9]+(\\.[0-9]+)?-live-server-amd64\\.iso"
  else
    pattern="ubuntu-${ver//./\\.}\\.[0-9]+(\\.[0-9]+)?-desktop-amd64\\.iso"
  fi
  file=$(curl -fsSL "$idx" 2>/dev/null | grep -oE "$pattern" | sort -V | uniq | tail -1)
  [[ -n "$file" ]] && printf '%s%s\n' "$idx" "$file"
}

latest_debian_iso() {
  local major="$1" idx file
  if [[ "$major" == "12" ]]; then
    idx="https://cdimage.debian.org/cdimage/archive/latest-oldstable/amd64/iso-cd/"
  else
    idx="https://cdimage.debian.org/debian-cd/current/amd64/iso-cd/"
  fi
  file=$(curl -fsSL "$idx" 2>/dev/null |
    grep -oE "debian-${major}\.[0-9]+\.[0-9]+-amd64-netinst\.iso" |
    sort -V | uniq | tail -1)
  [[ -n "$file" ]] && printf '%s%s\n' "$idx" "$file"
}

# ---------------------------------------------------------------------------
# Common prompts
# ---------------------------------------------------------------------------
gather_common() {
  local default_name="$1" ram_raw cpu_raw disk_raw
  echo
  read -rp "  Name for this VM [default: ${default_name}]: " VM_NAME
  VM_NAME="${VM_NAME:-$default_name}"
  VM_NAME=$(printf '%s' "$VM_NAME" | tr -c 'A-Za-z0-9_.-' '-')
  VM_NAME="${VM_NAME%-}"
  if ! valid_vm_name "$VM_NAME"; then
    err "Invalid VM name. Use 1-63 letters, numbers, dots, underscores or hyphens."
    return 1
  fi
  if docker container inspect "$VM_NAME" >/dev/null 2>&1; then
    err "A Docker container named '${VM_NAME}' already exists."
    return 1
  fi

  read -rp "  RAM in GB (or e.g. 512M) [default 8]: " ram_raw
  VM_RAM=$(normalize_size "${ram_raw:-8}") || {
    warn "Couldn't parse RAM value; using 8G."
    VM_RAM="8G"
  }

  read -rp "  CPU cores [default 4]: " cpu_raw
  cpu_raw="${cpu_raw:-4}"
  if [[ ! "$cpu_raw" =~ ^[0-9]+$ ]] || (( cpu_raw < 1 || cpu_raw > 256 )); then
    warn "Invalid CPU count; using 4."
    cpu_raw=4
  fi
  VM_CPU="$cpu_raw"

  read -rp "  Disk size in GB (or e.g. 512M) [default 64]: " disk_raw
  VM_DISK=$(normalize_size "${disk_raw:-64}") || {
    warn "Couldn't parse disk value; using 64G."
    VM_DISK="64G"
  }

  read -rsp "  Account / root password (Enter = random secure password): " VM_PASS
  echo
  if [[ -z "$VM_PASS" ]]; then
    VM_PASS=$(random_pass)
    info "Generated password: ${BOLD}${VM_PASS}${RESET} (save this!)"
  fi

  WEB_PORT=$(choose_port 8006 "the web viewer") || return 1
}

# ---------------------------------------------------------------------------
# Container helpers
# ---------------------------------------------------------------------------
verify_running() {
  local name="$1" state
  sleep 3
  state=$(docker inspect -f '{{.State.Running}}' "$name" 2>/dev/null || true)
  if [[ "$state" == "true" ]]; then
    ok "Container is up and running."
    return 0
  fi
  err "Container '${name}' exited after starting. Recent logs:"
  docker logs --tail 30 "$name" 2>&1 | sed 's/^/    /' >&2
  warn "Container retained for debugging: docker logs ${name}"
  return 1
}

summary() {
  local name="$1" url="$2" note="$3" webauth="$4" extra="$5"
  echo
  line
  printf '  %b\n' "${GREEN}${BOLD}✔ ${name} is up and running${RESET}"
  printf '  %b\n' "${BOLD}Connect:${RESET}  $url"
  [[ -n "$webauth" ]] && printf '  %b\n' "${BOLD}Web auth:${RESET} $webauth"
  [[ -n "$extra" ]] && printf '  %b\n' "${BOLD}Note:${RESET}     $extra"
  printf '  %b\n' "${DIM}${note}${RESET}"
  printf '  %b\n' "${DIM}docker logs -f ${VM_NAME}   # watch boot/install progress${RESET}"
  printf '  %b\n' "${DIM}Restart policy: unless-stopped${RESET}"
  line
}

docker_kvm_args() {
  if [[ "$KVM_AVAILABLE" == "yes" ]]; then
    printf '%s\n' "--device=/dev/kvm"
  else
    warn "No /dev/kvm device. Starting without KVM acceleration; the image may not support this."
  fi
}

# ---------------------------------------------------------------------------
# Builders
# ---------------------------------------------------------------------------
run_windows10() {
  gather_common "win10-rdp" || return 1
  local rdp_port
  rdp_port=$(choose_port 3389 "RDP") || return 1
  choose_storage || return 1
  resolve_storage_dir || return 1

  local -a kvm_args=()
  [[ "$KVM_AVAILABLE" == "yes" ]] && kvm_args+=(--device=/dev/kvm)

  if ! docker run -d \
    --name "$VM_NAME" \
    --label kendrick.vm=true --label kendrick.os=windows10 \
    --hostname "$VM_NAME" \
    --privileged \
    "${kvm_args[@]}" \
    --device=/dev/net/tun \
    --cap-add NET_ADMIN \
    -p "${WEB_PORT}:8006" \
    -p "${rdp_port}:3389/tcp" \
    -p "${rdp_port}:3389/udp" \
    -e VERSION="10" \
    -e RAM_SIZE="${VM_RAM}" \
    -e CPU_CORES="${VM_CPU}" \
    -e DISK_SIZE="${VM_DISK}" \
    -e PASSWORD="${VM_PASS}" \
    -e PROTECT="Y" \
    -e USERNAME="kendrick" \
    -v "${STORAGE_DIR}/${VM_NAME}:/storage" \
    --restart unless-stopped \
    --stop-timeout 120 \
    dockurr/windows; then
    err "docker run failed — no VM was created."
    return 1
  fi

  verify_running "$VM_NAME" || return 1
  summary "Windows 10" "http://<this-host-ip>:${WEB_PORT}" \
    "Wait for Windows setup to finish in the browser, then connect using an RDP client." \
    "Web viewer / Windows account: kendrick / ${VM_PASS}" \
    "RDP port: ${rdp_port}"
}

run_generic_linux() {
  local default_name="$1" boot_value="$2" os_label="$3"
  gather_common "$default_name" || return 1
  choose_storage || return 1
  resolve_storage_dir || return 1

  local -a kvm_args=()
  [[ "$KVM_AVAILABLE" == "yes" ]] && kvm_args+=(--device=/dev/kvm)

  if ! docker run -d \
    --name "$VM_NAME" \
    --label kendrick.vm=true --label "kendrick.os=${os_label}" \
    --hostname "$VM_NAME" \
    --privileged \
    "${kvm_args[@]}" \
    --device=/dev/net/tun \
    --cap-add NET_ADMIN \
    -p "${WEB_PORT}:8006" \
    -e BOOT="$boot_value" \
    -e RAM_SIZE="${VM_RAM}" \
    -e CPU_CORES="${VM_CPU}" \
    -e DISK_SIZE="${VM_DISK}" \
    -e PROTECT="Y" \
    -e USERNAME="kendrick" \
    -e PASSWORD="${VM_PASS}" \
    -v "${STORAGE_DIR}/${VM_NAME}:/storage" \
    --restart unless-stopped \
    --stop-timeout 120 \
    qemux/qemu; then
    err "docker run failed — no VM was created."
    return 1
  fi

  verify_running "$VM_NAME" || return 1
  summary "$os_label" "http://<this-host-ip>:${WEB_PORT}" \
    "Open the web viewer and complete the operating-system installer. The installed system is stored persistently." \
    "Web viewer login: kendrick / ${VM_PASS}" \
    ""
}

run_proxmox() {
  local ram_raw cpu_raw ssh_choice ssh_enabled="N" ssh_port=""
  echo
  read -rp "  Name for this node [default: proxmox-ve]: " VM_NAME
  VM_NAME="${VM_NAME:-proxmox-ve}"
  VM_NAME=$(printf '%s' "$VM_NAME" | tr -c 'A-Za-z0-9_.-' '-')
  VM_NAME="${VM_NAME%-}"
  if ! valid_vm_name "$VM_NAME"; then
    err "Invalid container name."
    return 1
  fi
  if docker container inspect "$VM_NAME" >/dev/null 2>&1; then
    err "A Docker container named '${VM_NAME}' already exists."
    return 1
  fi

  read -rp "  RAM to allow this node [default 8]: " ram_raw
  VM_RAM=$(normalize_size "${ram_raw:-8}") || {
    warn "Invalid RAM value; using 8G."
    VM_RAM="8G"
  }
  read -rp "  CPU cores to allow [default 4]: " cpu_raw
  cpu_raw="${cpu_raw:-4}"
  if [[ ! "$cpu_raw" =~ ^[0-9]+$ ]] || (( cpu_raw < 1 || cpu_raw > 256 )); then
    warn "Invalid CPU count; using 4."
    cpu_raw=4
  fi
  VM_CPU="$cpu_raw"

  read -rsp "  root password (Enter = random secure password): " VM_PASS
  echo
  if [[ -z "$VM_PASS" ]]; then
    VM_PASS=$(random_pass)
    info "Generated password: ${BOLD}${VM_PASS}${RESET} (save this!)"
  fi

  WEB_PORT=$(choose_port 8006 "the Proxmox web UI") || return 1
  read -rp "  Enable SSH into this node? [y/N]: " ssh_choice
  [[ "$ssh_choice" =~ ^[Yy]$ ]] && ssh_enabled="Y"
  [[ "$ssh_enabled" == "Y" ]] && ssh_port=$(choose_port 2222 "SSH") || true

  choose_storage || return 1
  resolve_storage_dir || return 1

  local docker_mem="${VM_RAM,,}"
  local -a kvm_args=() args=(
    -d --name "$VM_NAME"
    --label kendrick.vm=true --label kendrick.os=proxmox-ve
    --hostname "$VM_NAME"
    --privileged
    --memory="$docker_mem"
    --cpus="$VM_CPU"
    -p "${WEB_PORT}:8006"
    -e PASSWORD="$VM_PASS"
    -e SSH="$ssh_enabled"
    -v "${STORAGE_DIR}/${VM_NAME}/vz:/var/lib/vz"
    -v "${STORAGE_DIR}/${VM_NAME}/pve-cluster:/var/lib/pve-cluster"
    --restart unless-stopped
    --stop-timeout 120
  )
  [[ "$KVM_AVAILABLE" == "yes" ]] && kvm_args+=(--device=/dev/kvm)
  args+=("${kvm_args[@]}")
  [[ "$ssh_enabled" == "Y" ]] && args+=(-p "${ssh_port}:22")

  if ! docker run "${args[@]}" dockurr/proxmox; then
    err "docker run failed — no Proxmox node was created."
    return 1
  fi

  verify_running "$VM_NAME" || return 1
  summary "Proxmox VE" "https://<this-host-ip>:${WEB_PORT}" \
    "The web UI uses HTTPS and may show a self-signed certificate warning. Nested KVM is needed for good performance for VMs created inside this node." \
    "Login: root / ${VM_PASS}" \
    "$( [[ "$ssh_enabled" == "Y" ]] && printf 'SSH port: %s' "$ssh_port" )"
}

# ---------------------------------------------------------------------------
# Management
# ---------------------------------------------------------------------------
list_vms() {
  echo
  docker ps -a --filter "label=kendrick.vm=true" \
    --format 'table {{.Names}}\t{{.Status}}\t{{.Label "kendrick.os"}}\t{{.Ports}}'
  echo
}

managed_container() {
  local name="$1" label
  label=$(docker inspect -f '{{ index .Config.Labels "kendrick.vm" }}' "$name" 2>/dev/null || true)
  [[ "$label" == "true" ]]
}

stop_vm() {
  list_vms
  local n
  read -rp "  Name of VM to stop: " n
  if ! managed_container "$n"; then
    err "That container is not managed by KENDRICK VM Deployer."
    return 1
  fi
  if docker stop "$n" >/dev/null; then
    ok "Stopped $n."
  else
    err "Could not stop $n."
    return 1
  fi
}

remove_vm() {
  list_vms
  local n confirm
  read -rp "  Name of VM to permanently remove: " n
  if ! managed_container "$n"; then
    err "That container is not managed by KENDRICK VM Deployer."
    return 1
  fi
  read -rp "  Type the name again to confirm container removal: " confirm
  if [[ "$n" == "$confirm" && -n "$n" ]]; then
    if docker rm -f "$n" >/dev/null; then
      ok "Removed container $n. Disk files were left in place."
      info "To remove its data too, manually delete its directory under your selected storage path."
    else
      err "Could not remove container $n."
      return 1
    fi
  else
    warn "Confirmation didn't match — nothing removed."
  fi
}

# ---------------------------------------------------------------------------
# OS menus
# ---------------------------------------------------------------------------
menu_ubuntu() {
  echo
  echo "  [1] Ubuntu 24.04 LTS (Noble)"
  echo "  [2] Ubuntu 22.04 LTS (Jammy)"
  local v ver e kind="desktop" url
  read -rp "  Pick a version: " v
  case "$v" in
    1|"") ver="24.04" ;;
    2) ver="22.04" ;;
    *) warn "Invalid Ubuntu version."; return 1 ;;
  esac
  echo "  [1] Desktop"
  echo "  [2] Server"
  read -rp "  Pick an edition: " e
  case "$e" in
    1|"") kind="desktop" ;;
    2) kind="server" ;;
    *) warn "Invalid edition."; return 1 ;;
  esac

  info "Looking up the current official Ubuntu ${ver} ${kind} ISO..."
  url=$(latest_ubuntu_iso "$ver" "$kind")
  if [[ -z "$url" ]]; then
    warn "Could not automatically find the ISO."
    read -rp "  Paste an ISO URL to use instead: " url
    [[ -n "$url" ]] || { err "No ISO URL — aborting."; return 1; }
  else
    ok "Using: $url"
  fi
  run_generic_linux "ubuntu-${ver}" "$url" "ubuntu-${ver}-${kind}"
}

menu_debian() {
  echo
  echo "  [1] Debian 12 (Bookworm)"
  echo "  [2] Debian 13 (Trixie)"
  local v major="12" url
  read -rp "  Pick a version: " v
  case "$v" in
    1|"") major="12" ;;
    2) major="13" ;;
    *) warn "Invalid Debian version."; return 1 ;;
  esac

  info "Looking up the current official Debian ${major} netinst ISO..."
  url=$(latest_debian_iso "$major")
  if [[ -z "$url" ]]; then
    warn "Could not automatically find the ISO."
    read -rp "  Paste an ISO URL to use instead: " url
    [[ -n "$url" ]] || { err "No ISO URL — aborting."; return 1; }
  else
    ok "Using: $url"
  fi
  run_generic_linux "debian-${major}" "$url" "debian-${major}"
}

menu_proxmox() {
  info "dockurr/proxmox is used for the Proxmox deployment."
  warn "Nested KVM on the physical host is recommended for good performance."
  run_proxmox
}

# ---------------------------------------------------------------------------
# Main menu
# ---------------------------------------------------------------------------
main() {
  require_root
  banner
  detect_os
  ensure_prereqs
  ensure_docker
  ensure_kvm

  while true; do
    echo
    printf '  %b\n' "${BOLD}${MAGENTA}What do you want to do?${RESET}"
    echo "  [1] Create a new VM"
    echo "  [2] List your VMs"
    echo "  [3] Stop a VM"
    echo "  [4] Remove a VM"
    echo "  [5] Exit"
    local action
    read -rp "  > " action || exit 0

    case "$action" in
      1)
        echo
        printf '  %b\n' "${BOLD}${MAGENTA}What do you want to make a VM of?${RESET}"
        echo "  [1] Windows 10 (RDP)"
        echo "  [2] Proxmox VE"
        echo "  [3] Ubuntu 24.04 / 22.04"
        echo "  [4] Debian 12 / 13"
        local os
        read -rp "  > " os
        case "$os" in
          1) run_windows10 ;;
          2) menu_proxmox ;;
          3) menu_ubuntu ;;
          4) menu_debian ;;
          *) warn "Not a valid option." ;;
        esac
        ;;
      2) list_vms ;;
      3) stop_vm ;;
      4) remove_vm ;;
      5)
        echo
        printf '  %b\n' "${CYAN}Catch you later. — Kendrick (github.com/kendrickcodes98)${RESET}"
        exit 0
        ;;
      *) warn "Not a valid option." ;;
    esac
  done
}

main "$@"
