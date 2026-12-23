# it4815e

Classroom lab for IT4815E: a Proxmox VE node with an Alpine workload VM, backed up
to Proxmox Backup Server, then hit by a simulated wiper attack and recovered.

## Layout

| Path | Purpose |
|---|---|
| [1-setup/](1-setup/) | Ansible playbooks that configure PBS and PVE and build the Alpine VM `9251`. Start with [1-setup/README.md](1-setup/README.md). |
| [2-scripts/simulated-rans.sh](2-scripts/simulated-rans.sh) | The simulated attack: wipes every VM disk header and plants a ransom banner. Run on the PVE node with `--confirm`. |
| [3-reference/](3-reference/) | Admin-side helper scripts: `backup-to-pbs.sh` and `restore-from-pbs.sh`. |
| [4-slides/](4-slides/) | English slide deck (Beamer, HUST theme), draw.io figures and presenter notes. Build with `make pdf` (Docker). |
| [documentation.md](documentation.md) | Step-by-step demo walkthrough (setup → backup → attack → recovery). |

## Quick start

```bash
cd 1-setup
uvx --from ansible-core ansible-playbook -i inventory.ini site.yml
```

Then follow [documentation.md](documentation.md).

> `2-scripts/simulated-rans.sh` destroys every VM disk on the node it runs on.
> Use it only on the lab PVE node.
