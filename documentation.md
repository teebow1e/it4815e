# Lab-IP demo pack — Proxmox + PBS wiper-incident & recovery

A self-contained classroom demo: stand up a Proxmox VE node with a small Alpine
workload VM, back it up to a Proxmox Backup Server, simulate an attacker who
destroys every VM disk from the node shell, then recover cleanly from PBS.

## Hosts
- **PVE node** — a freshly ISO-installed Proxmox VE 8.x host.
- **PBS node** — a freshly ISO-installed Proxmox Backup Server.

(The scripts configure an already-installed host; they do not install the OS.)

## Files (run in order)

| # | Script | Where | What it does |
|---|--------|-------|--------------|
| 0 | `00-setup-pbs.sh` | PBS node | Create datastore `lab-ip`, user, API token, ACLs. **Prints the token secret + fingerprint once.** |
| 1 | `01-setup-pve.sh` | PVE node | No-subscription repos, deploy lab tooling, define storages, build Alpine VM 9251 (with sample data + custom bash shell). |
| 2 | `02-backup-to-pbs.sh` | PVE node | Snapshot-backup VM 9251 to PBS — the restore point. |
| 3 | `03-attacker-wiper.sh` | PVE node | **Simulated attack:** stop all VMs, zero the first 2 MiB of every VM disk, plant a ransom banner in the node shell. |
| 4 | `04-restore-from-pbs.sh` | PVE node | Restore VM 9251 from PBS, clean the host tampering, verify healthy. |

## Demo script (what to say / do)

### 1. Setup
On the **PBS node**:
```bash
./00-setup-pbs.sh
# copy the printed TOKEN SECRET and FINGERPRINT
```
On the **PVE node** (substitute the PBS IP / secret / fingerprint):
```bash
PBS_SERVER=<PBS_IP> \
PBS_FINGERPRINT=<fingerprint from step 0> \
PBS_PASSWORD=<token secret from step 0> \
./01-setup-pve.sh
```

### 2. Show it working (normal operation)
- In the PVE web UI, VM **9251 `lab-ip-alpine`** is running.
- Open its **console** (or `qm terminal 9251`, login `root` / `labalpine`) — you
  get the themed `lab-ip:~$` prompt and MOTD. Try the aliases:
  ```
  orders        # the control table
  catalog       # sample product data
  customers     # sample customer data
  health        # LAB_IP_HTTP_OK from the in-guest service
  ```

### 3. Back it up to PBS
```bash
./02-backup-to-pbs.sh
```
Show the new snapshot under **PBS → Datastore `lab-ip` → Content**.

### 4. The attack
> "An attacker phished an admin, logged into the Proxmox dashboard, opened the
> node Shell, and pasted this."
```bash
./03-attacker-wiper.sh --confirm
```
- All VMs stop; every disk's header is zeroed.

### 5. The victim discovers it
- As the normal admin, try to start VM 9251 in the UI → **it fails to boot**
  (QCOW2 header destroyed).
- Open **node → Shell** → the attacker's **ransom banner** greets you
  (also in `/root/README_RESTORE_YOUR_FILES.txt`).

### 6. Recover from PBS
```bash
./04-restore-from-pbs.sh
```
- Restores VM 9251 from the latest PBS snapshot, removes the attacker banner and
  ransom note, boots the VM, and confirms `LAB_IP_HTTP_OK`.
- Open the VM console again — data (`orders`/`catalog`/`customers`) and the
  normal shell are back. **"Backups win."**

## Notes & knobs
- `03-attacker-wiper.sh` refuses to run without `--confirm`. It is destructive by
  design but every change is recoverable via step 4 (VM) + the host cleanup it does.
- Wipe size: `WIPE_MB=4 ./03-attacker-wiper.sh --confirm`.
- Restore a different VM id: `VMID=9252 ./04-restore-from-pbs.sh`.
- The attacker contact/id are cosmetic: `ATTACKER_CONTACT=... ATTACKER_ID=... ./03-...`.
