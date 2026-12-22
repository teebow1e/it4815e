# Lab-IP demo — Proxmox + PBS wiper incident & recovery

A self-contained classroom demo: stand up a Proxmox VE node with a small Alpine
workload VM, back it up to a Proxmox Backup Server, simulate an attacker who
destroys every VM disk from the node shell, then recover cleanly from PBS.

For the repository layout see [README.md](README.md). For setup options and
troubleshooting of the Ansible part see [1-setup/README.md](1-setup/README.md).

## Hosts

| Role | Address (default) | Requirement |
|---|---|---|
| PVE node | `192.168.15.174` | Freshly ISO-installed Proxmox VE 8 (Debian 12 "bookworm") |
| PBS node | `192.168.15.175` | Freshly ISO-installed Proxmox Backup Server 4 |

The playbooks configure already-installed hosts; they do not install the OS.
Change the addresses in [1-setup/inventory.ini](1-setup/inventory.ini).

## Demo flow

| Step | What | Where | Command |
|---|---|---|---|
| 1 | Setup | Control machine | `1-setup/` playbooks (see below) |
| 2 | Normal operation | PVE UI / VM console | — |
| 3 | Back up to PBS | PVE node | `vzdump` (see below) |
| 4 | The attack | PVE node | `2-scripts/simulated-rans.sh --confirm` |
| 5 | The victim discovers it | PVE UI | — |
| 6 | Recover from PBS | PVE node | `3-reference/restore-from-pbs.sh` |

### 1. Setup

From `1-setup/` on a machine with `uv`:

```bash
uvx --from ansible-core ansible-playbook -i inventory.ini site.yml -k
```

This runs both playbooks in order:

- `00-setup-pbs.yml` creates datastore `lab-ip`, user `lab-ip@pbs`, token
  `lab-ip@pbs!pve` and grants `DatastoreBackup` on `/datastore/lab-ip`.
- `01-setup-pve.yml` switches to the no-subscription repos, sets the time zone,
  adds the `lab-ip-disks` and `lab-pbs` storages, and builds Alpine VM `9251`
  (`lab-ip-alpine`) with sample SQLite data.

There is no manual copy-paste of the token secret or fingerprint: Ansible reads
the fingerprint over SSH, passes the secret to `pvesm` on stdin, and deletes the
staged secret once PVE can reach the datastore. Re-running is idempotent
(`changed=0`). All options (`use_pbs`, `run_setup`, `uplink`, `rotate_token`) are
in [1-setup/README.md](1-setup/README.md).

The finished VM is deliberately **isolated**: after first boot the playbook
removes its NIC and cloud-init drive, so it is reachable only through the QEMU
Guest Agent and the serial console.

### 2. Show it working (normal operation)

- In the PVE web UI, VM **9251 `lab-ip-alpine`** is running.
- Open its console (or `qm terminal 9251`, login `root` / `labalpine`). You get
  the themed prompt and MOTD. Try the aliases:
  ```
  orders        # the control table
  catalog       # sample product data
  customers     # sample customer data
  health        # LAB_IP_HTTP_OK from the in-guest service
  ```
- From the PVE node: `qm guest exec 9251 -- /usr/local/sbin/lab-ip-app inspect`
  should end with `ok` and `LAB_IP_HTTP_OK`.

### 3. Back it up to PBS

On the PVE node, take a snapshot backup of VM 9251 to the `lab-pbs` storage:

```bash
vzdump 9251 --storage lab-pbs --mode snapshot
```

Show the new snapshot under **PBS → Datastore `lab-ip` → Content**.

> `3-reference/backup-to-pbs.sh` wraps this step, but it calls
> `/var/lib/lab-ip/lab.sh`, which only the retired `01-setup-pve.sh` created.
> The Ansible setup does not install it, so use the `vzdump` command above.

### 4. The attack

> "An attacker phished an admin, logged into the Proxmox dashboard, opened the
> node Shell, and pasted this."

```bash
./2-scripts/simulated-rans.sh --confirm
```

It refuses to run without `--confirm`, and must run as root on a PVE node. It:

1. stops every VM on the node;
2. zeroes the first **2 MiB** of every VM disk (the QCOW2 header);
3. appends a ransom banner to `/root/.bashrc` and writes
   `/etc/profile.d/zzz-lab-ip-pwned.sh`, so the banner shows in SSH and in the
   dashboard shell;
4. drops `/root/README_RESTORE_YOUR_FILES.txt`.

Wipe size, contact and victim ID are hard-coded in the script; edit the
variables at its top to change them.

### 5. The victim discovers it

- As the normal admin, try to start VM 9251 in the UI → **it fails to boot**
  (QCOW2 header destroyed).
- Open **node → Shell** → the attacker's **ransom banner** greets you, and the
  note is in `/root/README_RESTORE_YOUR_FILES.txt`.

### 6. Recover from PBS

```bash
./3-reference/restore-from-pbs.sh
```

It finds the newest `lab-pbs` backup of the VM, stops the VM if running,
restores it over the wiped disk with `qmrestore --force`, removes
`/etc/profile.d/zzz-lab-ip-pwned.sh` and the ransom note, starts the VM, and
waits (up to ~2 minutes) for `LAB_IP_HTTP_OK`.

Open the VM console again: `orders`, `catalog` and `customers` and the normal
shell are back. **"Backups win."**

Override defaults with environment variables:

```bash
VMID=9251 PBS_STORE=lab-pbs DISK_STORE=lab-ip-disks ./3-reference/restore-from-pbs.sh
```

> **Known gap:** the restore script strips the banner from `/root/.bashrc` using
> start/end marker lines, but the current `simulated-rans.sh` appends the banner
> without markers. The banner therefore survives in `/root/.bashrc` after
> recovery. Remove it by hand (it is the block of `echo` lines at the end of the
> file) or restore a clean `.bashrc` before the next run.

## Notes

- `simulated-rans.sh` is destructive by design: every change is recoverable
  through step 6 (VM) plus the host cleanup above.
- Headers and a few messages inside `3-reference/*.sh` still use the old script
  names (`02-backup-to-pbs.sh`, `04-restore-from-pbs.sh`, `01-setup-pve.sh`);
  they are cosmetic.
