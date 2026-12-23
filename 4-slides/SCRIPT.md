# Presentation Script — Centralised Backup with Proxmox Backup Server

Spoken script for `main.tex`, one block per slide, in plain language but with the technical detail kept.
Companion to [NOTES.md](NOTES.md) (Vietnamese deep-dive and Q&A bank). If a question goes beyond this script, the answer is there.

**Format**

- **Say** is the spoken text. Read it naturally, don't recite it.
- **If asked** is a short backup answer for the likely follow-up.
- Slide numbers are the numbers shown in the footer. Section divider pages get one transition sentence.
- Timing: about 14 minutes of slides, then 6–8 minutes of live demo.

| Slides | Topic | Time | Suggested speaker |
|---|---|---|---|
| Cover, outline | Opening | 0:45 | Trung |
| 2 | Why backup | 1:30 | Trung |
| 3–6 | PBS architecture | 4:30 | Trung |
| 7–8 | PBS vs alternatives | 1:30 | Tu |
| 9–11 | TCVN 11930:2017 | 3:00 | Tu |
| 12–13 | Limitations and roadmap | 2:00 | Tu |
| 14–15 | Lab and demo intro | 1:30 | Trung |
| Demo | Live | 6–8 | Trung drives, Tu narrates |

Split the speakers however you like. The only constraint is that one person owns the demo.

---

## Cover and Outline

**Say**

"Good morning, Professor, and everyone. We are Trung and Tu, and our topic is *centralised backup with Proxmox Backup Server*, or PBS.

Here is the plan. First, why backup matters. Second, how PBS works inside. Third, how it compares with other tools. Fourth, how it maps to the Vietnamese standard TCVN 11930:2017. Fifth, its limits. Last, our lab, where we back up a server, wipe it with a simulated attack, and restore it live."

---

## Slide 2 — Backup Is the Last Line of Defence

**Say**

"Let's start with why this matters now.

First, more organisations run their own hypervisors. When Broadcom bought VMware in 2023 and moved to subscription licences, many teams started looking at open-source options like Proxmox VE. If you run your own hypervisor, you also have to run your own backup.

Second, prevention sometimes fails. A phished admin gives away everything. So can a bug in the hypervisor's management layer. In 2023, ESXiArgs used an old ESXi bug, CVE-2021-21974, to encrypt VMs in bulk. In 2024, CVE-2024-37085 let ransomware groups take over ESXi hosts through an Active Directory group. And Proxmox VE has CVE-2023-54391, which we will look at later. The pattern is the same each time: whoever controls the management layer controls every VM on the host.

So when prevention fails, backup is what's left. But a backup only counts if it restores, and we measure that with two numbers. **RPO**, recovery point objective, is how much data we lose. **RTO**, recovery time objective, is how long we are down.

The last rule is that backups must live *off* the hypervisor, on a separate server with its own credentials. If the attacker owns the host, the backup must be out of their reach.

That is our scenario: back up a Proxmox node to PBS, wipe it with a simulated attack, then restore the server and its database."

**If asked**
- *Why isn't a snapshot a backup?* A snapshot sits on the same storage, so it dies with the disk. Replication copies deletions and encryption to the replica within seconds. A backup is an independent, point-in-time copy.

---

## Section: PBS Architecture

**Say:** "Now let's look at how PBS works, starting with the big picture."

---

## Slide 3 — PBS at a Glance

**Say**

"PBS is open source, licensed AGPL-v3 and written in Rust. It has no artificial limit on datastores or backup size.

The core idea is **content-addressed storage**. PBS cuts data into chunks and names each chunk by its SHA-256 hash, a fingerprint of the content. Think of a library that shelves books by fingerprint. If two books are identical, there is only one copy on the shelf. So identical data is stored once, across snapshots and across VMs.

This gives a useful property. Every snapshot *looks like* a full backup, so you can restore any snapshot on its own. But PBS only sends *new* chunks over the network. We get incremental transfer without the backup chains of the old Full, Differential and Incremental model, where one broken link in the chain can ruin the restore.

It also has built-in protection: zstd compression, optional AES-256-GCM encryption on the client, TLS on the wire, and verify jobs that re-check stored data. For extra copies, it supports sync jobs to a remote PBS, tape, and S3-compatible storage."

**If asked**
- *Is it really incremental?* Incremental for transfer and storage. Full for restore, because each snapshot's index lists every chunk it needs.

---

## Slide 4 — Architecture: Who Talks to Whom

**Say**

"This diagram shows the three zones.

On the **client side**, the Proxmox node runs the VM. `vzdump` only *orchestrates* the job: it tells QEMU to start the backup, and it asks the guest agent to freeze the guest filesystem for a consistent copy. The data itself is read and uploaded by QEMU, which has a PBS client built in. QEMU keeps a *dirty bitmap*, a map of which disk blocks changed since the last backup, so it reads and sends only the changed blocks. The *PBS storage* entry in Proxmox holds the server address, the API token and the certificate fingerprint.

In the middle is the **trust boundary**. Everything crosses TLS on port 8007. The PVE node authenticates with an API token, and it pins the PBS certificate's fingerprint, so a fake server can't impersonate PBS.

On the **server side**, the backup API token lives with a role that can only create backups, `DatastoreBackup`, and the datastore holds the chunks. Maintenance jobs run here: prune, garbage collection and verify. Off-site copies, such as sync and tape, were covered on the previous slide.

The key point is that the server runs the maintenance jobs, not the client. That matters for security, as slide 6 will show."

---

## Slide 5 — Backup Pipeline: Chunk, Hash, Deduplicate, Pack, Store

**Say**

"Here is what happens to a disk during a backup, step by step.

One, **chunk**. VM disk images are split into fixed 4 MiB chunks. Guest filesystems usually change blocks in place, so fixed-size chunks work well. File-level backups are different. If a file grows, every byte after the change shifts. So PBS uses content-defined chunking with a rolling hash, a Buzhash variant. The chunk boundaries come from the data itself, so they stay stable even when the content moves.

Two, **hash**. Each chunk gets a SHA-256 digest.

Three, **deduplicate**. The client asks: does the server already have this digest? If yes, it sends only the digest. If no, it sends the data.

Four, **pack**. New chunks are compressed with zstd, and encrypted with AES-256-GCM if enabled.

Five, **store**. The chunk lands on disk under its digest, and the snapshot gets an index listing all its chunks.

An example: Monday's backup stores chunks A, B, C. On Tuesday only chunk C changed, to C′. So we upload one chunk, but Tuesday's snapshot still points at A, B and C′, and it restores as a full image."

**If asked**
- *What if the connection drops mid-backup?* The server deletes the unfinished snapshot. There are no half-finished snapshots.

---

## Slide 6 — Security Model: Integrity, Confidentiality, Access Control

**Say**

"The security model has three parts.

**Integrity.** Each chunk has a SHA-256 and a CRC-32 inside the chunk file. A manifest, `index.json`, lists the digest of every file in the snapshot. Verify jobs re-read the data on a schedule, re-hash it and compare. This catches bit rot and tampering. One caveat from the PBS docs: a sophisticated attacker could get past verification, so it supports other defences but does not replace them.

**Confidentiality.** Everything moves over TLS. With client-side AES-256-GCM, the data is encrypted *before* it leaves the node, so the server only ever sees ciphertext. There is an optional RSA master key to recover a lost key file. The cost of this is that if you lose the key, the data is gone.

**Access control**, the part most relevant to our demo. Permissions are a path plus a role, for example `/datastore/lab-ip`. We use one API token per PVE host, with the `Datastore.Backup` privilege. As the docs say, this lets a client *create* backups but not *delete or alter* existing ones. So an attacker with root on PVE can steal that token, but still can't erase the old snapshots with it.

Keep that sentence in mind. The demo depends on it."

**If asked**
- *Can the attacker with the token do any harm?* Yes. They can create junk backups, and flood the datastore so a prune job later drops good snapshots. That's why we list "poisoned restore points" as a limitation on slide 12.

---

## Section: PBS vs. Alternatives

**Say:** "Now let's compare PBS with other approaches."

---

## Slide 7 — Two Design Philosophies: Bareos vs. PBS

**Say**

"We chose Bareos as the comparison, because it is the best-known open-source traditional backup system.

Bareos is built around a catalog. A Director schedules jobs, a File Daemon on each client reads files, a Storage Daemon writes them to disk or tape, and a PostgreSQL catalog records what is where. That is four moving parts. In return it supports many operating systems and plugins, and it tracks Full, Differential and Incremental levels.

PBS goes the other way. There are two parts: a client, built into Proxmox, and a server. There is no separate catalog database. The metadata lives in each snapshot's index. Deduplication is inline and the system knows about VMs.

The trade-off is flexibility. Bareos is generic. PBS is simpler, but centred on Proxmox and Linux."

---

## Slide 8 — How PBS Compares

**Say**

"This table sums up four options: PBS, Bareos, plain scripts like rsync and cron, and commercial suites like Veeam.

Read the PBS column first. *Setup*: two parts. *Disk space*: each chunk stored once. *Restore*: any snapshot restores on its own, while Bareos rebuilds from a Full plus every incremental after it. *Ransomware*: a create-only token plus off-site sync. *Cost*: free.

Now the honest part. For *what it works with*, PBS covers Proxmox VMs and Linux files, and that is all. Bareos and commercial products cover far more. Commercial products also win on ransomware because they offer truly immutable storage. We'll come back to that.

So our conclusion is narrow. PBS is the simplest good choice for a Proxmox lab. If your estate is mixed, Bareos or a commercial suite is the better pick."

---

## Section: TCVN 11930:2017

**Say:** "Next, we check our lab against a security standard."

---

## Slide 9 — Backup Requirements Grow with the Security Level

**Say**

"TCVN 11930:2017 is the Vietnamese national standard for information system security. It defines five security levels, and the requirements grow with each level.

A tip for reading it: the clause numbers follow the level. Level 1 uses clauses starting at 5, Level 2 at 6, Level 3 at 7, and so on up to 9. Inside each, `x.1` covers management requirements and `x.2` covers technical ones. Backup rules sit in the data clauses, `x.2.4`, and in the data policy clause, `x.1.5.3`.

We chose **Level 3**, clauses 7.x. It is the first level that asks for labelled data and a backup system independent of production. Levels 4 and 5 add things like hot restore and off-site copies, and we use them to show what our lab does not do yet."

---

## Slide 10 — How the Lab Meets TCVN Level 3 (1/2): Backup and Data Protection

**Say**

"This table has three columns: the clause, what the standard asks, and what we configured. The status sits under the clause number. Within each table, DONE rows come first, then PARTIAL, then TODO.

*7.2.4.3 a, DONE.* Back up system config, OS, database and business data. The demo shows that a user can easily back up a whole VM from the dashboard.

*7.2.4.3 c, DONE.* Keep backups on a separate system. The PBS server is deployed separately, inside its own VM, with its own datastore, apart from the PVE node.

*7.2.4.3 b, DONE.* Label and classify data. Backups are grouped as `vm/9251`, and we added a note for classification.

*7.2.4.1, PARTIAL.* Keep a checksum. Every chunk has a SHA-256, but we haven't set up a scheduled verify job.

*7.2.4.2, TODO.* Store data encrypted. We have TLS in transit, but not the AES-256-GCM key yet."

**Note to presenters:** these statuses must match the lab on the day. Update the slide table if you change the lab.

---

## Slide 11 — How the Lab Meets TCVN Level 3 (2/2): Access, Logs and Process

**Say**

"The second half covers access, logs and process, in the same order: DONE, PARTIAL, TODO.

*7.2.1.1 b, DONE.* Manage backups centrally. One PBS datastore serves all PVE nodes.

*7.1.5.8 h, DONE.* Practise incident response. This demo uses a simulated wiper to create a data-loss incident, and we restore the data successfully.

*7.2.2.1 to 7.2.2.2, PARTIAL.* Access control. We use a dedicated user and token, limited to one datastore, over HTTPS only. Two-factor login is not enabled yet.

*7.2.2.3, PARTIAL.* Logs and synchronised time, kept at least three months. PBS has a task log and journal, and Ansible sets the time zone.

*7.1.5.3 a to b, TODO.* A backup and restore policy, with regular backups. There is no scheduled job yet, and the demo uses a manual backup from the dashboard.

The last row is for higher levels: hot restore, an off-site copy, two links. We haven't built those, and we say so openly."

---

## Section: Limitations & Next Steps

**Say:** "Every tool has limits, so let's be straight about PBS's."

---

## Slide 12 — Limitations of PBS and How to Mitigate Them

**Say**

"Six limitations, each with a fix.

One, **no true immutability**. Protection is ACL-based. Someone with PBS admin rights, or root on the PBS host, can delete data. So use separate credentials, an off-site *pull* sync that keeps removed snapshots, or WORM tape.

Two, **Proxmox-centric**. No native VMware, Hyper-V or SaaS agents. For mixed estates, use Bareos or a commercial suite.

Three, **not application-aware**. The guest agent freezes the filesystem, which gives filesystem consistency, not database consistency. For that, use hooks or a logical dump, like `sqlite3 .backup`. That is why our demo database has its own checkpoint.

Four, **key management is on you**. Lose the client key and the data is gone. Keep an RSA master key offline.

Five, **poisoned restore points**. If a scheduled backup runs *after* the attack, it stores the wiped VM as the newest snapshot. A client can also flood the datastore so retention deletes good snapshots. Use protected snapshots, long retention, and always test a restore before trusting 'latest'.

Six, **slow, delayed space reclaim**. Restores read many small chunks, which means random I/O, so use SSDs. And deleting a snapshot doesn't free space at once. Garbage collection frees it later, with a grace period of 24 hours and 5 minutes to protect running backups."

**If asked**
- *Why 24h 5min?* Many filesystems update access times lazily (relatime). The grace period guarantees a chunk used by a running or recent backup isn't deleted by mistake.

---

## Slide 13 — Lab Gaps and Roadmap

**Say**

"On the left, what is missing in our current lab.

A single PBS and no off-site copy, so we don't meet 3-2-1, which means three copies, two media, one off-site. No client-side encryption. No scheduled backup, prune, garbage-collection or verify jobs. The demo backup is manual.

On the right, the roadmap, in priority order. One, scheduled backup, prune and verify jobs with Ansible. Two, client-side encryption plus an offline master key. Three, a second PBS with pull sync, with *remove-vanished* turned off, so a compromised source can't delete the off-site copy. Four, an automated restore drill to a *new* VMID, so we never overwrite a running VM. Five, 2FA and email alerts for failed jobs."

---

## Section: Lab Environment & Scenario

**Say:** "Now the lab itself."

---

## Slide 14 — Lab Environment

**Say**

"The lab is an isolated network with four roles.

A Proxmox VE 8 node at `.174` runs the workload. A PBS server at `.175` is the backup target. Both were installed by hand from ISO. A control machine runs Ansible, which configures everything else from Git. And the attacker is simulated: in the demo we run the exploit against the PVE node ourselves.

The workload is VM 9251, a tiny Alpine Linux machine with a SQLite database. After first boot, Ansible removes its network card, so the VM is reachable only through the QEMU guest agent and a serial console. That keeps the target away from any real network.

The attack starts with the exploit. In the demo we run it against the PVE node, get a root shell without entering the correct password, and run the wiper from there. This only ever happens in our isolated lab."

---

## Slide 15 — What We Will Mention

**Say (left column — the entry point)**

"First, how an attacker could get that root shell. CVE-2023-54391 is an authentication bypass in the Proxmox login API.

The flaw: if you send *any* value in the `tfa-challenge` field of `POST /access/ticket`, the server skips the password check. The result: you can log in as any user without 2FA, including `root@pam`, and from there open a node shell.

It affects the `libpve-access-control` package before version 8.0.4, which means PVE 7.x and the first 8.0 release, all end-of-life. It scores about 9.8 on CVSS.

Be careful with the 'in the wild' claim. The advisory reports exploitation. Forum posts mention ransomware on exposed PVE 7 servers. And the CVE doesn't contain ransomware. It only lets the attacker in. The wipe is a later step."

**Say (right column — what we demonstrate)**

"Here is what we will show. One, the lab in its state right after install: fully working and functional. Two, a backup to PBS with a create-only token. Three, we run the exploit, get root on the node without the correct password, and run the wiper from that root shell. Four, what the victim sees: the VM won't boot and there's a ransom banner. Five, the restore from PBS. Six, the database proof: the data can be accessed normally. Seven, why the backups survived, and what wouldn't survive: PBS admin credentials.

Let's go to the demo."

---

## Live Demo Narration (about 7 minutes)

Based on NOTES.md §9. Open three windows beforehand: PVE UI, PBS UI, and a PVE shell.

| Time | Action | Say |
|---|---|---|
| 0:00 | PVE UI: VM 9251 running; show database tables and `health` | "This is our stand-in production system: Alpine Linux with a SQLite database." |
| 0:45 | `vzdump 9251 --storage lab-pbs --mode snapshot`, then show the snapshot in PBS Content | "Incremental, deduplicated, over TLS, using a token that can only create backups." |
| 1:30 | `lab-ip-app post-backup` (optional) | "We write one more transaction *after* the backup. It is our way of showing RPO." |
| 2:00 | `./2-scripts/simulated-rans.sh --confirm` | "We have just run the exploit and got a root shell on the node without the correct password. From that shell we run the wiper. The script stops the VM and zeroes the first 2 MiB of its disk, where the QCOW2 header lives." |
| 3:00 | Try to start the VM; show the banner | "The disk header is gone, so the VM can't boot. This is a wiper, not real ransomware." |
| 3:45 | PBS UI: snapshot still there | "The old snapshot is untouched. The token on PVE can create backups, not delete or change them." |
| 4:15 | `./3-reference/restore-from-pbs.sh` | "It picks the newest snapshot, restores it over the wiped VM, boots it, and polls the health check." |
| 6:00 | `lab-ip-app inspect` | "The database opens and the data can be accessed normally." |
| 6:30 | Back to the TCVN tables | "Each row has a configuration and a piece of evidence." |

**If something breaks:** say so, and roll back the lab VM from the outer snapshot. Don't debug live. The known issue is the surviving `.bashrc` banner: delete the last lines by hand and explain the marker mismatch.

---

## Slide 16 — References, and Closing

**Say**

"These are our references: the PBS documentation, the Bareos documentation, the TCVN standard, and the vulnerability advisories.

To sum up in three sentences. A backup only helps if it lives off the hypervisor and can't be altered by the same credentials that were compromised. PBS gives us that cheaply with chunk-level deduplication and a create-only token, with real limits that we have listed. And we tested it, by wiping a server and bringing it back.

Thank you. We are happy to take questions."

---

## Quick Answers to Likely Hard Questions

| Question | Short answer |
|---|---|
| What can an attacker with root on **PVE** do to PBS? | Create junk backups, steal the token and the encryption key if stored there. They can't delete or modify old snapshots with a `Datastore.Backup` token. |
| What if the attacker gets **PBS admin**? | Everything on that PBS can be deleted. This is the "no true immutability" limit. The fix is an off-site pull sync, WORM tape, and separate credentials. |
| Did you measure RTO? | Not formally. The restore script waits up to about 2 minutes for health. Run `time ./restore-from-pbs.sh` before the session if you want a number. |
| Does the lab meet 3-2-1? | No. One PBS, no off-site copy. It's on the roadmap. |
| Did you run the CVE exploit? | Yes, in the demo, against our own isolated lab node only. It gives us root without the correct password, and we run the wiper from that shell. |
| Is the database backup application-consistent? | No, filesystem-consistent only. The SQLite `.backup` checkpoint covers the database level. |
