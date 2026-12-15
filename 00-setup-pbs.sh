#!/usr/bin/env bash
#
# replicate-pbs.sh — idempotent re-creation of the "lab-ip" Proxmox Backup Server.
#
# Replicates the backup-server-side state captured from the reference PBS
# (Proxmox Backup Server 4.x, standalone):
#   * datastore "lab-ip" at /var/lib/lab-ip/datastore
#   * user       "lab-ip@pbs"      (native pbs realm)
#   * API token  "lab-ip@pbs!pve"  (secret minted fresh and printed ONCE)
#   * ACL: DatastoreBackup on /datastore/lab-ip for both the user and the token
#
# Re-runnable: existing objects are detected and left alone. A token secret is
# write-only in PBS (stored hashed), so on a re-run an existing token is kept as
# is and no secret is printed — pass ROTATE_TOKEN=1 to delete and re-mint it.
#
# Usage:
#   sudo ./00-setup-pbs.sh
#   sudo ROTATE_TOKEN=1 ./00-setup-pbs.sh         # force a new token secret
#
# The printed token secret is what 01-setup-pve.sh needs:
#   sudo PBS_PASSWORD='<printed secret>' ./01-setup-pve.sh
#
set -Eeuo pipefail
umask 022

############################ lab constants (hardcoded) ##########################
DATASTORE="lab-ip"
DATASTORE_PATH="/var/lib/lab-ip/datastore"
USERID="lab-ip@pbs"            # realm 'pbs' is the native PBS realm
TOKEN_NAME="pve"               # full token id => lab-ip@pbs!pve
ROLE="DatastoreBackup"
#################################################################################

# Only runtime knob: ROTATE_TOKEN=1 deletes + re-mints an existing token.
ROTATE_TOKEN="${ROTATE_TOKEN:-0}"

TOKENID="${USERID}!${TOKEN_NAME}"
ACL_PATH="/datastore/${DATASTORE}"
PBM=proxmox-backup-manager

log()  { printf '\033[1;32m[*]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[!]\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[x]\033[0m %s\n' "$*" >&2; exit 1; }

preflight() {
    [[ $EUID -eq 0 ]] || die 'Run as root on the new Proxmox Backup Server node.'
    command -v "$PBM" >/dev/null 2>&1 || die "$PBM not found — this is not a PBS node."
}

ensure_datastore() {
    if $PBM datastore list --output-format json 2>/dev/null \
         | grep -q "\"name\":\"${DATASTORE}\""; then
        log "datastore '${DATASTORE}' already exists"
    else
        install -d -m 0755 "$DATASTORE_PATH"
        log "creating datastore '${DATASTORE}' at ${DATASTORE_PATH} (initialising chunk store)"
        $PBM datastore create "$DATASTORE" "$DATASTORE_PATH"
    fi
}

ensure_user() {
    if $PBM user list --output-format json 2>/dev/null \
         | grep -q "\"userid\":\"${USERID}\""; then
        log "user '${USERID}' already exists"
    else
        log "creating user '${USERID}'"
        $PBM user create "$USERID"
    fi
}

ensure_token() {
    local exists=0
    if $PBM user list-tokens "$USERID" --output-format json 2>/dev/null \
         | grep -q "\"tokenid\":\"${TOKENID}\""; then
        exists=1
    fi

    if [[ $exists == 1 && $ROTATE_TOKEN != 1 ]]; then
        warn "token '${TOKENID}' already exists; its secret is write-only and cannot be"
        warn "re-read. Re-run with ROTATE_TOKEN=1 to mint a new secret, or reuse the"
        warn "secret you saved when it was first created."
        return
    fi

    if [[ $exists == 1 && $ROTATE_TOKEN == 1 ]]; then
        log "rotating token '${TOKENID}' (deleting old one)"
        $PBM user delete-token "$USERID" "$TOKEN_NAME"
    fi

    log "generating token '${TOKENID}'"
    local out secret
    # NB: generate-token does NOT accept --output-format; it prints pretty JSON:
    #   Result: {
    #     "tokenid": "...",
    #     "value": "<secret>"
    #   }
    out=$($PBM user generate-token "$USERID" "$TOKEN_NAME")
    secret=$(printf '%s\n' "$out" | sed -n 's/.*"value"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')
    [[ -n $secret ]] || die "could not parse token secret from: $out"

    printf '\n\033[1;36m========================================================================\033[0m\n'
    printf '\033[1;36m NEW TOKEN SECRET for %s (shown ONCE — save it now):\033[0m\n' "$TOKENID"
    printf '\033[1;37m   %s\033[0m\n' "$secret"
    printf '\033[1;36m Wire the PVE node to this PBS with:\033[0m\n'
    printf "   sudo PBS_PASSWORD='%s' ./01-setup-pve.sh\n" "$secret"
    printf '\033[1;36m========================================================================\033[0m\n\n'
}

ensure_acl() {
    # acl update is declarative (sets, never appends) -> safe to run every time.
    log "granting ${ROLE} on ${ACL_PATH} to user and token"
    $PBM acl update "$ACL_PATH" "$ROLE" --auth-id "$USERID"
    $PBM acl update "$ACL_PATH" "$ROLE" --auth-id "$TOKENID"
}

main() {
    preflight
    log "Replicating the lab-ip Proxmox Backup Server on $(hostname -s)"
    ensure_datastore
    ensure_user
    ensure_token
    ensure_acl
    log 'Done. PBS datastore, user, token and ACL are in place.'
    log "Fingerprint for the PVE storage (also printable via: ${PBM} cert info):"
    "$PBM" cert info 2>/dev/null | grep -i fingerprint || true
}

main "$@"
