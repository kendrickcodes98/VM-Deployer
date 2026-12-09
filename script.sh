#!/usr/bin/env bash
# Self-heal: if saved with Windows (CRLF) line endings, strip them and re-exec.
[ -z "${__KCRLF:-}" ] && [ "${BASH_SOURCE[0]}" = "$0" ] && [ -f "${BASH_SOURCE[0]}" ] && [ -r "${BASH_SOURCE[0]}" ] && __ktmp=$(mktemp) && tr -d '\r' < "${BASH_SOURCE[0]}" > "$__ktmp" && export __KCRLF=1 && exec bash "$__ktmp" "$@";
# ============================================================================
#  KENDRICK CODES — VM / RDP Deployer v2.3
#  github.com/kendrickcodes98
#
#  Spins up persistent, 24/7, auto-restarting VMs (Windows 10 RDP, Proxmox VE,
#  Ubuntu, Debian) inside Docker + QEMU/KVM, built on the dockur/windows and
#  dockur/qemu projects (https://github.com/dockur).
#
#  Runs as a normal, visible, labeled Docker container — manage it any time
#  with `docker ps`, `docker logs`, `docker stop`, etc.
# ============================================================================

# ---------------------------------------------------------------------------
# Style
# ---------------------------------------------------------------------------
if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
  BOLD=$(tput bold 2>/dev/null || true); DIM=$(tput dim 2>/dev/null || true)
  RESET=$(tput sgr0 2>/dev/null || true); CYAN=$(tput setaf 6 2>/dev/null || true)
  GREEN=$(tput setaf 2 2>/dev/null || true); YELLOW=$(tput setaf 3 2>/dev/null || true)
  RED=$(tput setaf 1 2>/dev/null || true); MAGENTA=$(tput setaf 5 2>/dev/null || true)
  BLUE=$(tput setaf 4 2>/dev/null || true)
else
  BOLD=""; DIM=""; RESET=""; CYAN=""; GREEN=""; YELLOW=""; RED=""; MAGENTA=""; BLUE=""
fi

## IMPORTANT: these print to STDERR (>&2) on purpose. Several functions below
## return their actual value via `echo` so the caller can do x=$(some_func).
## If these helpers printed to stdout instead, that captured output would get
## silently glued onto the real return value (exactly the bug that produced
## "invalid hostPort: <log line><newline>8006" earlier).
ok()    { echo -e "  ${GREEN}✔${RESET} $*" >&2; }
info()  { echo -e "  ${BLUE}➜${RESET} $*" >&2; }
warn()  { echo -e "  ${YELLOW}⚠${RESET} $*" >&2; }
err()   { echo -e "  ${RED}✘${RESET} $*" >&2; }
line()  { echo -e "${DIM}──────────────────────────────────────────────────────────────────${RESET}"; }

banner() {
  clear 2>/dev/null || true
  echo -e "${CYAN}${BOLD}"
  if command -v figlet &>/dev/null; then
    figlet -f slant "KENDRICK" 2>/dev/null
    figlet -f slant " CODES"   2>/dev/null
  else
    cat <<'BANNER'
 ╦╔═╔═╗╔╗╔╔╦╗╦═╗╦╔═╗╦╔═  ╔═╗╔═╗╔╦╗╔═╗╔═╗
 ╠╩╗║╣ ║║║ ║║╠╦╝║║  ╠╩╗  ║  ║ ║ ║║║╣ ╚═╗
 ╩ ╩╚═╝╝╚╝═╩╝╩╚═╩╚═╝╩ ╩  ╚═╝╚═╝═╩╝╚═╝╚═╝
BANNER
  fi
  echo -e "${RESET}${DIM}              VM / RDP DEPLOYER v2.4  •  github.com/kendrickcodes98${RESET}"
  line
}

# ---------------------------------------------------------------------------
# Pre-flight
# ---------------------------------------------------------------------------
require_root() {
  if [[ "$EUID" -ne 0 ]]; then
    err "Run this as root (sudo $0)."
    exit 1
  fi
}

detect_os() {
  if [[ -f /etc/os-release ]]; then
    . /etc/os-release
    HOST_PRETTY="$PRETTY_NAME"
  else
    HOST_PRETTY="Unknown Linux"
  fi
  IS_PROXMOX="no"
  [[ -d /etc/pve ]] && IS_PROXMOX="yes"
  info "Host: ${BOLD}${HOST_PRETTY}${RESET}$( [[ $IS_PROXMOX == yes ]] && echo " (Proxmox VE node detected)" )"
}

APT_UPDATED="no"
apt_update_once() {
  if [[ "$APT_UPDATED" == "no" ]]; then
    apt-get update -qq
    APT_UPDATED="yes"
  fi
}

ensure_prereqs() {
  local need=()
  for bin_pkg in "curl:curl" "wget:wget" "openssl:openssl" "ss:iproute2" "lsblk:util-linux" "kvm-ok:cpu-checker"; do
    local bin="${bin_pkg%%:*}" pkg="${bin_pkg##*:}"
    command -v "$bin" &>/dev/null || need+=("$pkg")
  done
  if [[ ${#need[@]} -gt 0 ]]; then
    info "Installing prerequisites: ${need[*]}"
    apt_update_once
    DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "${need[@]}" &>/dev/null
  fi
  ok "Prerequisites present."
}

ensure_docker() {
  if command -v docker &>/dev/null; then
    ok "Docker already installed."
  else
    info "Docker not found — installing (this can take a minute)..."
    apt_update_once
    DEBIAN_FRONTEND=noninteractive apt-get install -y -qq ca-certificates gnupg lsb-release &>/dev/null
    if curl -fsSL https://get.docker.com -o /tmp/get-docker.sh; then
      sh /tmp/get-docker.sh &>/dev/null
      rm -f /tmp/get-docker.sh
    else
      err "Could not reach get.docker.com — install Docker manually and re-run."
      exit 1
    fi
    ok "Docker installed."
  fi
  systemctl enable --now docker &>/dev/null
  ok "Docker service enabled on boot (containers will auto-start after a host reboot)."
}

KVM_DOCKER_ARGS=()
ensure_kvm() {
  if [[ -e /dev/kvm ]]; then
    KVM_DOCKER_ARGS=(--device=/dev/kvm)
    ok "KVM acceleration available (/dev/kvm present)."
    return
  fi
  warn "/dev/kvm not found — checking CPU virtualization support..."
  if grep -qE 'vmx|svm' /proc/cpuinfo; then
    modprobe kvm_intel 2>/dev/null || modprobe kvm_amd 2>/dev/null || true
    if [[ -e /dev/kvm ]]; then
      KVM_DOCKER_ARGS=(--device=/dev/kvm)
      ok "KVM module loaded."
    else
      warn "CPU supports virtualization but /dev/kvm still missing."
      warn "If this is itself a VM, enable 'nested virtualization' on the host hypervisor."
      KVM_DOCKER_ARGS=()
      warn "VMs will still run, just emulated (slow) instead of hardware-accelerated."
    fi
  else
    warn "No VT-x/AMD-V detected. Enable virtualization in BIOS/host settings, or VMs will run emulated (slow)."
  fi
}

# ---------------------------------------------------------------------------
# Storage picker — looks past df at raw block devices / LVM / ZFS, same idea
# as checking `lsblk` on a Proxmox node to see space `df -h` won't show you.
# ---------------------------------------------------------------------------
declare -a STOR_LABEL STOR_FREE STOR_REF

human_gb() { awk -v b="$1" 'BEGIN{printf "%.1f GB", b/1000/1000/1000}'; }

collect_storage() {
  STOR_LABEL=(); STOR_FREE=(); STOR_REF=()

  # Real mounted filesystems (what df sees, minus virtual fs noise)
  while IFS=$'\t' read -r mnt avail fstype; do
    [[ -z "$mnt" || -z "$avail" ]] && continue
    case "$fstype" in tmpfs|devtmpfs|squashfs|overlay|efivarfs) continue ;; esac
    STOR_LABEL+=("$mnt  (mounted, $fstype)")
    STOR_FREE+=("$avail")
    STOR_REF+=("DIR:$mnt")
  done < <(df -B1 --output=target,avail,fstype 2>/dev/null | tail -n +2 | awk '{print $1"\t"$2"\t"$3}' OFS=$'\t')

  # ZFS pools (space Proxmox keeps outside any df-visible mountpoint)
  if command -v zpool &>/dev/null; then
    while read -r pool free; do
      [[ -z "$pool" ]] && continue
      STOR_LABEL+=("zfs pool: $pool  (new dataset will be created)")
      STOR_FREE+=("$free")
      STOR_REF+=("ZFS:$pool")
    done < <(zpool list -Hp -o name,free 2>/dev/null)
  fi

  # LVM volume groups (same idea — thin pools that don't show in df)
  if command -v vgs &>/dev/null; then
    while read -r vg free; do
      vg=$(echo "$vg" | xargs); free=$(echo "$free" | xargs)
      [[ -z "$vg" ]] && continue
      STOR_LABEL+=("lvm vg: $vg  (new volume will be created)")
      STOR_FREE+=("$free")
      STOR_REF+=("LVM:$vg")
    done < <(vgs --noheadings --units b --nosuffix -o vg_name,vg_free 2>/dev/null)
  fi
}

choose_storage() {
  collect_storage
  if [[ ${#STOR_LABEL[@]} -eq 0 ]]; then
    err "No usable storage found via lsblk/df/zfs/lvm."
    exit 1
  fi

  echo
  info "Storage locations found on this host:"
  local best=0
  for i in "${!STOR_LABEL[@]}"; do
    printf "    [%d] %-48s free: %s\n" "$((i+1))" "${STOR_LABEL[$i]}" "$(human_gb "${STOR_FREE[$i]}")"
    (( STOR_FREE[i] > STOR_FREE[best] )) && best=$i
  done
  echo
  read -rp "  Pick a number, or press Enter to auto-pick the one with the most free space: " pick
  if [[ -z "$pick" ]]; then
    pick=$((best+1))
    info "Auto-selected [${pick}] ${STOR_LABEL[$best]}"
  fi
  local idx=$((pick-1))
  if [[ -z "${STOR_REF[$idx]:-}" ]]; then
    err "Invalid selection."
    exit 1
  fi
  SELECTED_REF="${STOR_REF[$idx]}"
}

resolve_storage_dir() {
  case "$SELECTED_REF" in
    ZFS:*)
      local pool="${SELECTED_REF#ZFS:}"
      zfs create -p "${pool}/kendrick-vms" 2>/dev/null || true
      STORAGE_DIR="/${pool}/kendrick-vms"
      ;;
    LVM:*)
      local vg="${SELECTED_REF#LVM:}" lvname="kendrick_vms"
      if ! lvs "/dev/${vg}/${lvname}" &>/dev/null; then
        lvcreate -n "$lvname" -l 90%FREE "$vg" &>/dev/null
        mkfs.ext4 -q "/dev/${vg}/${lvname}"
      fi
      mkdir -p "/mnt/${lvname}"
      mountpoint -q "/mnt/${lvname}" || mount "/dev/${vg}/${lvname}" "/mnt/${lvname}"
      grep -q "/dev/${vg}/${lvname}" /etc/fstab 2>/dev/null || \
        echo "/dev/${vg}/${lvname} /mnt/${lvname} ext4 defaults 0 2" >> /etc/fstab
      STORAGE_DIR="/mnt/${lvname}"
      ;;
    DIR:*)
      local mnt="${SELECTED_REF#DIR:}"
      mnt="${mnt%/}"   # strip a trailing slash (so root "/" becomes "", not "//kendrick-vms")
      STORAGE_DIR="${mnt}/kendrick-vms"
      ;;
  esac
  mkdir -p "$STORAGE_DIR"
  ok "VM disks will live under: ${BOLD}${STORAGE_DIR}${RESET}"
}

# ---------------------------------------------------------------------------
# Port picker
# ---------------------------------------------------------------------------
port_in_use() {
  local p="$1"
  if command -v ss &>/dev/null; then
    ss -ltn 2>/dev/null | awk '{print $4}' | grep -qE ":${p}\$"
  else
    (echo > "/dev/tcp/127.0.0.1/${p}") 2>/dev/null
  fi
}

choose_port() {
  local default_port="$1" purpose="$2" p np
  read -rp "  Host port for ${purpose} [default ${default_port}, Enter = auto-pick free port]: " p
  if [[ -z "$p" ]]; then
    p="$default_port"
    while port_in_use "$p"; do p=$((p+1)); done
    info "Auto-selected port ${p} for ${purpose}."
  else
    while port_in_use "$p"; do
      warn "Port ${p} is already in use."
      read -rp "  Enter another port for ${purpose} (Enter = auto-pick next free): " np
      if [[ -z "$np" ]]; then
        np="$p"; while port_in_use "$np"; do np=$((np+1)); done
      fi
      p="$np"
    done
  fi
  echo "$p"
}

random_pass() { openssl rand -base64 12 | tr -dc 'A-Za-z0-9' | head -c14; }

# dockurr/proxmox supports PASSWORD_HASH, which avoids PAM's plaintext
# chpasswd path that can fail on some image revisions.
password_hash() {
  openssl passwd -6 "$1"
}

# Turns user input into a valid whole-number size string for RAM_SIZE/DISK_SIZE.
# Bare number = GB (per the prompt). Accepts an explicit M/G suffix too.
# A fractional GB (e.g. "1.5") is converted to whole megabytes ("1536M")
# instead of producing something invalid like "1.5G".
normalize_size() {
  local raw num suffix mb
  raw=$(echo "$1" | tr -d '[:space:]')
  if [[ "$raw" =~ ^([0-9]+(\.[0-9]+)?)[Gg]$ ]]; then
    num="${BASH_REMATCH[1]}"; suffix="G"
  elif [[ "$raw" =~ ^([0-9]+(\.[0-9]+)?)[Mm]$ ]]; then
    num="${BASH_REMATCH[1]}"; suffix="M"
  elif [[ "$raw" =~ ^([0-9]+(\.[0-9]+)?)$ ]]; then
    num="${BASH_REMATCH[1]}"; suffix="G"
  else
    return 1
  fi

  if [[ "$suffix" == "G" ]]; then
    if [[ "$num" =~ ^[0-9]+$ ]]; then
      echo "${num}G"
    else
      mb=$(awk -v g="$num" 'BEGIN{printf "%d", (g*1024)+0.5}')
      echo "${mb}M"
    fi
  else
    mb=$(awk -v m="$num" 'BEGIN{printf "%d", m+0.5}')
    echo "${mb}M"
  fi
}

# ---------------------------------------------------------------------------
# ISO lookups — always resolve the *current* official ISO instead of hardcoding
# a filename that will go stale.
# ---------------------------------------------------------------------------
latest_ubuntu_iso() {
  local ver="$1" kind="$2" idx="https://releases.ubuntu.com/${ver}/" pattern file
  if [[ "$kind" == "server" ]]; then
    pattern="ubuntu-${ver//./\\.}\\.[0-9]+(\\.[0-9]+)?-live-server-amd64\\.iso"
  else
    pattern="ubuntu-${ver//./\\.}\\.[0-9]+(\\.[0-9]+)?-desktop-amd64\\.iso"
  fi
  file=$(curl -fsSL "$idx" 2>/dev/null | grep -oE "$pattern" | sort -V | uniq | tail -1)
  [[ -n "$file" ]] && echo "${idx}${file}"
}

latest_debian_iso() {
  local major="$1" idx file
  if [[ "$major" == "12" ]]; then
    idx="https://cdimage.debian.org/cdimage/archive/latest-oldstable/amd64/iso-cd/"
  else
    idx="https://cdimage.debian.org/debian-cd/current/amd64/iso-cd/"
  fi
  file=$(curl -fsSL "$idx" 2>/dev/null | grep -oE "debian-${major}\.[0-9]+\.[0-9]+-amd64-netinst\.iso" | sort -V | uniq | tail -1)
  [[ -n "$file" ]] && echo "${idx}${file}"
}

# ---------------------------------------------------------------------------
# Common prompts shared by every VM type
# ---------------------------------------------------------------------------
gather_common() {
  echo
  read -rp "  Name for this VM (used as container name + hostname) [default: ${1}]: " VM_NAME
  VM_NAME=${VM_NAME:-$1}
  VM_NAME=$(printf '%s' "$VM_NAME" | tr -cs '[:alnum:]_.-' '-' | sed -E 's/^-+//; s/-+$//')
  if [[ ! "$VM_NAME" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]{0,62}$ ]]; then
    err "Invalid VM name. Use 1-63 letters, numbers, dots, underscores or hyphens."
    return 1
  fi
  if docker container inspect "$VM_NAME" >/dev/null 2>&1; then
    err "A container named '${VM_NAME}' already exists. Choose another name or remove the old container first."
    return 1
  fi

  local ram_raw cpu_raw disk_raw
  read -rp "  RAM in GB — whole or fractional, or type e.g. 512M [default 8]: " ram_raw
  VM_RAM=$(normalize_size "${ram_raw:-8}") || { warn "Couldn't parse '${ram_raw}', using 8G."; VM_RAM="8G"; }

  read -rp "  CPU cores [default 4]: " cpu_raw; cpu_raw=${cpu_raw:-4}
  VM_CPU=$(awk -v c="$cpu_raw" 'BEGIN{v=c+0; if(v<1)v=1; printf "%d", v}')

  read -rp "  Disk size in GB — whole or fractional, or type e.g. 512M [default 64]: " disk_raw
  VM_DISK=$(normalize_size "${disk_raw:-64}") || { warn "Couldn't parse '${disk_raw}', using 64G."; VM_DISK="64G"; }

  read -rp "  Account / root password (Enter = random secure password): " VM_PASS
  if [[ -z "$VM_PASS" ]]; then
    VM_PASS=$(random_pass)
    info "Generated password: ${BOLD}${VM_PASS}${RESET}  (save this!)"
  fi

  WEB_PORT=$(choose_port 8006 "the web viewer (noVNC-style, watch/control the VM in a browser)")
}

# ---------------------------------------------------------------------------
# Builders per OS
# ---------------------------------------------------------------------------
run_windows10() {
  gather_common "win10-rdp" || return 1
  RDP_PORT=$(choose_port 3389 "RDP")
  choose_storage; resolve_storage_dir

  if ! docker run -d \
    --name "$VM_NAME" \
    --label kendrick.vm=true --label kendrick.os=windows10 \
    --hostname "$VM_NAME" \
    --privileged \
    "${KVM_DOCKER_ARGS[@]}" \
    --device=/dev/net/tun \
    --cap-add NET_ADMIN \
    -p "${WEB_PORT}:8006" \
    -p "${RDP_PORT}:3389/tcp" \
    -p "${RDP_PORT}:3389/udp" \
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
    err "docker run failed — no VM was started."
    if docker container inspect "$VM_NAME" >/dev/null 2>&1; then
      warn "A container named '${VM_NAME}' exists. Check it with: docker logs ${VM_NAME}"
    fi
    return 1
  fi

  if ! verify_running "$VM_NAME"; then return 1; fi

  summary "Windows 10 Pro" "http://<this-host-ip>:${WEB_PORT}" \
    "VirtIO drivers + RDP are configured automatically by the image — just watch it finish installing in the browser, then RDP straight to port ${RDP_PORT}." \
    "Web viewer login: kendrick / ${VM_PASS}   •   Windows account password: ${VM_PASS}" \
    "RDP port: ${RDP_PORT}"
}

run_generic_linux() {
  # args: vm_name_default  boot_value_or_url  label
  gather_common "$1" || return 1
  choose_storage; resolve_storage_dir

  if ! docker run -d \
    --name "$VM_NAME" \
    --label kendrick.vm=true --label "kendrick.os=$3" \
    --hostname "$VM_NAME" \
    --privileged \
    "${KVM_DOCKER_ARGS[@]}" \
    --device=/dev/net/tun \
    --cap-add NET_ADMIN \
    -p "${WEB_PORT}:8006" \
    -e BOOT="$2" \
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
    err "docker run failed — no VM was started."
    if docker container inspect "$VM_NAME" >/dev/null 2>&1; then
      warn "A container named '${VM_NAME}' exists. Check it with: docker logs ${VM_NAME}"
    fi
    return 1
  fi

  if ! verify_running "$VM_NAME"; then return 1; fi

  summary "$3" "http://<this-host-ip>:${WEB_PORT}" \
    "This boots the real installer ISO — open the web viewer and click through the install once (set your own root/user password there) just like installing on real hardware. It stays installed after that." \
    "Web viewer login: kendrick / ${VM_PASS}" \
    ""
}

# Proxmox VE gets its own builder: dockurr/proxmox is a ready-made Proxmox
# install, not an ISO to boot and click through — so it has no RAM_SIZE/
# DISK_SIZE/CPU_CORES env vars like the other images. RAM/CPU here are real
# Docker resource limits (--memory/--cpus) instead, and "disk" is just
# whatever free space sits at the storage path you pick, since VMs you later
# create inside Proxmox's own UI will live on that same path.
run_proxmox() {
  echo
  read -rp "  Name for this VM (used as container name + hostname) [default: proxmox-ve]: " VM_NAME
  VM_NAME=${VM_NAME:-proxmox-ve}
  VM_NAME=$(printf '%s' "$VM_NAME" | tr -cs '[:alnum:]_.-' '-' | sed -E 's/^-+//; s/-+$//')
  if [[ ! "$VM_NAME" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]{0,62}$ ]]; then
    err "Invalid VM name. Use 1-63 letters, numbers, dots, underscores or hyphens."
    return 1
  fi
  if docker container inspect "$VM_NAME" >/dev/null 2>&1; then
    local managed os_label state health
    managed=$(docker inspect -f '{{ index .Config.Labels "kendrick.vm" }}' "$VM_NAME" 2>/dev/null)
    os_label=$(docker inspect -f '{{ index .Config.Labels "kendrick.os" }}' "$VM_NAME" 2>/dev/null)
    state=$(docker inspect -f '{{.State.Status}}' "$VM_NAME" 2>/dev/null)
    health=$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' "$VM_NAME" 2>/dev/null)

    if [[ "$managed" == "true" && "$os_label" == "proxmox-ve" && ( "$state" == "restarting" || "$health" == "unhealthy" || "$state" == "exited" ) ]]; then
      warn "Found the failed Proxmox container '${VM_NAME}' (state: ${state}, health: ${health})."
      info "Recovering it automatically. Existing /var/lib/vz and /var/lib/pve-cluster data will be preserved."
      docker rm -f "$VM_NAME" >/dev/null || {
        err "Could not remove the failed container."
        return 1
      }
      ok "Failed container removed; persistent VM data was kept."
    else
      err "A container named '${VM_NAME}' already exists (state: ${state}, health: ${health})."
      warn "It was not removed because it is not clearly a failed managed Proxmox container."
      return 1
    fi
  fi

  local ram_raw cpu_raw
  read -rp "  RAM to allow this node, in GB — whole or fractional, or e.g. 512M [default 8]: " ram_raw
  VM_RAM=$(normalize_size "${ram_raw:-8}") || VM_RAM=""
  if [[ ! "$VM_RAM" =~ ^[0-9]+([.][0-9]+)?[GM]$ ]]; then
    warn "Couldn't parse RAM value '${ram_raw}'. Using 8G."
    VM_RAM="8G"
  fi
  read -rp "  CPU cores to allow [default 4]: " cpu_raw; cpu_raw=${cpu_raw:-4}
  VM_CPU=$(awk -v c="$cpu_raw" 'BEGIN{v=c+0; if(v<1)v=1; printf "%d", v}')

  while true; do
    read -rsp "  root password (minimum 12 characters; Enter = random secure password): " VM_PASS
    echo
    if [[ -z "$VM_PASS" ]]; then
      VM_PASS=$(random_pass)
      # Ensure generated passwords satisfy the same policy.
      while [[ ${#VM_PASS} -lt 16 ]]; do VM_PASS+=$(random_pass); done
      info "Generated password: ${BOLD}${VM_PASS}${RESET}  (save this!)"
      break
    fi
    if [[ ${#VM_PASS} -lt 12 ]]; then
      warn "Password is too short. Use at least 12 characters."
      continue
    fi
    if [[ "$VM_PASS" == *:* || "$VM_PASS" == *$'\\n'* || "$VM_PASS" == *$'\\r'* ]]; then
      warn "Password cannot contain a colon or line break."
      continue
    fi
    break
  done

  WEB_PORT=$(choose_port 8006 "the Proxmox web UI (this is HTTPS, not HTTP)")

  local ssh_choice SSH_ENABLED="N" SSH_PORT=""
  read -rp "  Enable SSH into this node? [y/N]: " ssh_choice
  [[ "$ssh_choice" =~ ^[Yy]$ ]] && SSH_ENABLED="Y"
  [[ "$SSH_ENABLED" == "Y" ]] && SSH_PORT=$(choose_port 2222 "SSH")

  choose_storage; resolve_storage_dir

  local docker_mem VM_PASS_HASH
  docker_mem="$(printf '%s' "${VM_RAM:-}" | tr '[:upper:]' '[:lower:]')"
  VM_PASS_HASH=$(password_hash "$VM_PASS") || {
    err "Could not generate a secure password hash."
    return 1
  }
  info "Checking for the latest dockurr/proxmox image..."
  if ! docker pull dockurr/proxmox:latest; then
    err "Could not update dockurr/proxmox. No new container was created."
    return 1
  fi
  if [[ ! "$docker_mem" =~ ^[0-9]+([.][0-9]+)?[gm]$ ]]; then
    err "RAM value is empty or invalid ('${VM_RAM:-unset}'). Refusing to run Docker."
    return 1
  fi
  local args=(
    -d --name "$VM_NAME"
    --label kendrick.vm=true --label kendrick.os=proxmox-ve
    --hostname "$VM_NAME"
    --privileged
    "${KVM_DOCKER_ARGS[@]}"
    --memory "$docker_mem" --cpus "$VM_CPU"
    -p "${WEB_PORT}:8006"
    -e PASSWORD_HASH="${VM_PASS_HASH}"
    -e SSH="${SSH_ENABLED}"
    -v "${STORAGE_DIR}/${VM_NAME}/vz:/var/lib/vz"
    -v "${STORAGE_DIR}/${VM_NAME}/pve-cluster:/var/lib/pve-cluster"
    --restart unless-stopped --stop-timeout 120
  )
  [[ "$SSH_ENABLED" == "Y" ]] && args+=(-p "${SSH_PORT}:22")

  if ! docker run "${args[@]}" dockurr/proxmox:latest; then
    err "docker run failed — no VM was started."
    if docker container inspect "$VM_NAME" >/dev/null 2>&1; then
      warn "A container named '${VM_NAME}' exists. Check it with: docker logs ${VM_NAME}"
    fi
    return 1
  fi

  # Verify that the intended password-hash mode really reached Docker.
  if ! docker inspect "$VM_NAME" --format '{{range .Config.Env}}{{println .}}{{end}}' |
       grep -q '^PASSWORD_HASH=.'; then
    err "Docker did not receive PASSWORD_HASH. Refusing to report a successful deployment."
    docker logs --tail 40 "$VM_NAME" 2>&1 | sed 's/^/    /' >&2
    return 1
  fi
  ok "Proxmox password hash passed to the container."

  if ! wait_for_proxmox "$VM_NAME" "$WEB_PORT"; then return 1; fi

  summary "Proxmox VE 9.3" "https://<this-host-ip>:${WEB_PORT}" \
    "It's genuinely ready to use — no installer to click through. The web UI is HTTPS with a self-signed cert, so your browser will warn you the first time; that's expected, just accept it. Nested virt inside the node needs nested KVM support from this physical host to be fast." \
    "Login: root / ${VM_PASS}" \
    "$( [[ $SSH_ENABLED == Y ]] && echo "SSH port: ${SSH_PORT}" )"
}

# Proxmox takes longer than a couple of seconds to start. Wait for the
# published web port to answer; .State.Running alone is not readiness.
wait_for_proxmox() {
  local name="$1" host_port="$2" timeout_seconds=600 elapsed=0 health=""
  echo
  info "Waiting for the Proxmox web service on host port ${host_port}..."
  info "First startup can take several minutes. Keep this terminal open."

  while (( elapsed < timeout_seconds )); do
    if ! docker inspect "$name" >/dev/null 2>&1; then
      err "Container '${name}' disappeared during startup."
      return 1
    fi

    local running
    running=$(docker inspect -f '{{.State.Running}}' "$name" 2>/dev/null)
    if [[ "$running" != "true" ]]; then
      err "Proxmox container stopped during startup. Recent logs:"
      docker logs --tail 60 "$name" 2>&1 | sed 's/^/    /' >&2
      return 1
    fi

    health=$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}no healthcheck{{end}}' "$name" 2>/dev/null)
    if curl -kLfSs --connect-timeout 2 --max-time 5 \
      "http://127.0.0.1:${host_port}/" -o /dev/null 2>/dev/null; then
      ok "Proxmox web service is responding on port ${host_port}."
      return 0
    fi

    if (( elapsed == 0 || elapsed % 30 == 0 )); then
      info "Still starting... ${elapsed}s elapsed (Docker health: ${health})."
    fi
    sleep 5
    elapsed=$((elapsed + 5))
  done

  err "Proxmox did not become reachable on port ${host_port} within ${timeout_seconds}s."
  echo
  warn "Container status:"
  docker ps -a --filter "name=^/${name}$" --format '    {{.Names}} | {{.Status}} | {{.Ports}}'
  warn "Recent Proxmox logs:"
  docker logs --tail 80 "$name" 2>&1 | sed 's/^/    /' >&2
  echo
  warn "The container was kept for diagnosis. Check it with:"
  echo "    docker logs -f ${name}"
  echo "    docker inspect ${name} --format '{{json .State.Health}}'"
  return 1
}

# docker run -d can exit 0 even if the container crashes a moment later
# (bad env var, image pull failure after start, etc). Actually check.
verify_running() {
  local name="$1"
  sleep 2
  local state
  state=$(docker inspect -f '{{.State.Running}}' "$name" 2>/dev/null)
  if [[ "$state" == "true" ]]; then
    ok "Container is up and running."
    return 0
  fi
  err "Container '${name}' exited right after starting. Something's wrong — last log lines:"
  docker logs --tail 20 "$name" 2>&1 | sed 's/^/    /' >&2
  warn "It's still there (not auto-removed) so you can debug: docker logs ${name}"
  return 1
}

summary() {
  local name="$1" url="$2" note="$3" webauth="$4" extra="$5"
  echo
  line
  echo -e "  ${GREEN}${BOLD}✔ ${name} is up and running${RESET}"
  echo -e "  ${BOLD}Connect:${RESET}  $url"
  [[ -n "$webauth" ]] && echo -e "  ${BOLD}Web auth:${RESET} $webauth"
  [[ -n "$extra" ]]   && echo -e "  ${BOLD}Note:${RESET}     $extra"
  echo -e "  ${DIM}${note}${RESET}"
  echo -e "  ${DIM}docker logs -f ${VM_NAME}   # watch boot/install progress${RESET}"
  echo -e "  ${DIM}Set to auto-restart on crash + after host reboot (restart: unless-stopped).${RESET}"
  line
}

# ---------------------------------------------------------------------------
# Management helpers
# ---------------------------------------------------------------------------
list_vms() {
  echo
  docker ps -a --filter "label=kendrick.vm=true" \
    --format "table {{.Names}}\t{{.Status}}\t{{.Label \"kendrick.os\"}}\t{{.Ports}}"
  echo
}

stop_vm() {
  list_vms
  read -rp "  Name of VM to stop: " n
  docker stop "$n" && ok "Stopped $n."
}

remove_vm() {
  list_vms
  read -rp "  Name of VM to permanently remove: " n
  if [[ -z "$n" ]] || ! docker inspect -f '{{ index .Config.Labels "kendrick.vm" }}' "$n" 2>/dev/null | grep -qx true; then
    err "That container is not managed by this toolkit."
    return 1
  fi
  read -rp "  Type the name again to confirm deletion: " confirm
  if [[ "$n" == "$confirm" && -n "$n" ]]; then
    docker rm -f "$n" >/dev/null
    ok "Removed container $n. VM disk files were kept; remove them separately only if you no longer need the data."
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
  read -rp "  Pick a version: " v
  local ver; [[ "$v" == "2" ]] && ver="22.04" || ver="24.04"
  echo "  [1] Desktop"
  echo "  [2] Server"
  read -rp "  Pick an edition: " e
  local kind="desktop"; [[ "$e" == "2" ]] && kind="server"

  info "Looking up the current official ${ver} ${kind} ISO..."
  local url; url=$(latest_ubuntu_iso "$ver" "$kind")
  if [[ -z "$url" ]]; then
    warn "Couldn't auto-resolve the ISO (no network, or releases.ubuntu.com layout changed)."
    read -rp "  Paste an ISO URL to use instead: " url
    [[ -z "$url" ]] && { err "No ISO URL — aborting."; return; }
  else
    ok "Using: $url"
  fi
  run_generic_linux "ubuntu-${ver}" "$url" "ubuntu-${ver}-${kind}"
}

menu_debian() {
  echo
  echo "  [1] Debian 12 (Bookworm)"
  echo "  [2] Debian 13 (Trixie)"
  read -rp "  Pick a version: " v
  local major="12"; [[ "$v" == "2" ]] && major="13"

  info "Looking up the current official Debian ${major} netinst ISO..."
  local url; url=$(latest_debian_iso "$major")
  if [[ -z "$url" ]]; then
    warn "Couldn't auto-resolve the ISO (no network, or cdimage.debian.org layout changed)."
    read -rp "  Paste an ISO URL to use instead: " url
    [[ -z "$url" ]] && { err "No ISO URL — aborting."; return; }
  else
    ok "Using: $url"
  fi
  run_generic_linux "debian-${major}" "$url" "debian-${major}"
}

menu_proxmox() {
  info "dockurr/proxmox runs Proxmox VE 9.3 directly — no ISO, no installer to click through."
  warn "Any VMs you later create inside Proxmox's own UI benefit from nested KVM on this"
  warn "physical host to run fast; without it they'll still work, just emulated (slow)."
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
    echo -e "  ${BOLD}${MAGENTA} MAIN MENU${RESET}"
    echo -e "  ${GREEN}[1]${RESET}  Create a new VM"
    echo -e "  ${GREEN}[2]${RESET}  List managed VMs"
    echo -e "  ${YELLOW}[3]${RESET}  Stop a VM"
    echo -e "  ${RED}[4]${RESET}  Remove a VM"
    echo -e "  ${DIM}[5]${RESET}  Exit"
    read -rp "  > " action
    case "$action" in
      1)
        echo
        echo -e "  ${BOLD}${MAGENTA}What do you want to make a VM of?${RESET}"
        echo "  [1] Windows 10 (RDP)"
        echo "  [2] Proxmox VE 9.3"
        echo "  [3] Ubuntu 24.04 / 22.04"
        echo "  [4] Debian 12 / 13"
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
      5) echo; echo -e "  ${CYAN}Catch you later. — Kendrick (github.com/kendrickcodes98)${RESET}"; exit 0 ;;
      *) warn "Not a valid option." ;;
    esac
  done
}

main "$@"
