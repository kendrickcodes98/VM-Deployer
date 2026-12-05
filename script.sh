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
