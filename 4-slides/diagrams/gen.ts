// Generates every *.drawio source in this folder.
//   deno run --allow-read=. --allow-write=. gen.ts
// Then `make figures` exports each one to ../figures/*.png with draw.io (Docker).
import { C, Diagram } from "./lib.ts";

const out: Diagram[] = [];
const sub = (s: string) => `<font style="font-size:15px">${s}</font>`;
const mono = (s: string) => `<font face="Courier New" style="font-size:14px"><b>${s}</b></font>`;

// ---------------------------------------------------------------- fig1
// Facts (PVE admin guide "Backup and Restore", PBS docs "Technical Overview"):
//  - vzdump only orchestrates the job (QMP to the VM's QEMU process, fs-freeze through the guest
//    agent when enabled). QEMU itself reads the disk and uploads the changed blocks with its
//    built-in PBS client, using the dirty bitmap. It opens its own TLS session to :8007.
//  - The PBS storage entry (type pbs) holds the target, API token and fingerprint.
{
  const d = new Diagram("fig1_architecture", 960, 312);
  d.panel("Proxmox VE node", 20, 20, 430, 272, "blue");

  d.box(`<b>Virtual machine</b><br>${sub("QEMU / KVM")}`, 35, 56, 180, 80, "blue",
    "strokeWidth=4;fillColor=#D6E9F8;align=left;spacingLeft=66;");
  d.icon("mxgraph.azure.virtual_machine", "", 43, 68, 56, 56, C.blue);
  d.box(`<b>QEMU</b><br>${sub("dirty bitmap<br>built-in PBS client")}`, 245, 56, 190, 80, "blue");
  d.arrow(215, 96, 245, 96, "", "blue");

  d.box(`<b>vzdump</b><br>${sub("orchestrates the job<br>fs-freeze via guest agent")}`, 35, 184, 235, 64, "blue");
  d.arrow(255, 184, 255, 136, "", "slate", true);
  d.text(`<b>${sub("QMP")}</b>`, 262, 148, 60, 24, "align=left;");
  d.box(`<b>PBS storage</b><br>${sub("(type pbs)")}`, 305, 184, 130, 64, "green");
  d.arrow(305, 216, 270, 216, "", "green", true);

  d.panel("Proxmox Backup Server", 560, 20, 380, 272, "navy");
  d.box(`<b>Backup API token</b><br>${sub("user@pbs!token<br>role<br>DatastoreBackup")}`, 580, 56, 130, 220, "green");
  d.db("<b>Datastore</b>", 735, 56, 185, 90, "blue");
  d.arrow(710, 101, 735, 101, "", "navy");
  d.box("Prune job", 735, 158, 185, 34, "amber");
  d.box("Garbage collection", 735, 200, 185, 34, "amber");
  d.box("Verify job", 735, 242, 185, 34, "amber");

  d.arrow(435, 96, 580, 96, "TLS", "navy");
  d.text(`${sub("API token")}`, 455, 124, 100, 24);
  d.badge(":8007", 470, 156, 70);
  out.push(d);
}

// ---------------------------------------------------------------- fig2
{
  const d = new Diagram("fig2_pipeline", 960, 390);
  const xs = [20, 217, 414, 611, 808];
  const st: [string, string][] = [
    ["1 Chunk", "4 MiB fixed (VM)<br>Buzhash (files)"],
    ["2 Hash", "SHA-256<br>per chunk"],
    ["3 Dedup", "known digest?<br>send digest only"],
    ["4 Pack", "zstd +<br>AES-256-GCM"],
    ["5 Store", ".chunks/ab12/…<br>over TLS"],
  ];
  const ids = st.map(([t, s], i) =>
    d.box(`<b>${t}</b><br>${sub(s)}`, xs[i], 25, 145, 100, i === 3 ? "amber" : "blue")
  );
  for (let i = 0; i < 4; i++) d.edge(ids[i], ids[i + 1]);

  d.panel("Incremental by design: every snapshot looks like a full backup", 20, 160, 920, 215, "slate");
  const pal = ["#0062A5", "#15803D", "#7C3AED", "#0E7490"];
  const row = (label: string, y: number, mid: string, midFill: string) => {
    d.text(`<b>${label}</b>`, 30, y, 60, 50);
    ["A", mid, "C", "D"].forEach((c, i) =>
      d.chunk(c, 100 + i * 58, y, 50, i === 1 ? midFill : pal[i])
    );
  };
  row("T1", 215, "B", pal[1]);
  row("T2", 285, "B′", C.red);
  d.arrow(335, 265, 470, 265, "dedup", "navy");
  d.text(`<b>Datastore</b><br>${sub("unique chunks only")}`, 480, 205, 170, 50);
  ["A", "B", "C", "D", "B′"].forEach((c, i) =>
    d.chunk(c, 480 + i * 58, 262, 50, i === 4 ? C.red : pal[i === 4 ? 0 : i])
  );
  d.box(`<b>5 chunks stored</b>, not 8<br>${sub("only B′ crosses the network")}`, 785, 235, 140, 90, "green");
  out.push(d);
}

// ---------------------------------------------------------------- fig3
{
  const d = new Diagram("fig3_datastore_gc", 960, 420);
  d.panel("Snapshot = a few small index files", 20, 20, 430, 380, "blue");
  d.text(mono("vm/9251/&lt;time&gt;/"), 35, 62, 260, 26, "align=left;");
  const m = d.box(`<b>index.json.blob</b><br>${sub("manifest + digests")}`, 40, 100, 390, 62, "blue");
  const f = d.box(`<b>drive-scsi0.img.fidx</b><br>${sub("ordered list of chunk digests")}`, 40, 185, 390, 62, "blue");
  d.box(`<b>qemu-server.conf.blob</b><br>${sub("VM configuration")}`, 40, 270, 390, 62, "blue");
  d.text(`${sub("kilobytes per snapshot — data lives in chunks")}`, 40, 345, 390, 30);

  d.panel("Chunk store  .chunks/", 520, 20, 420, 210, "navy");
  const pal = ["#0062A5", "#15803D", "#7C3AED", "#0E7490", "#B45309", "#475569"];
  const cells: string[] = [];
  for (let r = 0; r < 2; r++) {
    for (let c = 0; c < 7; c++) {
      cells.push(d.chunk("", 545 + c * 54, 72 + r * 52, 46, pal[(r * 3 + c * 2) % pal.length]));
    }
  }
  d.arrow(430, 216, 540, 124, "digests", "navy", true);
  d.text(`${sub("same digest → same file → shared by all snapshots")}`, 535, 185, 390, 28);

  d.panel("Garbage collection (per datastore)", 520, 250, 420, 150, "amber");
  const mk = d.box(`<b>1 Mark</b><br>${sub("touch atime of every<br>referenced chunk")}`, 540, 295, 185, 90, "amber");
  const sw = d.box(`<b>2 Sweep</b><br>${sub("delete atime older<br>than start − 24 h 5 min")}`, 745, 295, 180, 90, "red");
  d.edge(mk, sw);
  out.push(d);
}

// ---------------------------------------------------------------- fig4
{
  const d = new Diagram("fig4_bareos_vs_pbs", 960, 420);
  d.panel("Bareos  (4 daemons + DB)", 20, 20, 480, 380, "slate");
  const con = d.box("bconsole<br>WebUI", 40, 80, 120, 56, "slate");
  const dir = d.box("<b>Director</b>", 210, 80, 130, 56, "blue");
  d.badge(":9101", 255, 66, 60);
  const cat = d.db("Catalog<br>PostgreSQL", 385, 62, 95, 100, "amber");
  const fd = d.box(`<b>File Daemon</b><br>${sub("on each client")}`, 40, 240, 170, 66, "blue");
  d.badge(":9102", 50, 293, 60);
  const sd = d.box("<b>Storage Daemon</b>", 300, 240, 180, 66, "blue");
  d.badge(":9103", 310, 293, 60);
  const vol = d.box(`Volumes · Pools<br>${sub("disk / tape")}`, 300, 335, 180, 50, "slate");
  d.edge(con, dir);
  d.edge(dir, cat, "", "navy", { dashed: true });
  d.arrow(245, 136, 130, 240, "control", "navy", true);
  d.arrow(310, 136, 390, 240, "", "navy", true);
  d.edge(fd, sd, "data", "red");
  d.edge(sd, vol);

  d.panel("Proxmox Backup Server  (client + server)", 530, 20, 410, 380, "navy");
  const cl = d.box(`<b>PVE / PBS client</b><br>${sub("integrated in vzdump")}`, 550, 120, 160, 70, "blue");
  const sv = d.box("<b>PBS server</b>", 760, 120, 160, 70, "blue");
  d.badge(":8007", 810, 106, 60);
  const ds = d.db("Datastore<br>chunks + indexes", 780, 250, 120, 120, "green");
  d.edge(cl, sv, "data", "red");
  d.edge(sv, ds);
  d.text(`${sub("no catalog DB<br>no volumes / pools")}`, 550, 260, 190, 60);
  out.push(d);
}

// ---------------------------------------------------------------- fig5
{
  const d = new Diagram("fig5_lab_topology", 960, 440);
  d.box(`<b>Control machine</b><br>${sub("uv + Ansible")}`, 350, 10, 260, 66, "slate");
  d.icon("mxgraph.office.users.user", "Attacker", 30, 8, 44, 50, C.red);
  d.text(`<b>CVE-2023-54391</b><br>${sub("auth bypass → root@pam")}`, 90, 14, 230, 44, "align=left;fontColor=#C02034;");
  d.arrow(52, 84, 52, 120, "", "red", true);
  d.badge(":8006", 62, 90, 66, 24, "red");

  d.panel("Proxmox VE 8 · 192.168.15.174", 20, 120, 400, 310, "blue");
  d.icon("mxgraph.azure.virtual_machine", "<b>VM 9251</b>", 45, 170, 56, 56, C.blue);
  d.box(`<b>Alpine + SQLite</b><br>${sub("NIC removed · QGA only")}`, 125, 165, 270, 62, "blue");
  d.box(`root shell → <b>wiper (simulated)</b>`, 125, 245, 270, 44, "red", "dashed=1;");
  d.box(`lab-ip-disks<br>${sub("dir storage")}`, 45, 315, 170, 64, "slate");
  const pbsSt = d.box(`<b>lab-pbs</b><br>${sub("type pbs")}`, 235, 315, 160, 64, "green");

  d.panel("Proxmox Backup Server 4 · 192.168.15.175", 540, 120, 400, 310, "navy");
  const ds = d.db("Datastore<br><b>lab-ip</b>", 565, 170, 105, 125, "blue");
  d.box("user <b>lab-ip@pbs</b>", 700, 170, 220, 40, "slate");
  d.box("token <b>lab-ip@pbs!pve</b>", 700, 220, 220, 40, "slate");
  d.box("<b>DatastoreBackup</b>", 700, 270, 220, 40, "green");
  d.text(`${sub("ACL: /datastore/lab-ip")}`, 565, 340, 355, 30);
  d.badge(":8007", 445, 312, 70);
  d.edge(pbsSt, ds, "", "navy");
  d.arrow(480, 76, 270, 120, "SSH", "slate", true);
  d.arrow(480, 76, 740, 120, "SSH", "slate", true);
  out.push(d);
}

// ---------------------------------------------------------------- fig6
{
  const d = new Diagram("fig6_scenario", 960, 300);
  const steps: [string, string, "blue" | "red" | "green"][] = [
    ["1 Normal", "VM 9251 up<br>orders · catalog", "blue"],
    ["2 Backup", "vzdump 9251<br>--storage lab-pbs", "blue"],
    ["3 Attack", "simulated-rans.sh<br>--confirm", "red"],
    ["4 Discover", "VM will not boot<br>ransom banner", "red"],
    ["5 Restore", "restore script<br>qmrestore --force", "green"],
    ["6 Verify", "integrity_check<br>LAB_IP_HTTP_OK", "green"],
  ];
  const ids = steps.map(([t, s, tone], i) => {
    const x = 20 + i * 160;
    const b = d.box(`<b>${t}</b>`, x, 25, 135, 60, tone);
    d.text(mono(s).replace(/<b>|<\/b>/g, ""), x - 8, 95, 151, 70, "");
    return b;
  });
  for (let i = 0; i < 5; i++) d.edge(ids[i], ids[i + 1]);
  d.box(
    `RPO = time since last backup → row <b>post-backup</b> is absent after restore`,
    20, 200, 920, 56, "amber",
  );
  out.push(d);
}

// ---------------------------------------------------------------- fig7
{
  const d = new Diagram("fig7_resilience", 960, 420);
  d.panel("Why the backups survive", 20, 20, 570, 380, "green");
  d.icon("mxgraph.office.users.user", "Attacker", 40, 70, 50, 56, C.red);
  const pve = d.box(`<b>PVE node</b><br>${sub("root shell")}`, 140, 70, 140, 66, "red");
  d.arrow(92, 100, 140, 100, "", "red");
  const vm = d.box(`VM 9251 disk<br>${sub("first 2 MiB zeroed")}`, 140, 195, 140, 66, "red");
  d.arrow(210, 136, 210, 195, "", "red");
  const ds = d.db("PBS<br>datastore", 450, 70, 110, 130, "green");
  d.arrow(280, 88, 450, 88, "create snapshot", "green");
  d.arrow(280, 128, 450, 128, "delete / modify", "red", true);
  d.stamp("yes", 372, 52, 32);
  d.stamp("no", 372, 136, 32);
  void pve; void vm; void ds;
  d.box(`<b>Chunks never rewritten</b><br>${sub("a compromised client cannot alter them")}`, 40, 300, 255, 74, "green");
  d.box(`<b>Verify job</b><br>${sub("recomputes SHA-256, flags tampering")}`, 315, 300, 255, 74, "green");

  d.panel("Beyond the lab: 3-2-1", 620, 20, 320, 380, "navy");
  const a = d.box("<b>Primary PBS</b>", 655, 75, 250, 52, "blue");
  const b = d.box(`<b>Off-site PBS</b><br>${sub("pull sync, keep removed")}`, 655, 165, 250, 62, "blue");
  const c = d.box(`<b>Tape / S3</b><br>${sub("different media")}`, 655, 265, 250, 62, "slate");
  d.edge(a, b);
  d.edge(b, c);
  d.text(`${sub("3 copies · 2 media · 1 off-site")}`, 640, 345, 290, 36, "fontStyle=1;");
  out.push(d);
}

// ---------------------------------------------------------------- fig8
{
  const d = new Diagram("fig8_tcvn_levels", 960, 380);
  const lv: [string, string, number, "slate" | "blue" | "amber"][] = [
    ["Level 1", "important data<br>is backed up", 90, "slate"],
    ["Level 2", "+ OS, config,<br>DB, business data", 135, "slate"],
    ["Level 3", "+ labelled data<br>+ independent storage", 180, "blue"],
    ["Level 4", "+ HA, hot restore<br>+ integrity alerts", 225, "amber"],
    ["Level 5", "+ geo-separate site<br>+ ≥ 2 links", 270, "amber"],
  ];
  lv.forEach(([t, s, h, tone], i) => {
    const x = 20 + i * 187;
    d.box(`<b>${t}</b><br>${sub(s)}`, x, 360 - h, 170, h, tone, "verticalAlign=top;spacingTop=8;");
  });
  d.badge("Lab target", 20 + 2 * 187 + 40, 360 - 180 - 34, 90, 28, "blue");
  void C;
  out.push(d);
}

for (const d of out) {
  Deno.writeTextFileSync(`${d.name}.drawio`, d.xml());
  console.log("wrote", d.name);
}
