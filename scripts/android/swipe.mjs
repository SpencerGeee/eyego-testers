// node swipe.mjs <device> <label regex> [timeoutSec]
// SwipeToConfirm listens on its THUMB only (left end of the track), so a Maestro
// swipe from the label's centre misses it. Find the track by its accessibility
// label, then drag from the thumb to the right end with adb.
import { execFileSync } from 'node:child_process';

const [dev, pattern, timeoutSec = '90'] = process.argv.slice(2);
const re = new RegExp(`^(?:${pattern})$`, 'i');
const deadline = Date.now() + Number(timeoutSec) * 1000;

function find(node) {
  const a = node.attributes ?? {};
  const label = a.accessibilityText || a.text || '';
  if (re.test(label.trim()) && a.bounds) return a.bounds;
  for (const c of node.children ?? []) {
    const hit = find(c);
    if (hit) return hit;
  }
  return null;
}

while (Date.now() < deadline) {
  let bounds = null;
  try {
    const json = execFileSync('maestro', ['--device', dev, 'hierarchy'], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] });
    bounds = find(JSON.parse(json.slice(json.indexOf('{'))));
  } catch {}
  if (bounds) {
    const [x1, y1, x2, y2] = bounds.match(/\d+/g).map(Number);
    const h = y2 - y1, y = Math.round((y1 + y2) / 2);
    const from = x1 + Math.round(h / 2), to = x2 - Math.round(h / 4);
    execFileSync('adb', ['-s', dev, 'shell', 'input', 'swipe', `${from}`, `${y}`, `${to}`, `${y}`, '900']);
    console.log(`swiped '${pattern}' ${from},${y} -> ${to},${y}`);
    process.exit(0);
  }
  execFileSync('sleep', ['3']);
}
console.log(`no element matching '${pattern}' within ${timeoutSec}s`);
process.exit(1);
