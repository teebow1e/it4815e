# Proxmox VE and PBS Lab

## Installation

To get this running, you must pre-install PVE and PBS on 2 seperate VM first. These steps can not be automated using Ansible.

Then run the following commands:
```bash
curl -LsSf https://astral.sh/uv/install.sh | sh
uvx --from ansible-core ansible-playbook -i inventory.ini site.yml -k
```

Enter the `root` SSH password when prompted.

When you switch machines, edit the IPs in [inventory.ini](inventory.ini) and confirm each machine's SSH host key before running.

## What will be installed

| Playbook | Target | Result |
|---|---|---|
| [00-setup-pbs.yml](00-setup-pbs.yml) | PBS 4 · `192.168.15.175` | Creates the `lab-ip` datastore, the `lab-ip@pbs` user, the `lab-ip@pbs!pve` token, and the `DatastoreBackup` permission for both. |
| [01-setup-pve.yml](01-setup-pve.yml) | PVE 8 · `192.168.15.174` | Configures the no-subscription repos and the Vietnam time zone, adds the `lab-ip-disks` and `lab-pbs` storages, and creates the Alpine VM `9251`. |

On the first run, [tasks/alpine.yml](tasks/alpine.yml) downloads the Alpine image and creates the VM. The VM needs DHCP, DNS and Internet access through `vmbr0` so that [cloud-init](files/guest.yml) can install packages.

Once SQLite and HTTP are working, the playbook detaches the network card and the cloud-init drive, restarts the VM, and verifies it through the QEMU Guest Agent.

Re-running against a stable lab reports `changed=0` on both machines.

## Verify on PVE
After Ansible finished, use the following commands to verify the change:

```bash
pvesm status
qm status 9251
qm guest exec 9251 -- /usr/local/sbin/lab-ip-app inspect
```

Both storages should be `active`, the VM should be `running`, and the check output should end with `ok`, `LAB_IP_HTTP_OK`.

To check inside the VM directly, run `qm terminal 9251` on PVE, log in with the lab account `root` / `labalpine`, then try `orders`, `catalog`, `customers` or `health`.
