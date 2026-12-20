// Recreate the background of the sample. No image files are used as inputs.
// Optional artwork tool only. Tested with Node.js 24 and sharp 0.35.6.
//   node Scripts/landscape.cjs > alpine.jpg
const sharp = require("sharp");

if (process.stdout.isTTY) {
  console.error("Redirect the JPEG to a file, e.g. node Scripts/landscape.cjs > alpine.jpg");
  process.exit(1);
}

// A fixed sequence keeps the ridges, clouds and paper grain reproducible.
let seed = 802;
function random() {
  seed = (1664525 * seed + 1013904223) >>> 0;
  return seed / 4294967296;
}

const width = 2200, height = 1000;
const rgb = Buffer.alloc(width * height * 3);
const field = Float64Array.from({ length: 512 * 512 }, () => random() - 0.5);
const at = (x, y) => field[(x & 511) + ((y & 511) << 9)];
const mix = (a, b, t) => a + (b - a) * t;
const clamp = x => Math.min(1, Math.max(0, x));
const smooth = t => t * t * (3 - 2 * t);

function noise(x, y) {
  const i = Math.floor(x), j = Math.floor(y);
  const u = smooth(x - i), v = smooth(y - j);
  return mix(mix(at(i, j), at(i + 1, j), u), mix(at(i, j + 1), at(i + 1, j + 1), u), v);
}

function fractal(x, y, octaves = 7, decay = 0.54) {
  let value = 0, scale = 1;
  for (let i = 0; i < octaves; i++) {
    value += noise(x, y) * scale;
    scale *= decay;
    x = x * 2.07 + 41;
    y = y * 2.03 + 13;
  }
  return value;
}

// Far to near: ridge heights at ten equal intervals, crest RGB, mist RGB.
const levels = [
  [[.64,.62,.61,.57,.55,.50,.42,.39,.33,.42,.37], [172,198,207], [255,244,219]],
  [[.72,.66,.65,.63,.58,.55,.50,.45,.40,.49,.46], [123,168,193], [243,235,212]],
  [[.64,.68,.73,.70,.66,.60,.55,.59,.55,.51,.45], [84,140,174], [209,223,213]],
  [[.67,.71,.78,.79,.76,.70,.66,.63,.60,.58,.57], [51,111,152], [199,216,215]],
  [[.78,.80,.83,.85,.79,.74,.74,.75,.68,.66,.62], [46,100,135], [164,199,206]],
  [[.75,.79,.85,.86,.87,.91,.85,.82,.77,.74,.71], [27,77,108], [100,157,178]],
  [[.88,.92,.95,1,.98,.96,.93,.88,.85,.80,.81], [17,56,84], [50,103,127]],
  [[.90,.96,1.01,1.1,1.12,1.03,.99,.94,.92,.87,.84], [11,40,58], [24,60,82]]
];

for (let i = 0; i < width; i++) {
  const x = i / width, u = x * 10, k = Math.floor(u);
  const ridges = levels.map(([base], l) =>
    mix(base[k], base[k + 1], u - k)
    + fractal(x * 12, 73 * l + 7, 9, .64) * (.055 - l * .004)
    + fractal(x * 160, 8 * l, 5) * l * .0025
    - random() * .00026 * l * l);

  for (let j = 0; j < height; j++) {
    const y = j / height;
    const layer = ridges.findLastIndex(ridge => ridge < y);
    const grain = 11 * (random() + random() - 1) + fractal(x * 210, y * 90, 3) * 3;
    let color;
    if (layer === -1) {
      const d = Math.hypot((x - .726) * 2.2, y - .315);
      const t = clamp(.14 + y * 1.52 + (.6 - x) * .35 + noise(5 * x, y * 3) * .05);
      const clouds = fractal(x * 6, y * 15 + fractal(x * 3, y * 4) * .5, 8, .58);
      const sun = clamp((.127 - d) * 1200);
      const fog = clamp((clouds - .14) * 2) * .74;
      color = [132,184,221].map((c, b) =>
        mix(mix(mix(c, [255,249,228][b], t), 255, fog), [255,147+90*y,81+180*y][b], sun));
    } else {
      const [, top, bottom] = levels[layer], z = y - ridges[layer];
      const lit = fractal((x + y * .5) * 32, y * 8 + layer, 7, .62);
      const mist = fractal(x * 7, 30 * y + layer, 6, .55);
      const intensity = clamp(.04 + z * 4 + mist * .27 + lit * .14 + (.65 - x) * .16);
      color = top.map((c, b) => mix(c, bottom[b], intensity));
    }
    for (let b = 0; b < 3; b++) {
      rgb[(j * width + i) * 3 + b] = Math.max(0, Math.min(255, color[b] + grain));
    }
  }
}

sharp(rgb, { raw: { width, height, channels: 3 } })
  .jpeg({ quality: 89 })
  .toBuffer()
  .then(bytes => process.stdout.write(bytes));
