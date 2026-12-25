// A year of nightly interest on 10,000 real loans, rounded each way: node crumbs/measure.mjs
import { readFileSync, writeFileSync } from 'node:fs';
import { MONTHS, NIGHTS, PARTS, WAYS, year } from './crumbs.js';

const here = (p) => new URL(p, import.meta.url);
export const loans = (text) => text.trim().split(/\r?\n/).slice(1).map((l) => l.split(',').map(Number)).map(([a, r, m, p]) => ({ cents: Math.round(a * 100), rate: Math.round(r * 100), months: m, pay: Math.round(p * 100) }));

export function measure(all) {
  const r = { loans: all.length, lent: 0, fair: 0, nights: MONTHS * NIGHTS, halves: 0, ways: Object.fromEntries(Object.keys(WAYS).map((k) => [k, { total: 0, off: 0, least: Infinity, most: -Infinity, changed: 0, months: Array(MONTHS).fill(0) }])) };
  for (const l of all) {
    r.lent += l.cents;
    const y = year(l.cents, l.rate, l.pay), by = Object.fromEntries(Object.keys(WAYS).map((k) => [k, 0]));
    r.fair += y.fair;
    y.nights.forEach((night, m) => { if (2 * (night % PARTS) === PARTS) r.halves++; for (const k of Object.keys(WAYS)) r.ways[k].months[m] += y.months[m][k] - y.months[m].fair; });
    for (const k of Object.keys(by)) { const w = r.ways[k], d = y[k] - y.fair; w.total += y[k]; w.off += d; w.least = Math.min(w.least, d); w.most = Math.max(w.most, d); if (d) w.changed++; }
  }
  return r;
}

if (process.argv[1]?.endsWith('measure.mjs')) {
  const r = measure(loans(readFileSync(here('loans.csv'), 'utf8')));
  writeFileSync(here('results.json'), JSON.stringify(r, null, 1) + '\n');
  console.log(r.loans, r.lent / 100, r.fair / 100, 'dead halves', r.halves);
  for (const [k, w] of Object.entries(r.ways)) console.log(k, w.off / 100, w.least, w.most, w.changed, w.months.map((x) => Math.round(x / 100)).join(' '));
}
