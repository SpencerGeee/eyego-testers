// stdin: `maestro hierarchy` JSON. stdout: one line per labelled element, centre in points (px/2).
let s = ''; process.stdin.on('data', (d) => (s += d)).on('end', () => {
  let root; try { root = JSON.parse(s.slice(s.indexOf('{'))); } catch { console.log('(no element list)'); return; }
  const out = [];
  (function walk(n) {
    const a = n.attributes ?? {};
    const label = (a.text || a.accessibilityText || a.hintText || '').replace(/\s+/g, ' ').trim();
    const m = (a.bounds || '').match(/\d+/g);
    if (label && m) {
      const [x1, y1, x2, y2] = m.map(Number);
      if (x2 > x1 && y2 > y1) out.push(`${label.slice(0, 80)} @ ${Math.round((x1 + x2) / 4)},${Math.round((y1 + y2) / 4)}${a.clickable === 'true' ? ' [tap]' : ''}${a.enabled === 'false' ? ' [disabled]' : ''}`);
    }
    for (const c of n.children ?? []) walk(c);
  })(root);
  console.log([...new Set(out)].join('\n') || '(no labelled elements)');
});
