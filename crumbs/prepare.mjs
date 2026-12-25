// Adds each loan's usual payment, so the COBOL and the page start from the same file: node crumbs/prepare.mjs
import { readFileSync, writeFileSync } from 'node:fs';
import { payment } from './crumbs.js';

const file = new URL('loans.csv', import.meta.url), rows = readFileSync(file, 'utf8').trim().split(/\r?\n/).slice(1).map((l) => { const [a, r, m] = l.split(',').map(Number); return [a, Math.round(r * 100), m]; });
const money = (c) => (c / 100).toFixed(2);
writeFileSync(file, 'amount,rate,months,payment\n' + rows.map(([a, r, m]) => `${a.toFixed(0)},${money(r)},${m},${money(payment(a * 100, r, m))}`).join('\n') + '\n');
