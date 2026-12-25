// Where do the fractions of a cent go? Interest is worked out every night, and it never comes to a whole number of cents.
// Money is whole cents and rates are hundredths of a percent, so every sum here is exact.
export const YEAR = 365, NIGHTS = 30, MONTHS = 12, PARTS = 10000 * YEAR;       // one night's interest is cents x rate / PARTS

export const WAYS = {
  nearest: { name: 'To the nearest cent', cobol: 'ROUNDED', cut: (n) => Math.floor((2 * n + PARTS) / (2 * PARTS)) },
  even: { name: 'Nearest, and a dead half goes to the even cent', cobol: 'ROUNDED MODE IS NEAREST-EVEN', cut: (n) => { const q = Math.floor(n / PARTS), left = 2 * (n - q * PARTS); return left > PARTS || (left === PARTS && q % 2) ? q + 1 : q; } },
  down: { name: 'Drop the fraction', cobol: '(nothing at all)', cut: (n) => Math.floor(n / PARTS) },
  up: { name: 'Always up to the next cent', cobol: 'ROUNDED MODE IS AWAY-FROM-ZERO', cut: (n) => Math.ceil(n / PARTS) },
};

// The usual level payment, in cents.
export function payment(cents, rate, months) {
  const r = rate / 120000;
  return Math.round(r ? (cents * r) / (1 - (1 + r) ** -months) : cents / months);
}

// A year of one loan. `fair` keeps every fraction until the month's end and rounds once; the payments follow it.
export function year(cents, rate, pay) {
  const out = { fair: 0, ...Object.fromEntries(Object.keys(WAYS).map((k) => [k, 0])), nights: [], months: [] };
  let owed = cents;
  for (let m = 0; m < MONTHS && owed > 0; m++) {
    const night = owed * rate, month = WAYS.nearest.cut(night * NIGHTS), each = { fair: month };
    for (const [k, w] of Object.entries(WAYS)) each[k] = w.cut(night) * NIGHTS;
    for (const k of Object.keys(each)) out[k] += each[k];
    out.nights.push(night); out.months.push(each);
    owed = Math.max(0, owed + month - pay);
  }
  return out;
}
