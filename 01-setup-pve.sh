#!/usr/bin/env bash
#
# replicate-pve.sh — idempotent re-creation of the "lab-ip" Proxmox VE lab node.
#
# Replicates the hypervisor-side state captured from the reference node
# (PVE 8.x, standalone):
#   * no-subscription APT repositories (enterprise repos disabled)
#   * timezone
#   * the lab orchestrator /var/lib/lab-ip/lab.sh and its cloud-init guest.yml
#   * the "lab-ip-disks" dir storage (images,snippets)
#   * optionally the "lab-pbs" Proxmox Backup Server storage (needs a token secret)
#   * optionally runs `lab.sh setup` to download Alpine and create source VM 9251
#
# Re-runnable: every step checks current state and only converges toward the
# target, so running it twice makes no further changes.
#
# Usage (the token secret comes from 00-setup-pbs.sh):
#   sudo PBS_PASSWORD='<secret>' ./01-setup-pve.sh                 # PBS at default IP
#   sudo PBS_SERVER=<ip> PBS_PASSWORD='<secret>' ./01-setup-pve.sh # PBS elsewhere
#   sudo ./01-setup-pve.sh                                         # no PBS (local backups)
#
set -Eeuo pipefail
umask 022

############################ lab constants (hardcoded) ##########################
LAB_ROOT="/var/lib/lab-ip"
DISK_STORE="lab-ip-disks"
CONFIGURE_REPOS=1
SET_TIMEZONE="Asia/Ho_Chi_Minh"
RUN_SETUP=1
DEBIAN_SUITE="bookworm"
PBS_STORE="lab-pbs"
PBS_DATASTORE="lab-ip"
PBS_TOKENID="lab-ip@pbs!pve"
#################################################################################

####### set per run: the PBS server IP + the token secret from 00-setup-pbs #####
PBS_SERVER="${PBS_SERVER:-192.168.15.175}"
PBS_PASSWORD="${PBS_PASSWORD:-}"
# Fingerprint is auto-detected from ${PBS_SERVER}:8007 at runtime; override only
# if detection can't reach the server.
PBS_FINGERPRINT="${PBS_FINGERPRINT:-}"
#################################################################################

log()  { printf '\033[1;32m[*]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[!]\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[x]\033[0m %s\n' "$*" >&2; exit 1; }

preflight() {
    [[ $EUID -eq 0 ]]   || die 'Run as root on the new Proxmox VE node.'
    [[ -d /etc/pve ]]   || die '/etc/pve missing — this is not a Proxmox VE node.'
    local c
    for c in pvesm qm pvesh hostname; do
        command -v "$c" >/dev/null 2>&1 || die "required command not found: $c"
    done
}

# install_file DEST MODE  (content supplied on stdin)
# Compare-then-replace: only rewrites the file when the content actually differs.
install_file() {
    local dest=$1 mode=$2 tmp
    tmp=$(mktemp)
    cat >"$tmp"
    install -d -m 0700 "$(dirname "$dest")"
    if [[ -f $dest ]] && cmp -s "$tmp" "$dest"; then
        chmod "$mode" "$dest"
        rm -f "$tmp"
        log "unchanged: $dest"
    else
        install -m "$mode" "$tmp" "$dest"
        rm -f "$tmp"
        log "written:   $dest"
    fi
}

configure_repos() {
    if [[ $CONFIGURE_REPOS != 1 ]]; then
        log 'repo config disabled (CONFIGURE_REPOS=0)'
        return
    fi
    log 'Configuring no-subscription repositories (disabling enterprise repos)'
    local f
    for f in /etc/apt/sources.list.d/pve-enterprise.list \
             /etc/apt/sources.list.d/ceph.list; do
        # Idempotent: comment any still-active "deb" line; re-runs are a no-op.
        [[ -f $f ]] && sed -i -E 's|^[[:space:]]*deb[[:space:]]|#deb |' "$f"
    done
    # Declarative-by-overwrite: desired final content written every run.
    cat >/etc/apt/sources.list.d/pve-no-subscription.list <<EOF
deb http://download.proxmox.com/debian/pve ${DEBIAN_SUITE} pve-no-subscription
EOF
}

configure_timezone() {
    [[ -n $SET_TIMEZONE ]] || { log 'timezone step skipped (SET_TIMEZONE empty)'; return; }
    if [[ "$(cat /etc/timezone 2>/dev/null || true)" == "$SET_TIMEZONE" ]]; then
        log "timezone already $SET_TIMEZONE"
    else
        timedatectl set-timezone "$SET_TIMEZONE" && log "timezone set to $SET_TIMEZONE"
    fi
}

ensure_packages() {
    # lab.sh (host side) needs curl for the Alpine image download; everything
    # else it uses (perl+JSON::PP, flock, sha512sum, qm/pvesm/...) ships with PVE.
    command -v curl >/dev/null 2>&1 && { log 'curl present'; return; }
    log 'installing curl'
    apt-get update -qq && apt-get install -y --no-install-recommends curl
}

deploy_lab_files() {
    install -d -m 0700 "$LAB_ROOT"
    install_file "$LAB_ROOT/lab.sh" 0700 <<'LAB_SH_EOF'
#!/usr/bin/env bash
set -Eeuo pipefail
umask 077

root=/var/lib/lab-ip
disk_store=lab-ip-disks
vm=9251
restore_vm=${LAB_RESTORE_VMID:-9252}
backup_store=${LAB_BACKUP_STORAGE:-local}
uplink=${LAB_UPLINK:-vmbr0}
marker=lab-ip-managed

die() { printf '%s\n' "$*" >&2; exit 1; }
config_value() { qm config "$1" | sed -n "s/^$2: //p"; }
log() { printf '%s %s\n' "$(date -u +%FT%TZ)" "$*" | tee -a "$run/timeline.log"; }
owns_source() { [[ $(config_value "$vm" description) == "$marker" ]] || die "VM $vm is outside this lab"; }

verify_image() {
    local image=$1 checksum
    checksum=$(<"$image.sha512")
    [[ $checksum =~ ^[0-9a-fA-F]{128}$ ]] || return 1
    printf '%s  %s\n' "$checksum" "$image" | sha512sum -c -
}

guest() {
    local id=$1
    shift
    qm guest exec "$id" --timeout 20 -- /usr/local/sbin/lab-ip-app "$@" |
        perl -MJSON::PP -0777 -ne '
            $r = decode_json($_);
            print $r->{"out-data"} // "";
            print STDERR $r->{"err-data"} // "";
            exit(($r->{exited} && ($r->{exitcode} // 1) == 0) ? 0 : 1);
        '
}

wait_guest() {
    local id=$1
    for ((attempt=0; attempt<90; attempt++)); do
        if guest "$id" inspect 2>/dev/null; then return; fi
        sleep 2
    done
    die "VM $id did not report a healthy application. Check the Proxmox console and cloud-init-output.log."
}

setup() {
    local image=alpine-3.24.4-x86_64-cloudinit-r0.qcow2
    local index=https://dl-cdn.alpinelinux.org/alpine/v3.24/releases/cloud
    local imported
    install -d -m 0700 "$root/cache" "$root/storage/snippets"
    if ! pvesh get "/storage/$disk_store" >/dev/null 2>&1; then
        pvesm add dir "$disk_store" --path "$root/storage" --content images,snippets --nodes "$(hostname -s)"
    fi
    [[ $(pvesm path "$disk_store:snippets/lab-ip-guest.yml") == "$root/storage/snippets/lab-ip-guest.yml" ]] ||
        die "Storage ID $disk_store points outside the lab"

    if ! qm config "$vm" >/dev/null 2>&1; then
        pvesh get /cluster/nextid --vmid "$vm" >/dev/null
        (
            cd "$root/cache"
            if [[ ! -s $image || ! -s $image.sha512 ]] || ! verify_image "$image"; then
                curl -fsSL --retry 2 "$index/$image.sha512" -o "$image.sha512"
                curl -fsSL --retry 2 "$index/$image" -o "$image.part"
                mv "$image.part" "$image"
                verify_image "$image"
            fi
        )
        install -m 0600 "$root/guest.yml" "$root/storage/snippets/lab-ip-guest.yml"
        qm create "$vm" --name lab-ip-alpine --description "$marker" --memory 512 --cores 1 \
            --ostype l26 --agent enabled=1 --bios seabios --serial0 socket \
            --scsihw virtio-scsi-pci --net0 "virtio,bridge=$uplink" --ipconfig0 ip=dhcp \
            --cicustom "user=$disk_store:snippets/lab-ip-guest.yml" --ide2 "$disk_store:cloudinit"
        echo 'Created lab VM'
    fi
    owns_source
    [[ $(config_value "$vm" boot) != order=scsi1 ]] || die 'Run reset before provisioning a VM in fault state'
    if [[ -z $(config_value "$vm" scsi0) ]]; then
        imported=$(config_value "$vm" unused0)
        if [[ -z $imported ]]; then
            qm disk import "$vm" "$root/cache/$image" "$disk_store" --format qcow2
            imported=$(config_value "$vm" unused0)
        fi
        [[ $imported == "$disk_store:$vm/"*.qcow2 ]] || die 'Expected a dedicated QCOW2 disk'
        qm set "$vm" --scsi0 "$imported" --boot order=scsi0
    fi
    if [[ $(qm status "$vm") != 'status: running' ]]; then qm start "$vm"; fi
    wait_guest "$vm"
    if [[ -n $(config_value "$vm" net0) ]]; then
        qm shutdown "$vm" --timeout 40
        qm set "$vm" --delete net0,ipconfig0,cicustom,ide2
        qm start "$vm"
        wait_guest "$vm"
    fi
    echo "Lab VM $vm ready without a network interface"
}

list_backups() {
    pvesh get "/nodes/$(hostname -s)/storage/$backup_store/content" \
        --vmid "$vm" --content backup --output-format json |
        perl -MJSON::PP -0777 -ne 'print "$_->{volid}\n" for @{decode_json($_)}' | sort
}

backup() {
    owns_source
    [[ $(config_value "$vm" boot) == order=scsi0 && -z $(config_value "$vm" net0) ]] ||
        die 'The Alpine VM must boot from scsi0 and have no network interface'
    run=$(mktemp -d "$root/evidence/$(date -u +%Y%m%dT%H%M%SZ)-XXXXXX")
    guest "$vm" checkpoint
    guest "$vm" inspect | tee "$run/before.log"
    qm config "$vm" > "$run/source.conf"
    config_value "$vm" scsi0 > "$run/root-disk"
    list_backups > "$run/volumes-before"
    date +%s > "$run/backup-epoch"
    log "Backup starting on $backup_store"
    vzdump "$vm" --storage "$backup_store" --mode snapshot | tee "$run/backup.log"
    list_backups > "$run/volumes-after"
    comm -13 "$run/volumes-before" "$run/volumes-after" > "$run/backup-volume"
    [[ $(wc -l < "$run/backup-volume") -eq 1 ]] || die 'Could not uniquely identify the new backup'
    guest "$vm" post-backup
    guest "$vm" inspect | tee "$run/after-backup.log"
    printf '%s\n' "$run" > "$root/current-run"
    log "Backup available as $(cat "$run/backup-volume")"
}

fault() {
    owns_source
    [[ $(config_value "$vm" boot) == order=scsi0 && -z $(config_value "$vm" net0) ]] || die 'Expected the healthy isolated Alpine VM'
    [[ ! -e $run/incident-epoch ]] || die 'This run already has an incident'
    [[ $(config_value "$vm" scsi0) == "$(cat "$run/root-disk")" ]] || die 'Boot disk differs from the backed-up VM'
    grep -q '^post-backup|' "$run/after-backup.log"
    date +%s > "$run/incident-epoch"
    log 'Starting controlled boot failure'
    qm shutdown "$vm" --timeout 40
    if [[ -z $(config_value "$vm" scsi1) ]]; then
        qm set "$vm" --scsi1 "$disk_store:1,format=qcow2,backup=0"
    fi
    qm disk unlink "$vm" --idlist scsi0
    qm set "$vm" --boot order=scsi1
    qm config "$vm" > "$run/fault.conf"
    qm start "$vm"
    sleep 8
    if qm agent "$vm" ping > "$run/failed-boot.log" 2>&1; then die 'Guest agent answered despite the boot fault'; fi
    if ! perl -MPVE::QemuServer::Monitor -e 'PVE::QemuServer::Monitor::mon_cmd($ARGV[0], "screendump", filename => $ARGV[1], format => "png")' "$vm" "$run/failed-boot.png"; then
        echo 'Capture the BIOS error from the Proxmox console.' | tee -a "$run/failed-boot.log"
    fi
    log 'Guest agent unavailable with the blank QCOW2 as the boot device'
}

restore() {
    owns_source
    [[ -s $run/incident-epoch && -s $run/backup-volume ]] || die 'Run fault before restore'
    [[ $restore_vm =~ ^[0-9]{3,9}$ && $restore_vm != "$vm" ]] || die 'Choose a different restore VM ID'
    pvesh get /cluster/nextid --vmid "$restore_vm" >/dev/null
    local vol restored_at rpo rto
    vol=$(cat "$run/backup-volume")
    log "Restoring $vol as VM $restore_vm"
    qmrestore "$vol" "$restore_vm" --storage "$disk_store" --unique 1 | tee "$run/restore.log"
    qm set "$restore_vm" --name "lab-ip-recovered-$restore_vm"
    [[ -z $(config_value "$restore_vm" net0) ]] || die 'Unexpected restore network interface'
    qm start "$restore_vm"
    wait_guest "$restore_vm" | tee "$run/restored-health.log"
    restored_at=$(date +%s)
    diff -u "$run/before.log" "$run/restored-health.log"
    guest "$restore_vm" restore-db | tee "$run/restored-db.log"
    rpo=$(( $(cat "$run/incident-epoch") - $(cat "$run/backup-epoch") ))
    rto=$(( restored_at - $(cat "$run/incident-epoch") ))
    log "Recovery verified. Age of backup at incident=${rpo}s. Interruption to healthy HTTP=${rto}s."
}

reset() {
    owns_source
    local source_disk
    source_disk=$(cat "$run/root-disk")
    [[ $source_disk == "$disk_store:$vm/"*.qcow2* ]] || die 'Unexpected recorded disk'
    if [[ $(config_value "$vm" boot) == order=scsi1 && -z $(config_value "$vm" scsi0) ]]; then
        if [[ $(qm status "$vm") == 'status: running' ]]; then qm stop "$vm"; fi
        qm set "$vm" --scsi0 "$source_disk" --boot order=scsi0
    else
        [[ $(config_value "$vm" scsi0) == "$source_disk" && $(config_value "$vm" boot) == order=scsi0 ]] ||
            die 'Unexpected VM disk state. Inspect the saved source.conf and fault.conf.'
    fi
    if [[ $(qm status "$vm") != 'status: running' ]]; then qm start "$vm"; fi
    wait_guest "$vm"
}

[[ $EUID == 0 && -d /etc/pve ]] || die 'Run as root on the Proxmox VE lab node'
install -d -m 0700 "$root/evidence"
if [[ ${1:-} != --locked ]]; then
    # Keep the lock in flock so long-lived QEMU processes never inherit it.
    flock --nonblock --close --conflict-exit-code 86 "$root/lab.lock" bash "$0" --locked "$@" && exit 0
    status=$?
    [[ $status != 86 ]] || die 'Another lab command is running'
    exit "$status"
fi
shift
case ${1:-} in
    setup) setup ;;
    backup) backup ;;
    fault|restore|reset)
        [[ -s $root/current-run ]] || die 'Run backup first'
        run=$(cat "$root/current-run")
        "$1"
        ;;
    *) die 'Usage: lab.sh {setup|backup|fault|restore|reset}' ;;
esac

LAB_SH_EOF
    install_file "$LAB_ROOT/guest.yml" 0600 <<'GUEST_YML_EOF'
#cloud-config
hostname: lab-ip-alpine
preserve_hostname: false
disable_root: true
ssh_pwauth: false
chpasswd:
  expire: false
  users:
    - {name: root, type: text, password: labalpine}
packages:
  - sqlite
  - qemu-guest-agent
  - busybox-extras
  - bash
write_files:
  - path: /etc/cloud/cloud.cfg.d/90-lab-ip.cfg
    permissions: '0644'
    content: |
      datasource_list: [ NoCloud, None ]
  - path: /usr/local/sbin/lab-ip-app
    permissions: '0755'
    content: |
      #!/bin/sh
      set -eu
      data=/var/lib/lab-ip
      db=$data/app.db
      case "$1" in
        init)
          mkdir -p "$data/www/cgi-bin"
          sqlite3 -bail "$db" "CREATE TABLE IF NOT EXISTS orders (id TEXT PRIMARY KEY, item TEXT NOT NULL); INSERT OR IGNORE INTO orders VALUES ('pre-backup', 'Alpine');"
          sqlite3 -bail "$db" "CREATE TABLE IF NOT EXISTS catalog (sku TEXT PRIMARY KEY, name TEXT NOT NULL, price REAL NOT NULL); INSERT OR IGNORE INTO catalog (sku, name, price) VALUES ('ALP-STK', 'Alpine Sticker Pack', 3.5), ('ALP-MUG', 'Lab Ceramic Mug', 12.0), ('ALP-TEE', 'Backup Survivor Tee', 19.9), ('ALP-HOD', 'Incident Responder Hoodie', 42.0), ('ALP-CAP', 'Snapshot Cap', 15.25);"
          sqlite3 -bail "$db" "CREATE TABLE IF NOT EXISTS customers (id INTEGER PRIMARY KEY, name TEXT NOT NULL, city TEXT, vip INTEGER NOT NULL DEFAULT 0); INSERT OR IGNORE INTO customers (id, name, city, vip) VALUES (1, 'Mai Tran', 'Ha Noi', 1), (2, 'Linh Pham', 'Da Nang', 0), (3, 'Quang Le', 'Ho Chi Minh City', 1), (4, 'An Nguyen', 'Can Tho', 0);"
          printf '%s\n' 'LAB-IP workload configuration' > "$data/app.conf"
          ln -sf /usr/local/sbin/lab-ip-health "$data/www/cgi-bin/health"
          ;;
        checkpoint)
          sqlite3 -bail "$db" "DELETE FROM orders WHERE id = 'post-backup';"
          sqlite3 -bail "$db" ".backup '$data/checkpoint.db'"
          ;;
        post-backup)
          sqlite3 -bail "$db" "INSERT OR IGNORE INTO orders VALUES ('post-backup', 'After snapshot');"
          ;;
        inspect)
          cat /etc/alpine-release
          sha256sum "$data/app.conf"
          sqlite3 -bail "$db" 'SELECT id, item FROM orders ORDER BY id; PRAGMA integrity_check;'
          wget -qO- http://127.0.0.1:8080/cgi-bin/health
          ;;
        restore-db)
          test "$(sqlite3 -bail "$db" 'PRAGMA integrity_check;')" = ok
          test "$(sqlite3 -bail "$db" 'SELECT id FROM orders ORDER BY id;')" = pre-backup
          sqlite3 -bail "$data/restored.db" ".restore '$data/checkpoint.db'"
          test "$(sqlite3 -bail "$data/restored.db" 'PRAGMA integrity_check;')" = ok
          test "$(sqlite3 -bail "$data/restored.db" 'SELECT id FROM orders ORDER BY id;')" = pre-backup
          echo 'SQLite .restore: pre-backup present, post-backup absent, integrity_check=ok'
          ;;
        *) exit 2 ;;
      esac
  - path: /usr/local/sbin/lab-ip-health
    permissions: '0755'
    content: |
      #!/bin/sh
      if [ "$(sqlite3 -readonly /var/lib/lab-ip/app.db "SELECT item FROM orders WHERE id = 'pre-backup';")" = Alpine ]; then
        printf 'Content-Type: text/plain\r\n\r\nLAB_IP_HTTP_OK\n'
      else
        printf 'Status: 503 Service Unavailable\r\n\r\n'
      fi
  - path: /etc/init.d/lab-ip-http
    permissions: '0755'
    content: |
      #!/sbin/openrc-run
      description="Lab SQLite health endpoint"
      command=/bin/busybox-extras
      command_args="httpd -f -p 127.0.0.1:8080 -h /var/lib/lab-ip/www"
      command_background=true
      pidfile=/run/lab-ip-http.pid
  - path: /usr/local/sbin/lab-ip-finalize
    permissions: '0755'
    content: |
      #!/bin/sh
      set -eu
      # Make bash root's interactive login shell on the serial console, if present.
      if command -v bash >/dev/null 2>&1; then
        sed -i 's#^\(root:.*\):/bin/[^:]*$#\1:/bin/bash#' /etc/passwd
      fi
  - path: /root/.bash_profile
    permissions: '0644'
    content: |
      # Login shells (serial console) pull in the interactive config.
      [ -f "$HOME/.bashrc" ] && . "$HOME/.bashrc"
  - path: /root/.bashrc
    permissions: '0644'
    content: |
      # Lab-IP Alpine - interactive shell config
      case $- in *i*) ;; *) return ;; esac
      HISTSIZE=2000
      HISTCONTROL=ignoreboth
      export LANG=C.UTF-8
      PS1='\[\e[1;32m\]lab-ip\[\e[0m\]:\[\e[1;34m\]\w\[\e[0m\]\$ '
      alias ll='ls -lah'
      alias la='ls -A'
      alias df='df -h'
      alias health='wget -qO- http://127.0.0.1:8080/cgi-bin/health; echo'
      alias orders='sqlite3 -box /var/lib/lab-ip/app.db "SELECT * FROM orders;"'
      alias catalog='sqlite3 -box /var/lib/lab-ip/app.db "SELECT * FROM catalog ORDER BY price;"'
      alias customers='sqlite3 -box /var/lib/lab-ip/app.db "SELECT * FROM customers;"'
      labdb() { sqlite3 -box /var/lib/lab-ip/app.db "$@"; }
  - path: /etc/motd
    permissions: '0644'
    content: |
      ------------------------------------------------------------
       Lab-IP Alpine workload  -  SQLite order service on :8080
       Sample tables : orders | catalog | customers
       Handy aliases : orders  catalog  customers  health
       Raw SQL       : labdb "SELECT ..."
      ------------------------------------------------------------
runcmd:
  - [/usr/local/sbin/lab-ip-app, init]
  - [/usr/local/sbin/lab-ip-finalize]
  - [rc-update, add, lab-ip-http, default]
  - [rc-service, lab-ip-http, start]
  - [rc-update, add, qemu-guest-agent, default]
  - [rc-service, qemu-guest-agent, start]

GUEST_YML_EOF
}

ensure_dir_storage() {
    install -d -m 0700 "$LAB_ROOT/storage/snippets"
    if pvesh get "/storage/$DISK_STORE" >/dev/null 2>&1; then
        log "storage '$DISK_STORE' already defined"
    else
        pvesm add dir "$DISK_STORE" \
            --path "$LAB_ROOT/storage" \
            --content images,snippets \
            --nodes "$(hostname -s)"
        log "storage '$DISK_STORE' created"
    fi
}

ensure_pbs_storage() {
    if [[ -z $PBS_PASSWORD ]]; then
        warn "PBS_PASSWORD not set -> skipping '$PBS_STORE'."
        warn "  lab.sh falls back to local backups (LAB_BACKUP_STORAGE=local)."
        warn "  To wire it up: mint a token secret on the PBS, then re-run with"
        warn "  PBS_PASSWORD='<secret>' $0"
        return
    fi
    if pvesh get "/storage/$PBS_STORE" >/dev/null 2>&1; then
        log "storage '$PBS_STORE' already defined (leaving its secret untouched)"
        return
    fi
    local fp="$PBS_FINGERPRINT"
    if [[ -z $fp ]]; then
        log "detecting PBS certificate fingerprint from ${PBS_SERVER}:8007"
        fp=$(openssl s_client -connect "${PBS_SERVER}:8007" </dev/null 2>/dev/null \
             | openssl x509 -noout -fingerprint -sha256 2>/dev/null \
             | sed 's/^.*=//' | tr 'A-Z' 'a-z')
        [[ $fp == *:*:* ]] || die "could not detect PBS fingerprint from ${PBS_SERVER}:8007 — is the PBS reachable? (override with PBS_FINGERPRINT=...)"
    fi
    pvesm add pbs "$PBS_STORE" \
        --server "$PBS_SERVER" \
        --datastore "$PBS_DATASTORE" \
        --username "$PBS_TOKENID" \
        --password "$PBS_PASSWORD" \
        --fingerprint "$fp" \
        --content backup
    log "storage '$PBS_STORE' created (server $PBS_SERVER, datastore $PBS_DATASTORE)"
}

run_setup() {
    if [[ $RUN_SETUP != 1 ]]; then
        log 'skipping lab.sh setup (RUN_SETUP=0)'
        return
    fi
    log 'Running lab.sh setup — downloads Alpine cloud image and builds source VM 9251'
    log '(idempotent: lab.sh no-ops if VM 9251 already exists and is healthy)'
    "$LAB_ROOT/lab.sh" setup
}

main() {
    preflight
    log "Replicating the lab-ip Proxmox VE platform on node '$(hostname -s)'"
    configure_repos
    configure_timezone
    ensure_packages
    deploy_lab_files
    ensure_dir_storage
    ensure_pbs_storage
    run_setup
    cat <<EOF

$(printf '\033[1;32m[*]\033[0m') Done. VM 9251 (lab-ip-alpine) is running.
EOF
}

main "$@"
