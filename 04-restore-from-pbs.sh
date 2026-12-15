#!/usr/bin/env bash
#
# 04-restore-from-pbs.sh  —  recover from the simulated attack.
#
# 1. Restores the lab VM from its latest Proxmox Backup Server snapshot
#    (overwriting the wiped disk), then boots and health-checks it.
# 2. Cleans the attacker's tampering on the HOST (bashrc banner,
#    /etc/profile.d banner, ransom note).
#
# Run on the PVE node:  ./04-restore-from-pbs.sh
#   VMID=9251 PBS_STORE=lab-pbs DISK_STORE=lab-ip-disks ./04-restore-from-pbs.sh
#
set -Eeuo pipefail

VMID="${VMID:-9251}"
PBS_STORE="${PBS_STORE:-lab-pbs}"
DISK_STORE="${DISK_STORE:-lab-ip-disks}"
BASHRC="${TARGET_BASHRC:-/root/.bashrc}"
PROFILE_D="/etc/profile.d/zzz-lab-ip-pwned.sh"
RANSOM_NOTE="/root/README_RESTORE_YOUR_FILES.txt"
MARK_BEGIN="# >>> lab-ip-demo attacker banner >>>"
MARK_END="# <<< lab-ip-demo attacker banner <<<"

log(){ printf '\033[1;32m[restore]\033[0m %s\n' "$*"; }
die(){ printf '\033[1;31m[restore]\033[0m %s\n' "$*" >&2; exit 1; }

[[ $EUID -eq 0 && -d /etc/pve ]] || die "Run as root on a Proxmox VE node."
command -v qmrestore >/dev/null || die "qmrestore not found — not a PVE node."

# --- 1) pick the newest backup of this VM on PBS -------------------------
log "looking for the latest '$PBS_STORE' backup of VM $VMID ..."
volid=$(pvesm list "$PBS_STORE" --vmid "$VMID" --content backup 2>/dev/null \
        | awk 'NR>1 {print $1}' | sort | tail -1)
[[ -n $volid ]] || die "No backup of VM $VMID found on '$PBS_STORE'. Did you run 02-backup-to-pbs.sh?"
log "restore point: $volid"

# --- 2) stop (if up) and restore, overwriting the wiped VM ---------------
if [[ $(qm status "$VMID" 2>/dev/null) == *running* ]]; then
    log "stopping VM $VMID"
    qm stop "$VMID" --skiplock 1 >/dev/null 2>&1 || qm stop "$VMID" >/dev/null 2>&1 || true
    sleep 2
fi
log "restoring (this overwrites the destroyed disk) ..."
qmrestore "$volid" "$VMID" --storage "$DISK_STORE" --force 1

# --- 3) clean the attacker's tampering on the host -----------------------
if [[ -f $BASHRC ]]; then
    sed -i "/$MARK_BEGIN/,/$MARK_END/d" "$BASHRC" 2>/dev/null || true
    log "cleaned attacker banner from $BASHRC"
fi
[[ -f $PROFILE_D ]]  && { rm -f "$PROFILE_D";  log "removed $PROFILE_D"; }
[[ -f $RANSOM_NOTE ]] && { rm -f "$RANSOM_NOTE"; log "removed $RANSOM_NOTE"; }

# --- 4) boot and verify --------------------------------------------------
log "starting VM $VMID"
qm start "$VMID"
log "waiting for the guest application to report healthy ..."
for i in $(seq 1 60); do
    out=$(qm guest exec "$VMID" --timeout 15 -- /usr/local/sbin/lab-ip-app inspect 2>/dev/null || true)
    if printf '%s' "$out" | grep -q LAB_IP_HTTP_OK; then
        log "RECOVERED. Guest is healthy:"
        printf '%s\n' "$out" | perl -MJSON::PP -0777 -ne 'print decode_json($_)->{"out-data"}//""' 2>/dev/null \
            || printf '%s\n' "$out"
        exit 0
    fi
    sleep 2
done
die "VM $VMID started but did not report healthy in time — check the console."
