// Labels screenshots of the build for the writeup: discord/img/src/*.png -> discord/img/photo_*.png.
// usage: node tools/annotate.mjs
import { chromium } from "playwright";
import { readFileSync } from "node:fs";

const root = new URL("..", import.meta.url).pathname;
const jobs = [
  {
    src: "main_front.png", out: "photo_machines.png", W: 662, H: 678, PAD: 520,
    // [x, y] on the screenshot, the label and its second line
    marks: [
      [330, 250, "Imprinter", "on top of the Transposer"],
      [200, 372, "Sampler", "beside the Transposer"],
      [330, 385, "Industrial Apiary", "one block closer: in front of the Transposer"],
      [330, 505, "Mutatron", "under the Transposer"],
    ],
    extra: ["Transposer", "hidden behind the Apiary"],
    foot: "The Apiary is one block closer than the rest. The other three touch the Transposer behind it.",
  },
  {
    src: "robot_top.png", out: "photo_robot.png", W: 938, H: 606, PAD: 460,
    marks: [
      [235, 145, "Adapter", "touching ME Interface 2"],
      [395, 145, "ME Interface 2", "on the bee network"],
      [395, 250, "Robot", "on top of Transposer 2"],
      [555, 345, "Genetic Transposer", "touching Transposer 2"],
    ],
    extra: ["Transposer 2", "hidden under the robot"],
    foot: "Seen from above. The Charger, touching the robot, is out of view.",
  },
];
const browser = await chromium.launch();
for (const j of jobs) {
  const img = readFileSync(root + "discord/img/src/" + j.src).toString("base64");
  const { W, H, PAD } = j, step = Math.min(120, (H - 120) / j.marks.length);
  let svg = "";
  j.marks.forEach(([x, y, a, b], i) => {
    const ly = 90 + i * step, lx = W + 60;
    svg += `<polyline points="${x},${y} ${W + 30},${ly} ${lx - 8},${ly}" fill="none" stroke="#f0c040" stroke-width="3"/>` +
      `<circle cx="${x}" cy="${y}" r="7" fill="#f0c040" stroke="#1e1f22" stroke-width="2"/>` +
      `<text x="${lx}" y="${ly + 7}" class="n">${a}</text><text x="${lx}" y="${ly + 33}" class="s">${b}</text>`;
  });
  const ey = 90 + j.marks.length * step;
  const html = `<!DOCTYPE html><html><body style="margin:0;background:#1e1f22">
<svg id="d" xmlns="http://www.w3.org/2000/svg" width="${W + PAD}" height="${H + 70}" font-family="Segoe UI, Helvetica, Arial, sans-serif">
<style>.n{fill:#f2f3f5;font-size:24px;font-weight:700}.s{fill:#b5bac1;font-size:18px}.f{fill:#949ba4;font-size:17px}</style>
<rect width="${W + PAD}" height="${H + 70}" fill="#1e1f22"/>
<image href="data:image/png;base64,${img}" x="0" y="0" width="${W}" height="${H}"/>
${svg}
<text x="${W + 60}" y="${ey + 7}" class="n">${j.extra[0]}</text><text x="${W + 60}" y="${ey + 33}" class="s">${j.extra[1]}</text>
<text x="20" y="${H + 44}" class="f">${j.foot}</text>
</svg></body></html>`;
  const tab = await browser.newPage({ viewport: { width: W + PAD, height: H + 70 }, deviceScaleFactor: 2 });
  await tab.setContent(html);
  await tab.locator("#d").screenshot({ path: root + "discord/img/" + j.out });
  await tab.close();
  console.log("wrote discord/img/" + j.out);
}
await browser.close();
