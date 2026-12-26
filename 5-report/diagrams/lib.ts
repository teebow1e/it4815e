// Tiny helper that emits draw.io (mxGraph) XML from concise node/edge calls.
// All figures share one palette + font size so they read as one system on the slides.

export const C = {
  navy: "#003366",
  blue: "#0062A5",
  blueBg: "#EAF3FB",
  red: "#C02034",
  redBg: "#FDECEE",
  green: "#15803D",
  greenBg: "#E8F6EC",
  amber: "#B45309",
  amberBg: "#FEF3C7",
  slate: "#475569",
  slateBg: "#F1F5F9",
  line: "#94A3B8",
  white: "#FFFFFF",
  ink: "#1E293B",
};

export type Tone = "blue" | "red" | "green" | "amber" | "slate" | "navy" | "white";

const TONES: Record<Tone, [string, string]> = {
  blue: [C.blueBg, C.blue],
  red: [C.redBg, C.red],
  green: [C.greenBg, C.green],
  amber: [C.amberBg, C.amber],
  slate: [C.slateBg, C.slate],
  navy: [C.navy, C.navy],
  white: [C.white, C.line],
};

const esc = (s: string) =>
  s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");

export class Diagram {
  private cells: string[] = [];
  private n = 2;
  constructor(public name: string, public w: number, public h: number) {}

  private id() {
    return `n${this.n++}`;
  }

  private cell(value: string, style: string, x: number, y: number, w: number, h: number, parent = "1") {
    const id = this.id();
    this.cells.push(
      `<mxCell id="${id}" value="${esc(value)}" style="${style}" vertex="1" parent="${parent}">` +
        `<mxGeometry x="${x}" y="${y}" width="${w}" height="${h}" as="geometry"/></mxCell>`,
    );
    return id;
  }

  /** Rounded node. `label` is HTML (use <b>, <br>, <font>). */
  box(label: string, x: number, y: number, w: number, h: number, tone: Tone = "blue", extra = "") {
    const [fill, stroke] = TONES[tone];
    const fc = tone === "navy" ? C.white : C.ink;
    return this.cell(
      label,
      `rounded=1;arcSize=10;whiteSpace=wrap;html=1;fontSize=16;fontColor=${fc};fillColor=${fill};strokeColor=${stroke};strokeWidth=2;${extra}`,
      x, y, w, h,
    );
  }

  /** Dashed container with a title in the top-left corner. */
  panel(title: string, x: number, y: number, w: number, h: number, tone: Tone = "slate") {
    const [, stroke] = TONES[tone];
    return this.cell(
      title,
      `rounded=1;arcSize=3;whiteSpace=wrap;html=1;fontSize=18;fontStyle=1;fontColor=${stroke};fillColor=none;strokeColor=${stroke};strokeWidth=2;dashed=1;dashPattern=8 5;verticalAlign=top;align=left;spacingLeft=14;spacingTop=6;`,
      x, y, w, h,
    );
  }

  /** Free text (no box). */
  text(label: string, x: number, y: number, w: number, h: number, extra = "") {
    return this.cell(
      label,
      `text;html=1;whiteSpace=wrap;fontSize=16;fontColor=${C.ink};align=center;verticalAlign=middle;${extra}`,
      x, y, w, h,
    );
  }

  /** Port / protocol badge sitting on a component edge (e.g. ":8007"). */
  badge(label: string, x: number, y: number, w = 70, h = 26, tone: Tone = "navy") {
    const [fill, stroke] = TONES[tone];
    const fc = tone === "navy" ? C.white : stroke;
    return this.cell(
      label,
      `rounded=1;arcSize=50;whiteSpace=wrap;html=1;fontSize=15;fontStyle=1;fontColor=${fc};fillColor=${fill};strokeColor=${stroke};strokeWidth=1.5;`,
      x, y, w, h,
    );
  }

  /** draw.io stencil icon, e.g. shape "mxgraph.azure.virtual_machine". */
  icon(shape: string, label: string, x: number, y: number, w: number, h: number, color = C.blue) {
    return this.cell(
      label,
      `shape=${shape};html=1;fillColor=${color};strokeColor=none;verticalLabelPosition=bottom;verticalAlign=top;fontSize=16;fontColor=${C.ink};`,
      x, y, w, h,
    );
  }

  /** Database cylinder. */
  db(label: string, x: number, y: number, w: number, h: number, tone: Tone = "blue") {
    const [fill, stroke] = TONES[tone];
    return this.cell(
      label,
      `shape=cylinder3;boundedLbl=1;backgroundOutline=1;size=14;whiteSpace=wrap;html=1;fontSize=16;fontColor=${C.ink};fillColor=${fill};strokeColor=${stroke};strokeWidth=2;`,
      x, y, w, h,
    );
  }

  /** Small coloured square (a "chunk"). */
  chunk(label: string, x: number, y: number, size: number, fill: string, fontColor = C.white) {
    return this.cell(
      label,
      `rounded=0;whiteSpace=wrap;html=1;fontSize=16;fontStyle=1;fontColor=${fontColor};fillColor=${fill};strokeColor=${C.white};strokeWidth=2;`,
      x, y, size, size,
    );
  }

  /** Big red/green mark (cross or tick) used as a verdict stamp. */
  stamp(kind: "no" | "yes", x: number, y: number, size = 44) {
    const c = kind === "no" ? C.red : C.green;
    return this.cell(
      kind === "no" ? "✕" : "✓",
      `ellipse;whiteSpace=wrap;html=1;fontSize=${Math.round(size * 0.55)};fontStyle=1;fontColor=${C.white};fillColor=${c};strokeColor=${C.white};strokeWidth=2;`,
      x, y, size, size,
    );
  }

  edge(
    from: string,
    to: string,
    label = "",
    tone: Tone = "navy",
    opts: { dashed?: boolean; both?: boolean; exit?: string; entry?: string; width?: number } = {},
  ) {
    const color = tone === "navy" ? C.navy : TONES[tone][1];
    const id = this.id();
    const style =
      `edgeStyle=orthogonalEdgeStyle;rounded=1;html=1;strokeWidth=${opts.width ?? 3};strokeColor=${color};` +
      `endArrow=block;endFill=1;${opts.both ? "startArrow=block;startFill=1;" : ""}${opts.dashed ? "dashed=1;dashPattern=8 5;" : ""}` +
      `fontSize=15;fontStyle=1;fontColor=${color};labelBackgroundColor=#FFFFFF;${opts.exit ?? ""}${opts.entry ?? ""}`;
    this.cells.push(
      `<mxCell id="${id}" value="${esc(label)}" style="${style}" edge="1" parent="1" source="${from}" target="${to}">` +
        `<mxGeometry relative="1" as="geometry"/></mxCell>`,
    );
    return id;
  }

  /** Straight arrow between two points (no connectors needed). */
  arrow(x1: number, y1: number, x2: number, y2: number, label = "", tone: Tone = "navy", dashed = false) {
    const color = tone === "navy" ? C.navy : TONES[tone][1];
    const id = this.id();
    const style =
      `html=1;strokeWidth=3;strokeColor=${color};endArrow=block;endFill=1;${dashed ? "dashed=1;dashPattern=8 5;" : ""}` +
      `fontSize=15;fontStyle=1;fontColor=${color};labelBackgroundColor=#FFFFFF;`;
    this.cells.push(
      `<mxCell id="${id}" value="${esc(label)}" style="${style}" edge="1" parent="1">` +
        `<mxGeometry relative="1" as="geometry"><mxPoint x="${x1}" y="${y1}" as="sourcePoint"/>` +
        `<mxPoint x="${x2}" y="${y2}" as="targetPoint"/></mxGeometry></mxCell>`,
    );
    return id;
  }

  xml() {
    return (
      `<mxfile host="app.diagrams.net"><diagram id="${this.name}" name="${this.name}">` +
      `<mxGraphModel dx="${this.w}" dy="${this.h}" grid="1" gridSize="10" guides="1" tooltips="1" connect="1" arrows="1" fold="1" page="1" pageScale="1" pageWidth="${this.w}" pageHeight="${this.h}" background="#FFFFFF" math="0" shadow="0">` +
      `<root><mxCell id="0"/><mxCell id="1" parent="0"/>\n${this.cells.join("\n")}\n</root></mxGraphModel></diagram></mxfile>\n`
    );
  }
}

export const MONO = `<font face="Courier New" style="font-size:14px">`;
