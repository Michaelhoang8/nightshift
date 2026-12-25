import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { PARTS, WAYS, payment, year } from './crumbs.js';
import { loans, measure } from './measure.mjs';
import { page } from './build.mjs';

const text = (p) => readFileSync(new URL(p, import.meta.url), 'utf8').replaceAll('\r\n', '\n');

test('each way of rounding', () => {
  const ask = (part) => Object.fromEntries(Object.entries(WAYS).map(([k, w]) => [k, w.cut(part)]));
  assert.deepEqual(ask(7 * PARTS), { nearest: 7, even: 7, down: 7, up: 7 });
  assert.deepEqual(ask(2.5 * PARTS), { nearest: 3, even: 2, down: 2, up: 3 });
  assert.deepEqual(ask(3.5 * PARTS), { nearest: 4, even: 4, down: 3, up: 4 });
  assert.deepEqual(ask(2.5 * PARTS + 1), { nearest: 3, even: 3, down: 2, up: 3 });
  assert.deepEqual(ask(1), { nearest: 0, even: 0, down: 0, up: 1 });
});

test('payments match a loan calculator', () => { assert.equal(payment(1000000, 1200, 36), 33214); assert.equal(payment(120000, 0, 12), 10000); });

test('a year stops when the loan is paid, and nobody can lose a cent a night', () => {
  const y = year(50000, 1500, 30000);
  assert.equal(y.nights.length, 2);
  for (const [a, r, m] of [[1500000, 1199, 60], [100000, 531, 36], [4000000, 3094, 60]]) {
    const z = year(a, r, payment(a, r, m));
    assert.ok(z.down <= z.fair + 6 && z.fair - 6 <= z.up && z.fair - z.down < 366 && z.up - z.fair < 366);
  }
});

test('the saved results come out the same from the file, and the page is current', () => {
  assert.deepEqual(JSON.parse(text('results.json')), JSON.parse(JSON.stringify(measure(loans(text('loans.csv'))))));
  assert.equal(text('../site/half-a-cent.html'), page());
});
