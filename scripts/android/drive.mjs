// node drive.mjs <who> <gps-file> <lat,lng> <m/s>: walk the point in gps-file to the target,
// one step every 2 s (run.sh/agent.sh's keeper sends the file's point to the emulator).
import { readFileSync, writeFileSync } from 'node:fs';
const [who, file, to, speed = '12'] = process.argv.slice(2);
const [la0, ln0] = readFileSync(file, 'utf8').trim().split(/\s+/).map(Number);
const [la1, ln1] = to.split(',').map(Number);
const m = Math.hypot((la1 - la0) * 111320, (ln1 - ln0) * 111320 * Math.cos((la0 * Math.PI) / 180));
const steps = Math.max(1, Math.ceil(m / (Number(speed) * 2)));
console.log(`${new Date().toTimeString().slice(0, 8)} drive ${who} ${la0},${ln0} -> ${to} ${Math.round(m)} m, ${steps} steps`);
for (let i = 1; i <= steps; i++) {
  writeFileSync(file, `${(la0 + ((la1 - la0) * i) / steps).toFixed(6)} ${(ln0 + ((ln1 - ln0) * i) / steps).toFixed(6)}\n`);
  await new Promise((r) => setTimeout(r, 2000));
}
