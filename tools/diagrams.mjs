// Draws the setup diagrams for the writeup as PNG files in discord/img/, with Playwright's Chromium.
// Layer views of a real, working build (block positions read from a Schematica save of it).
// usage: node tools/diagrams.mjs
import { chromium } from "playwright";
import { mkdirSync } from "node:fs";

const root = new URL("..", import.meta.url).pathname;
const C = Math.cos(Math.PI / 6), N = Math.sin(Math.PI / 6);

// kinds of block: top, left (+z) and right (+x) face colours
const K = {
  tp: ["#6a6e75", "#45484e", "#33353a"], // OC transposer
  me: ["#7a68ad", "#56497f", "#433863"], // AE2 interface
  ad: ["#9aa0a8", "#70757d", "#585c63"], // OC adapter
  ma: ["#efefef", "#c8c8c8", "#aaaaaa"], // Gendustry machines
  ap: ["#b9c4cf", "#8b96a1", "#707a85"], // GT Industrial Apiary
  pc: ["#36a3a3", "#247474", "#1b5c5c"], // OC case and screen
  kb: ["#cfcfcf", "#9c9c9c", "#808080"], // keyboard
  ro: ["#555555", "#3a3a3a", "#2b2b2b"], // robot
  ch: ["#d4ab2c", "#a3831f", "#806718"], // charger
  rs: ["#d23a3a", "#9e2626", "#7a1d1d"], // lever
  ca: ["#2b2b2b", "#202020", "#181818"], // cable
  bh: ["#c79a55", "#9c763d", "#7d5e30"], // Forestry bee house
};

function draw(blocks, { S, title, foot, w, h, ox, oy }) {
  const P = (x, y, z) => [ox + (x - z) * C * S, oy + (x + z) * N * S - y * S];
  const cube = (b) => {
    const [x, y, z] = b.at, sc = b.sc || 1, [dx, dy, dz] = b.size || [1, 1, 1];
    const [t, l, r] = K[b.kind];
    const o = (1 - sc) / 2;
    const a = (px, py, pz) => P(x + o + px * sc * dx, y + (b.flat ? 0 : o) + py * sc * dy, z + o + pz * sc * dz).join(",");
    const f = (pts, c) => `<polygon points="${pts.map((p) => a(...p)).join(" ")}" fill="${c}" stroke="#101010" stroke-width="1.6" stroke-linejoin="round"/>`;
    return f([[0, 1, 0], [1, 1, 0], [1, 1, 1], [0, 1, 1]], t) + f([[0, 1, 1], [1, 1, 1], [1, 0, 1], [0, 0, 1]], l) + f([[1, 1, 0], [1, 1, 1], [1, 0, 1], [1, 0, 0]], r);
  };
  // back to front: a cube further from the viewer (at +x, +y, +z) is drawn first
  const depth = (b) => b.at[0] + b.at[1] + b.at[2] + ((b.size || [1, 1, 1]).reduce((s, v) => s + v - 1, 0)) / 2;
  const cubes = [...blocks].sort((p, q) => depth(p) - depth(q)).map(cube).join("");
  // labels sit in a column on each side, joined to their block's front corner by a line
  let labels = "";
  for (const side of ["l", "r"]) {
    const list = blocks.filter((b) => b.label && b.side === side).map((b) => {
      const [x, y, z] = b.at, [dx, dy, dz] = b.size || [1, 1, 1];
      // the middle of the face that looks at the label: the left (+z) face or the right (+x) face
      const [px, py] = side === "l" ? P(x + dx / 2, y + dy / 2, z + dz) : P(x + dx, y + dy / 2, z + dz / 2);
      return { b, px, py };
    });
    for (const { b, px, py } of list) {
      const ly = py + (b.dy || 0), lx = side === "l" ? 30 : w - 30;
      const ex = side === "l" ? lx + 250 : lx - 250;
      labels += `<polyline points="${px},${py} ${ex},${ly} ${side === "l" ? ex - 6 : ex + 6},${ly}" fill="none" stroke="#e0b84a" stroke-width="2"/>` +
        `<circle cx="${px}" cy="${py}" r="4" fill="#e0b84a"/>` +
        `<text x="${side === "l" ? ex - 12 : ex + 12}" y="${ly + 6}" text-anchor="${side === "l" ? "end" : "start"}" class="n">${b.label}</text>` +
        (b.sub ? `<text x="${side === "l" ? ex - 12 : ex + 12}" y="${ly + 26}" text-anchor="${side === "l" ? "end" : "start"}" class="s">${b.sub}</text>` : "");
    }
  }
  return `<!DOCTYPE html><html><body style="margin:0;background:#1e1f22">
<svg id="d" xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}" font-family="Segoe UI, Helvetica, Arial, sans-serif">
<style>.n{fill:#f2f3f5;font-size:19px;font-weight:600}.s{fill:#b5bac1;font-size:15px}.t{fill:#f2f3f5;font-size:24px;font-weight:700}.f{fill:#949ba4;font-size:15px}</style>
<rect width="${w}" height="${h}" fill="#1e1f22"/>
<text x="30" y="42" class="t">${title}</text>
${cubes}${labels}
<text x="30" y="${h - 22}" class="f">${foot}</text>
</svg></body></html>`;
}

// Layer views: one top-down grid per layer, as build guides do. Positions are from a Schematica save of a
// working build: x grows to the right, z downwards on the page, y is the layer. Power, pipes and decoration are left out.
const NAME = {
  tp: "Transposer", me: "ME Interface", ad: "Adapter", ap: "Industrial Apiary", pc: "Computer", kb: "Keyboard",
  ro: "Robot", ch: "Charger", rs: "Lever", ca: "OC cable", bh: "Bee House", sc: "Screen", mc: "ME cable",
};
K.sc = K.pc; K.mc = ["#4b3f6b", "#3a3154", "#2d2641"];
function layers(blocks, { title, foot, x0, x1, z0, z1, ys, cell, note }) {
  const cols = x1 - x0 + 1, rows = z1 - z0 + 1, gw = cols * cell, gh = rows * cell, gap = 70, top = 110;
  const w = Math.max(60 + ys.length * gw + (ys.length - 1) * gap, 900), h = top + gh + 120;
  let out = "";
  ys.forEach(([y, label], k) => {
    const gx = 30 + k * (gw + gap);
    out += `<text x="${gx}" y="${top - 18}" class="l">${label}</text>`;
    for (let i = 0; i < cols; i++) for (let j = 0; j < rows; j++)
      out += `<rect x="${gx + i * cell}" y="${top + j * cell}" width="${cell}" height="${cell}" fill="#26282c" stroke="#33363b"/>`;
    for (const b of blocks.filter((b) => b.at[1] === y)) {
      const [x, , z] = b.at, [dx, , dz] = b.size || [1, 1, 1];
      const bx = gx + (x - x0) * cell, by = top + (z - z0) * cell, bw = dx * cell, bh = dz * cell;
      const [fill, , edge] = K[b.kind];
      const dark = ["tp", "me", "ro", "ca", "pc", "sc", "mc", "rs"].includes(b.kind);
      const small = b.kind === "ca" || b.kind === "rs" || b.kind === "mc";
      const pad = small ? cell * 0.18 : 4;
      out += `<rect x="${bx + pad}" y="${by + pad}" width="${bw - 2 * pad}" height="${bh - 2 * pad}" rx="6" fill="${fill}" stroke="${b.hi ? "#f0c040" : edge}" stroke-width="${b.hi ? 5 : 2}"/>`;
      const words = (b.label || NAME[b.kind]).split(" ");
      const lines = words.length > 1 && (b.label || NAME[b.kind]).length > 9 ? [words.slice(0, Math.ceil(words.length / 2)).join(" "), words.slice(Math.ceil(words.length / 2)).join(" ")] : [words.join(" ")];
      lines.forEach((t, n) => out += `<text x="${bx + bw / 2}" y="${by + bh / 2 + (n - (lines.length - 1) / 2) * 18 + 6}" text-anchor="middle" class="c" fill="${dark ? "#f2f3f5" : "#1e1f22"}">${t}</text>`);
    }
  });
  return { w, h, html: `<!DOCTYPE html><html><body style="margin:0;background:#1e1f22">
<svg id="d" xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}" font-family="Segoe UI, Helvetica, Arial, sans-serif">
<style>.c{font-size:15px;font-weight:600}.l{fill:#f2f3f5;font-size:18px;font-weight:600}.t{fill:#f2f3f5;font-size:24px;font-weight:700}.f{fill:#949ba4;font-size:15px}</style>
<rect width="${w}" height="${h}" fill="#1e1f22"/>
<text x="30" y="44" class="t">${title}</text>
${out}
<text x="30" y="${h - 54}" class="f">${note}</text>
<text x="30" y="${h - 28}" class="f">${foot}</text>
</svg></body></html>` };
}

const machines = [
  { at: [4, 0, 3], kind: "ma", label: "Mutatron" },
  { at: [3, 1, 3], kind: "ma", label: "Sampler" },
  { at: [4, 1, 3], kind: "tp", hi: true },
  { at: [5, 1, 3], kind: "ca" },
  { at: [4, 1, 2], kind: "me" },
  { at: [5, 1, 2], kind: "ad", label: "Adapter 1 + Database" },
  { at: [4, 1, 4], kind: "ap" },
  { at: [6, 1, 2], kind: "pc" },
  { at: [7, 1, 2], kind: "ad", label: "Adapter 2" },
  { at: [8, 1, 2], kind: "bh" },
  { at: [4, 2, 3], kind: "ma", label: "Imprinter" },
  { at: [6, 2, 2], kind: "sc", size: [3, 1, 1], label: "Screen (3 wide, 2 high)" },
];
const robot = [
  { at: [10, 0, 2], kind: "mc" },
  { at: [11, 0, 2], kind: "ca" },
  { at: [10, 1, 1], kind: "ad", label: "Adapter 3" },
  { at: [10, 1, 2], kind: "me", label: "ME Interface 2" },
  { at: [11, 1, 2], kind: "tp", hi: true, label: "Transposer 2" },
  { at: [11, 1, 3], kind: "ma", label: "Genetic Transposer" },
  { at: [11, 2, 2], kind: "ro" },
  { at: [11, 2, 3], kind: "ch" },
  { at: [11, 2, 4], kind: "rs" },
];

mkdirSync(root + "discord/img", { recursive: true });
const browser = await chromium.launch();
const tab = await browser.newPage({ viewport: { width: 1200, height: 600 }, deviceScaleFactor: 2 });
const jobs = [
  ["setup_machines", layers(machines, { x0: 3, x1: 8, z0: 2, z1: 4, cell: 96,
    ys: [[0, "Layer 1 (bottom)"], [1, "Layer 2"], [2, "Layer 3"]],
    title: "The machines: one Transposer (outlined) touches all of them",
    note: "Seen from above. Adapter 1 holds the Database Upgrade and touches the ME Interface; Adapter 2 touches the Bee House. The Apiary has open sky above it.",
    foot: "Which machine is on which side of the Transposer doesn't matter. From a working build; power, pipes and decoration left out." })],
  ["setup_robot", layers(robot, { x0: 10, x1: 11, z0: 1, z1: 4, cell: 110,
    ys: [[0, "Layer 1 (bottom)"], [1, "Layer 2"], [2, "Layer 3"]],
    title: "Optional: the robot that crafts species templates",
    note: "Seen from above. Adapter 3 touches ME Interface 2; the lever is on the Charger's side.",
    foot: "OC cable to the computer, ME cable to the bee network. The robot goes on top of Transposer 2 (or under it)." })],
];
for (const [name, { w, h, html }] of jobs) {
  await tab.setViewportSize({ width: w, height: h });
  await tab.setContent(html);
  await tab.locator("#d").screenshot({ path: `${root}discord/img/${name}.png` });
  console.log(`wrote discord/img/${name}.png`);
}
await browser.close();
