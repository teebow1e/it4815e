// Figures that are specific to the report (the slide figures live in ../../4-slides/diagrams).
//   deno run --allow-read=. --allow-write=. gen.ts
// Then `make figures` exports each *.drawio to ../Figures/*.png with draw.io (Docker).
import { C, Diagram } from "./lib.ts";

const out: Diagram[] = [];
const mono = (s: string) => `<font face="Courier New" style="font-size:14px"><b>${s}</b></font>`;

// ---------------------------------------------------------------- scenario
// Steps 1, 2 and 5 are done on the PVE dashboard (web interface).
{
  const d = new Diagram("fig_scenario", 960, 200);
  const steps: [string, string, "blue" | "red" | "green", boolean][] = [
    ["1 Normal", "VM 9251 up<br>orders · catalog", "blue", true],
    ["2 Backup", "backup to<br>lab-pbs", "blue", true],
    ["3 Attack", "simulated-rans.sh<br>--confirm", "red", false],
    ["4 Discover", "VM will not boot<br>ransom banner", "red", false],
    ["5 Restore", "restore from<br>PBS snapshot", "green", true],
    ["6 Verify", "integrity_check<br>LAB_IP_HTTP_OK", "green", false],
  ];
  const ids = steps.map(([t, s, tone, dash], i) => {
    const x = 20 + i * 160;
    const b = d.box(`<b>${t}</b>`, x, 25, 135, 60, tone);
    d.text(mono(s).replace(/<b>|<\/b>/g, ""), x - 8, 95, 151, 50, "");
    if (dash) d.badge("on the dashboard", x - 2, 155, 139, 30, "blue");
    return b;
  });
  for (let i = 0; i < 5; i++) d.edge(ids[i], ids[i + 1]);
  out.push(d);
}

void C;
for (const d of out) {
  Deno.writeTextFileSync(`${d.name}.drawio`, d.xml());
  console.log("wrote", d.name);
}
