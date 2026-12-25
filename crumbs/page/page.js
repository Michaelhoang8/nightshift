
const $ = (id) => document.getElementById(id), COIN = 10000;                       // one coin on the page is $100
const money = (c, d = 2) => `$${(Math.abs(c) / 100).toLocaleString('en-CA', { minimumFractionDigits: d, maximumFractionDigits: d })}`;
const quiet = matchMedia('(prefers-reduced-motion: reduce)').matches;
const BUTTONS = { down: ['Drop it', '#2f6fe4'], nearest: ['Nearest cent', '#1f9d55'], up: ['Round up', '#e02f5b'] };

// The sign's bulbs
function bulbs() {
  const s = $('bulbs'), w = s.clientWidth, h = s.clientHeight, out = [], n = Math.round(w / 34), m = Math.round(h / 34);
  for (let i = 0; i <= n; i++) out.push([8 + ((w - 16) * i) / n, 6], [8 + ((w - 16) * i) / n, h - 6]);
  for (let i = 1; i < m; i++) out.push([6, (h * i) / m], [w - 6, (h * i) / m]);
  s.innerHTML = out.map(([x, y], i) => `<circle class="${(i >> 1) % 2 ? 'a' : 'b'}" cx="${x}" cy="${y}" r="5" fill="#ffe9a8"/>`).join('');
}

// The machine
let play = null;
const jitter = (i, k) => ((Math.sin(i * 127.1 + k * 311.7) * 43758.5453) % 1 + 1) % 1 - 0.5;
function start(way) {
  const w = RESULTS.ways[way], months = w.months.reduce((a, x) => [...a, a.at(-1) + x], [0]);
  play = { way, months, t0: performance.now(), done: quiet };
  for (const b of $('buttons').children) b.setAttribute('aria-pressed', b.dataset.way === way);
  say(12);
  frame();
}
const at = (m) => { const i = Math.min(11, Math.floor(m)), f = m - i; return play.months[i] + (play.months[Math.min(12, i + 1)] - play.months[i]) * f; };
function say(m) {
  const off = at(m), who = off < 0 ? 'the borrowers' : 'the lender', when = m >= 12 ? 'after a year' : `after ${Math.floor(m)} month${Math.floor(m) === 1 ? '' : 's'}`;
  $('read').innerHTML = '';
  const b = document.createElement('b'), s = document.createElement('span');
  b.textContent = Math.abs(off) < 0.5 ? '$0' : `${money(off, Math.abs(off) < 100000 ? 2 : 0)} to ${who}`;
  s.textContent = play.way === 'nearest' ? `${when}. Half the time it rounds up, half the time down, so it nearly cancels. Not even one coin's worth.` : `${when}. Each coin is $100, all of it from bits smaller than a cent.`;
  s.textContent = s.textContent[0].toUpperCase() + s.textContent.slice(1);
  $('read').append(b, s);
}

function coin(g, x, y, r, tilt = 0.34) {
  const h = r * 0.3;
  g.fillStyle = '#7c3f17'; g.beginPath(); g.ellipse(x, y + h, r, r * tilt, 0, 0, Math.PI); g.lineTo(x - r, y); g.lineTo(x + r, y); g.fill(); g.fillRect(x - r, y, 2 * r, h);
  g.beginPath(); g.ellipse(x, y + h, r, r * tilt, 0, 0, 7); g.fill();
  g.fillStyle = '#d98647'; g.beginPath(); g.ellipse(x, y, r, r * tilt, 0, 0, 7); g.fill();
  g.strokeStyle = '#9a5321'; g.lineWidth = Math.max(1, r * 0.07); g.beginPath(); g.ellipse(x, y, r * 0.76, r * tilt * 0.76, 0, 0, 7); g.stroke();
  g.fillStyle = '#f2b27a'; g.beginPath(); g.ellipse(x - r * 0.3, y - r * tilt * 0.3, r * 0.26, r * tilt * 0.2, -0.3, 0, 7); g.fill();
}

function frame() {
  const c = $('game'), dpr = devicePixelRatio || 1, w = c.clientWidth, h = c.clientHeight, g = c.getContext('2d');
  if (c.width !== Math.round(w * dpr) || c.height !== Math.round(h * dpr)) { c.width = Math.round(w * dpr); c.height = Math.round(h * dpr); }
  g.setTransform(dpr, 0, 0, dpr, 0, 0);
  const sec = (performance.now() - play.t0) / 1000, m = play.done ? 12 : Math.min(12, (sec / 6.5) * 12), small = w < 620, r = small ? w / 34 : w / 52;
  // the back wall
  g.fillStyle = '#0c7c80'; g.fillRect(0, 0, w, h);
  g.fillStyle = '#0f9094';
  for (let i = 0; i < 14; i++) { g.beginPath(); g.moveTo(w / 2, -h * 0.1); g.arc(w / 2, -h * 0.1, w * 1.2, (i * Math.PI) / 14, ((i + 0.5) * Math.PI) / 14); g.fill(); }
  const floor = h * 0.86, gap = w * 0.02, tray = (w - gap * 3) / 2;
  // two trays
  for (const [k, name] of [[0, 'Borrowers keep'], [1, 'The lender keeps']]) {
    const x = gap + k * (tray + gap);
    g.fillStyle = '#075558'; g.fillRect(x, h * 0.32, tray, floor - h * 0.32 + r);
    g.fillStyle = '#17224a'; g.fillRect(x, floor + r * 0.9, tray, h - floor);
    g.fillStyle = '#ffe9a8'; g.font = `800 ${small ? 17 : 26}px Kanit`; g.textAlign = 'center'; g.textBaseline = 'middle'; g.fillText(name, x + tray / 2, (floor + r * 0.9 + h) / 2);
  }
  // coins: each drops from the chute to its place on the pile
  const off = at(m), count = Math.floor(Math.abs(off) / COIN), side = off < 0 ? 0 : 1, x0 = gap + side * (tray + gap), cols = Math.floor((tray - r) / (r * 2.06)), total = Math.floor(Math.abs(play.months[12]) / COIN), step = r * 0.62;
  const order = Array.from({ length: cols }, (_, i) => i).sort((a, b) => Math.abs(a - (cols - 1) / 2) - Math.abs(b - (cols - 1) / 2)), high = Array(cols).fill(0), place = [];
  for (let i = 0; i < total; i++) { const best = order.reduce((a, q) => (high[q] + Math.abs(q - (cols - 1) / 2) * 0.75 < high[a] + Math.abs(a - (cols - 1) / 2) * 0.75 ? q : a), order[0]); place.push([best, high[best]++]); }
  const spot = (i) => { const [q, n] = place[i]; return [x0 + (tray - cols * r * 2.06) / 2 + (q + 0.5) * r * 2.06 + jitter(i, 1) * r * 0.22, floor - n * step]; };
  const shown = Array.from({ length: Math.min(count, total) }, (_, i) => i).sort((a, b) => place[a][1] - place[b][1] || a - b), falling = [];
  for (const i of shown) {
    const age = play.done ? 9 : (sec - (((i + 1) * COIN) / Math.abs(play.months[12])) * 6.5) * 2.2, [x, y] = spot(i);
    if (age >= 1) coin(g, x, y, r); else falling.push([i, Math.max(0, age), x, y]);
  }
  for (const [i, a, x, y] of falling) coin(g, w / 2 + (x - w / 2) * Math.min(1, a * 1.25), h * 0.17 + (y - h * 0.17) * a * a, r, 0.3 + 0.7 * Math.abs(Math.sin(a * 9 + i)));
  // the chute and the calendar
  g.fillStyle = '#17224a'; g.beginPath(); g.roundRect(w / 2 - r * 4, -10, r * 8, h * 0.17 + 10, 12); g.fill();
  g.fillStyle = '#ffc72c'; g.font = `800 ${small ? 18 : 28}px Kanit`; g.textAlign = 'center'; g.fillText(`Month ${Math.min(12, Math.floor(m) + 1)}`, w / 2, h * 0.075);
  if (play.way === 'nearest' && m >= 12) { g.fillStyle = '#fff6dc'; g.font = `800 ${small ? 20 : 34}px Kanit`; g.fillText('No coins. It evens out.', w / 2, h * 0.24); }
  if (!play.done) { const shownMonth = Math.floor(m); if (shownMonth !== play.last) { play.last = shownMonth; if (shownMonth) say(m >= 12 ? 12 : shownMonth); } if (sec > 7.4) { play.done = true; say(12); } requestAnimationFrame(frame); }
}
for (const [k, [name, colour]] of Object.entries(BUTTONS)) { const b = document.createElement('button'); b.dataset.way = k; b.textContent = name; b.style.setProperty('--c', colour); b.onclick = () => start(k); $('buttons').append(b); }

// One loan
function one() {
  const cents = Math.round(Number($('amount').value) * 100), rate = Math.round(Number($('rate').value) * 100), good = cents > 0 && cents <= 1e8 && rate > 0 && rate <= 6000;
  $('oops').textContent = good ? '' : 'Try an amount up to $1,000,000 and a rate up to 60%.';
  if (!good) return;
  const night = cents * rate, whole = Math.floor(night / PARTS), part = Math.round(((night % PARTS) / PARTS) * 10000).toString().padStart(4, '0');
  const bit = document.createElement('i'); bit.textContent = part === '10000' ? '9999' : part;
  $('night').replaceChildren(`$${(whole / 100).toFixed(2)}`, bit);
  $('ways').replaceChildren(...['down', 'nearest', 'up'].map((k) => {
    const cut = WAYS[k].cut(night), year = cut * YEAR - (night * YEAR) / PARTS, tr = document.createElement('tr');
    tr.append(...[WAYS[k].name, money(cut), Math.abs(year) < 0.5 ? 'spot on' : `${money(year)} ${year < 0 ? 'less' : 'more'} than it should be`].map((t) => { const td = document.createElement('td'); td.textContent = t; return td; }));
    return tr;
  }));
}
$('amount').oninput = $('rate').oninput = one;
one(); bulbs(); addEventListener('resize', () => { bulbs(); if (play.done) frame(); });
document.fonts.ready.then(() => start('down'));
