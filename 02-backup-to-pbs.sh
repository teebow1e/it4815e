#!/usr/bin/env bash
#
# 02-backup-to-pbs.sh — what the "normal admin" does before the attack.
#
# Takes a snapshot backup of the lab VM (9251) to the Proxmox Backup Server.
# This is the restore point you will recover from after the simulated attack.
#
# Run on the PVE node:  ./02-backup-to-pbs.sh
#
set -Eeuo pipefail
LAB_SH="${LAB_SH:-/var/lib/lab-ip/lab.sh}"
BACKUP_STORAGE="${LAB_BACKUP_STORAGE:-lab-pbs}"

[[ -x $LAB_SH ]] || { echo "ERROR: $LAB_SH not found — run 01-setup-pve.sh first." >&2; exit 1; }

echo "[*] Backing up the lab VM to '$BACKUP_STORAGE' ..."
LAB_BACKUP_STORAGE="$BACKUP_STORAGE" "$LAB_SH" backup
echo "[*] Backup complete. Restore points on '$BACKUP_STORAGE':"
pvesm list "$BACKUP_STORAGE" --vmid 9251 --content backup 2>/dev/null || true
