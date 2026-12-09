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
