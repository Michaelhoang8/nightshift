// Packs the page, its numbers and its lettering into one file: node crumbs/build.mjs
import { readFileSync, writeFileSync } from 'node:fs';

const here = (p) => new URL(p, import.meta.url), text = (p) => readFileSync(here(p), 'utf8').replaceAll('\r\n', '\n');
const font = (n) => readFileSync(here(`../site/fonts/${n}.woff2`)).toString('base64');

export function page() {
  const r = JSON.parse(text('results.json')), money = (c, d = 0) => `$${(Math.abs(c) / 100).toLocaleString('en-CA', { minimumFractionDigits: d, maximumFractionDigits: d })}`;
  const put = {
    SIGN: font('monoton-latin-400-normal'), TEXT: font('kanit-latin-500-normal'), FAT: font('kanit-latin-800-normal'),
    CODE: (text('crumbs.js') + text('page/page.js')).replaceAll('export ', ''), RESULTS: JSON.stringify(r),
    LOANS: r.loans.toLocaleString('en-CA'), LENT: `$${Math.round(r.lent / 1e8)} million`, FAIR: `$${(r.fair / 1e8).toFixed(1)} million`,
    DOWN: money(r.ways.down.off), UP: money(r.ways.up.off), NEAREST: money(r.ways.nearest.off, 2), WORST: money(Math.max(r.ways.up.most, -r.ways.down.least), 2), HALVES: r.halves === 0 ? 'not once' : `${r.halves} times`,
    SAME: r.ways.even.total === r.ways.nearest.total ? 'the same to the cent' : 'different',
  };
  return text('page/source.html').replace(/@@([A-Z]+)@@/g, (_, k) => { if (!(k in put)) throw new Error(k); return put[k]; });
}

if (process.argv[1]?.endsWith('build.mjs')) writeFileSync(here('../site/half-a-cent.html'), page());
