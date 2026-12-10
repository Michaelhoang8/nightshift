"""Generate a synthetic credit union loan book and a month of daily
transaction files, in the fixed-width layouts the COBOL programs read.

Everything is fictional and seeded, so a run is repeatable. The month also
contains the incidents the demo is built around:

  * the 12th: a payment channel sends 14 records with corrupted amounts
  * the 18th: 40 loans arrive from an acquired credit union; one of them
    has a blank interest rate
  * the 23rd: the transaction file is cut short in transmission, so its
    trailer no longer matches; a complete copy is resent

usage: python tools/gen_data.py [--loans 12000] [--month 2026-11] [--seed 7]
"""
from __future__ import annotations

import argparse
import calendar
import json
import random
from datetime import date, timedelta
from decimal import ROUND_HALF_UP, Decimal
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DATASETS = ROOT / "datasets"
INBOUND = ROOT / "inbound"

FIRST = ("Avery Blake Casey Devon Elliot Farah Gwen Hana Imran Jonah Kiran Lena Malik Nora Owen Priya "
         "Quinn Rosa Samir Tess Uma Victor Wren Yusuf Zoe Aditi Bruno Chloe Diego Esme Felix Grace Hugo "
         "Ines Jasper Keiko Liam Maya Nikhil Olivia Pablo Rhea Soren Talia Vikram Willa Xavier Yara").split()
LAST = ("Abbott Barnes Chen Dubois Ellis Fraser Garcia Haddad Ito Jensen Kowalski Lam Mbeki Novak Okafor "
        "Patel Quintero Reyes Singh Tremblay Usman Vargas Walsh Xu Yilmaz Zhang Bergeron Castillo Dang "
        "Fischer Gill Henry Ibrahim Joshi Kaur Lindqvist Moreau Nguyen O'Neil Pereira Roy Sato Tran "
        "Wong").split()

PRODUCTS = [("AUT", 0.35), ("PER", 0.25), ("MTG", 0.20), ("LOC", 0.20)]
RATES = {"AUT": (5.49, 8.99), "PER": (8.99, 13.99), "MTG": (4.29, 5.99), "LOC": (7.45, 11.95)}


def money(x) -> Decimal:
    return Decimal(str(x)).quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)


def num(value: Decimal, digits: int, scale: int = 2) -> str:
    return f"{int((value * (10 ** scale)).to_integral_value()):0{digits}d}"


def seed_record(loan: dict) -> str:
    rec = (f"{loan['id']:<10}{loan['member']:<8}{loan['name'][:30]:<30}{loan['product']:<3}"
           f"{loan['open_date']}{loan['rate_raw']}{loan['due_day']:02d}"
           f"{num(loan['orig'], 11)}{num(loan['limit'], 11)}{num(loan['balance'], 11)}"
           f"{num(loan['installment'], 9)}{loan['next_due']}{num(loan['past_due'], 9)}"
           f"{loan['dpd']:04d}   ")
    assert len(rec) == 133, len(rec)
    return rec


def amortized_payment(balance: Decimal, annual_rate: float, months: int) -> Decimal:
    r = annual_rate / 12
    return money(float(balance) * r / (1 - (1 + r) ** -months))


def make_loan(rng: random.Random, n: int, month_start: date, prefix: str = "CU1") -> dict:
    product = rng.choices([p for p, _ in PRODUCTS], [w for _, w in PRODUCTS])[0]
    lo, hi = RATES[product]
    rate = round(rng.uniform(lo, hi), 2) / 100
    due_day = rng.randint(1, 28)
    if product == "MTG":
        orig = money(rng.randrange(150_000, 700_000, 5_000))
        balance = money(float(orig) * rng.uniform(0.35, 0.97))
        months = rng.randint(120, 300)
    elif product == "AUT":
        orig = money(rng.randrange(8_000, 60_000, 500))
        balance = money(float(orig) * rng.uniform(0.15, 0.95))
        months = rng.randint(12, 72)
    elif product == "PER":
        orig = money(rng.randrange(2_000, 35_000, 250))
        balance = money(float(orig) * rng.uniform(0.1, 0.95))
        months = rng.randint(6, 60)
    else:
        orig = money(0)
        limit = money(rng.randrange(5_000, 50_001, 2_500))
    limit = locals().get("limit", money(0))
    if product == "LOC":
        balance = money(float(limit) * rng.uniform(0.0, 0.85))
        installment = money(0)
    else:
        installment = amortized_payment(balance, rate, months)
    opened = month_start - timedelta(days=rng.randint(60, 3000))
    return {
        "id": f"{prefix}{n:07d}", "member": f"M{rng.randint(1_000_000, 9_999_999)}",
        "name": f"{rng.choice(FIRST)} {rng.choice(LAST)}".upper(), "product": product,
        "open_date": opened.strftime("%Y%m%d"), "rate": rate, "rate_raw": f"{round(rate * 100000):06d}",
        "due_day": due_day, "orig": orig, "limit": limit, "balance": balance,
        "installment": installment,
        "next_due": date(month_start.year, month_start.month, due_day).strftime("%Y%m%d"),
        "past_due": money(0), "dpd": 0,
    }


def min_payment(loan: dict) -> Decimal:
    if loan["product"] == "LOC":
        return max(money(float(loan["balance"]) * 0.03), money(25))
    return loan["installment"]


class DayFile:
    def __init__(self, day: date):
        self.day, self.records, self.seq = day, [], 0

    def add(self, loan_id: str, typ: str, amount, channel: str, rng: random.Random, eff: str | None = None,
            amount_text: str | None = None):
        self.seq += 1
        amt = amount_text if amount_text is not None else num(money(amount), 9)
        ref = "".join(rng.choice("ABCDEFGHJKLMNPQRSTUVWXYZ23456789") for _ in range(16))
        rec = (f"D{loan_id:<10}{typ}{amt}{eff or self.day.strftime('%Y%m%d')}{self.seq:06d}"
               f"{channel}{ref}")
        self.records.append(rec.ljust(80)[:80].rstrip())

    def text(self, drop_last: int = 0) -> str:
        details = self.records
        count, total = len(details), Decimal(0)
        for r in details:
            a = r.ljust(80)[14:23]
            if a.isdigit():
                total += Decimal(int(a)) / 100
        kept = details[:len(details) - drop_last] if drop_last else details
        header = f"HCOREPMT {self.day:%Y%m%d}"
        trailer = f"T{count:07d}{num(total, 15)}"
        return "\n".join([header] + kept + [trailer]) + "\n"


def generate(loans_n: int, month: str, seed: int) -> dict:
    rng = random.Random(seed)
    year, mon = map(int, month.split("-"))
    start = date(year, mon, 1)
    days = [date(year, mon, k) for k in range(1, calendar.monthrange(year, mon)[1] + 1)]
    load_date = start - timedelta(days=1)

    loans = [make_loan(rng, n, start) for n in range(1, loans_n + 1)]
    behaviour = {}
    for loan in loans:
        b = rng.choices(["good", "late", "struggling", "hardship", "nsf", "payoff"],
                        [84, 7, 4.5, 1.2, 2, 1.3])[0]
        behaviour[loan["id"]] = b
        if b == "struggling":
            # already behind when the month starts
            missed = rng.randint(1, 4)
            loan["past_due"] = money(min_payment(loan) * missed)
            loan["dpd"] = min(30 * (missed - 1) + rng.randint(5, 25), 118)
    DATASETS.mkdir(exist_ok=True)
    INBOUND.mkdir(exist_ok=True)
    (DATASETS / "CU.LOAN.SEED").write_text("\n".join(seed_record(l) for l in loans) + "\n")

    files = {day: DayFile(day) for day in days}
    closed_after: dict[str, date] = {}
    ids = [l["id"] for l in loans]

    def due_dates(loan):
        return [d for d in days if d.day == loan["due_day"]]

    for loan in loans:
        b, lid = behaviour[loan["id"]], loan["id"]
        chan = rng.choice(["PAD", "PAD", "PAD", "ONL", "BR "])
        amount = min_payment(loan)
        for due in due_dates(loan):
            if b in ("good", "nsf", "hardship"):
                pay_day = max(start, due - timedelta(days=rng.choice([0, 0, 0, 1, 2, 3])))
                extra = money(rng.choice([0, 0, 0, 0, 10, 25, 50])) if loan["product"] != "LOC" else money(0)
                files[pay_day].add(lid, "PMT", amount + extra, chan, rng)
                if b == "nsf":
                    rev_day = pay_day + timedelta(days=rng.randint(2, 4))
                    if rev_day in files:
                        files[rev_day].add(lid, "REV", amount + extra, "BR ", rng)
            elif b == "late":
                pay_day = due + timedelta(days=rng.randint(3, 20))
                if pay_day in files:
                    files[pay_day].add(lid, "PMT", amount, "ONL", rng)
            elif b == "struggling":
                roll = rng.random()
                if roll < 0.35:       # catches up
                    pay_day = rng.choice(days[3:])
                    files[pay_day].add(lid, "PMT", loan["past_due"] + amount, "BR ", rng)
                elif roll < 0.65:     # pays something
                    pay_day = rng.choice(days)
                    files[pay_day].add(lid, "PMT", money(float(amount) * rng.uniform(0.3, 0.9)), "ONL", rng)
                # otherwise nothing at all
        if b == "hardship":
            on_day = rng.choice(days[:20])
            files[on_day].add(lid, "HON", 0, "BR ", rng)
            if rng.random() < 0.3:
                files[rng.choice([d for d in days if d > on_day + timedelta(days=4)] or days[-1:])].add(
                    lid, "HOF", 0, "BR ", rng)
        if b == "payoff" and loan["product"] != "LOC":
            pay_day = rng.choice(days[:25])
            est = loan["balance"] + money(float(loan["balance"]) * loan["rate"] * (pay_day.day + 3) / 365) + money(10)
            files[pay_day].add(lid, "PMT", est, "BR ", rng)
            closed_after[lid] = pay_day
        if loan["product"] == "LOC":
            for _ in range(rng.choice([0, 0, 1, 1, 2, 3])):
                draw = money(rng.randrange(50, 3001, 25))
                if rng.random() < 0.04:            # will hit the limit
                    draw = money(loan["limit"])
                files[rng.choice(days)].add(lid, "DSB", draw, "ONL", rng)
        if rng.random() < 0.004:
            files[rng.choice(days)].add(lid, "FEE", money(15), "BR ", rng)

    # automatic payments that keep coming after a payoff: rejected as R05
    for lid, paid_day in list(closed_after.items())[:12]:
        later = [d for d in days if d > paid_day + timedelta(days=2)]
        if later:
            files[rng.choice(later)].add(lid, "PMT", money(250), "PAD", rng)
    # everyday noise that validation must catch
    for day in days:
        f = files[day]
        for _ in range(rng.randint(0, 3)):
            f.add(f"CU1{rng.randint(loans_n + 1, 9_999_999):07d}", "PMT", money(rng.randint(50, 900)), "ONL", rng)
        if rng.random() < 0.4:
            f.add(rng.choice(ids), "PMT", money(rng.randint(50, 900)), "ONL", rng,
                  eff=(day - timedelta(days=1)).strftime("%Y%m%d"))
        if rng.random() < 0.25:
            f.add(rng.choice(ids), "XFR", money(100), "ONL", rng)
        if rng.random() < 0.2:
            non_loc = rng.choice([l["id"] for l in loans if l["product"] != "LOC"][:500])
            f.add(non_loc, "DSB", money(500), "ONL", rng)
        if day.day == 2:
            # reversal of an October payment: more than this month's payments
            f.add(rng.choice(ids), "REV", money(600), "BR ", rng)
    # the 12th: a channel sends corrupted amounts
    burst = files[date(year, mon, 12)]
    for _ in range(14):
        burst.add(rng.choice(ids), "PMT", 0, "ONL", rng, amount_text=f"0001{rng.randint(10, 99)}A{rng.randint(10, 99)}")

    # the 18th: loans migrated from an acquired credit union
    conv_day = date(year, mon, 18)
    migrated = [make_loan(rng, n, start, prefix="CU2") for n in range(1, 41)]
    for m in migrated:
        m["next_due"] = (date(year, mon + 1, m["due_day"]) if mon < 12 else date(year + 1, 1, m["due_day"])).strftime("%Y%m%d")
    bad = migrated[16]
    bad["rate_raw"] = "      "          # blank in the acquired system's file
    (DATASETS / f"CU.LOAN.CONVERT.D{conv_day:%Y%m%d}").write_text(
        "\n".join(seed_record(m) for m in migrated) + "\n")

    trunc_day = date(year, mon, 23)
    for day in days:
        text = files[day].text()
        (DATASETS / f"CU.LOAN.TRANS.D{day:%Y%m%d}").write_text(
            files[day].text(drop_last=25) if day == trunc_day else text)
        if day == trunc_day:
            (INBOUND / f"CU.LOAN.TRANS.D{day:%Y%m%d}.RESEND").write_text(text)

    scenario = {
        "month": month, "load_date": load_date.strftime("%Y%m%d"),
        "days": [d.strftime("%Y%m%d") for d in days], "loans": loans_n,
        "conversion_day": conv_day.strftime("%Y%m%d"), "bad_rate_loan": bad["id"],
        "bad_rate_fix": f"{bad['rate']:.5f}",
        "truncated_day": trunc_day.strftime("%Y%m%d"),
        "transactions": sum(len(f.records) for f in files.values()),
    }
    (ROOT / "datasets" / "scenario.json").write_text(json.dumps(scenario, indent=2) + "\n")
    return scenario


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--loans", type=int, default=12000)
    ap.add_argument("--month", default="2026-11")
    ap.add_argument("--seed", type=int, default=7)
    args = ap.parse_args()
    print(json.dumps(generate(args.loans, args.month, args.seed), indent=2))


if __name__ == "__main__":
    main()
