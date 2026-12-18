// node swipe.mjs <device> <label regex> [timeoutSec] [taps]
// taps > 0: tap the element's centre that many times, 2 s apart, instead of dragging
// (Pass then "Sure?": Maestro waits ~12 s after a tap on the never-settling offer card,
// past the 4 s arm window, things-wrong-a 49406874137).
// SwipeToConfirm listens on its THUMB only (left end of the track), so a Maestro
// swipe from the label's centre misses it. Find the track by its accessibility
// label, then drag from the thumb to the right end with adb.
import { execFileSync } from 'node:child_process';
import { writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';

const [dev, pattern, timeoutSec = '90', taps = '0'] = process.argv.slice(2);
const re = new RegExp(`^(?:${pattern})$`, 'i');
// iPhone simulators have no adb: the gesture goes through a one-step Maestro flow.
const ios = process.env.PLATFORM === 'ios';
function gesture(step) {
  const f = `${tmpdir()}/gesture-${process.pid}.yaml`;
  writeFileSync(f, `appId: ${process.env.APP_ID}\n---\n${step}\n`);
  execFileSync('maestro', ['--device', dev, 'test', f], { stdio: 'ignore' });
}
const deadline = Date.now() + Number(timeoutSec) * 1000;

// The topmost node under a point: the last one in draw order that contains it.
function topAt(node, x, y, hit = null) {
  const b = (node.attributes?.bounds ?? '').match(/\d+/g)?.map(Number);
  if (b && b[0] <= x && x <= b[2] && b[1] <= y && y <= b[3]) hit = node;
  for (const c of node.children ?? []) hit = topAt(c, x, y, hit);
  return hit;
}
let tree = null;
let swipes = 0;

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

while (swipes || Date.now() < deadline) {
  let bounds = null;
  try {
    const json = execFileSync('maestro', ['--device', dev, 'hierarchy'], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] });
    tree = JSON.parse(json.slice(json.indexOf('{')));
    bounds = find(tree);
  } catch {}
  if (bounds) {
    const [x1, y1, x2, y2] = bounds.match(/\d+/g).map(Number);
    const h = y2 - y1, y = Math.round((y1 + y2) / 2);
    if (Number(taps) > 0) {
      const x = Math.round((x1 + x2) / 2);
      const top = topAt(tree, x, y)?.attributes ?? {};
      console.log(`top at ${x},${y}: ${top.class ?? '?'} "${top.accessibilityText || top.text || ''}" ${top.bounds}`);
      if (ios) gesture(`- tapOn: { point: "${x},${y}", repeat: ${taps}, delay: 1500 }`);
      else for (let i = 0; i < Number(taps); i++) {
        if (i) execFileSync('sleep', ['1']); // plus the 0.5 s and the screencap: stays inside the 4 s arm window
        // What the tap did, for the step's artefacts (SHOT = results/<run>/<step>).
        const shot = (n) => process.env.SHOT && execFileSync('sh', ['-c', `adb -s ${dev} exec-out screencap -p > "${process.env.SHOT}-${n}.png"`]);
        // A held press, not `input tap`: the zero-length tap never reached the offer card's Pass (things-wrong-a 49410290168, 49418910675).
        execFileSync('adb', ['-s', dev, 'shell', 'input', 'swipe', `${x}`, `${y}`, `${x}`, `${y}`, '150']);
        execFileSync('sleep', ['0.5']); shot(`after-tap${i + 1}`);
      }
      console.log(`tapped '${pattern}' x${taps} at ${x},${y}`);
      process.exit(0);
    }
    const from = x1 + Math.round(h / 2), to = x2 - Math.round(h / 4);
    if (ios) gesture(`- swipe: { start: "${from},${y}", end: "${to},${y}", duration: 900 }`);
    else execFileSync('adb', ['-s', dev, 'shell', 'input', 'swipe', `${from}`, `${y}`, `${to}`, `${y}`, '900']);
    console.log(`swiped '${pattern}' ${from},${y} -> ${to},${y}`);
    // A loaded emulator can drop the drag (things-wrong-b 49785527427: no request, thumb back
    // at rest). Look again: still the same control means it did not take. 3 tries at most.
    if (++swipes >= 3) process.exit(0);
    execFileSync('sleep', ['4']);
    continue;
  }
  if (swipes) process.exit(0); // the control changed: the swipe took
  execFileSync('sleep', ['3']);
}
console.log(`no element matching '${pattern}' within ${timeoutSec}s`);
process.exit(1);
