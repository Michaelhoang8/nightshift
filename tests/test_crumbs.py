"""The fractions of a cent, worked out a third time: exact fractions here, against the COBOL and the page's numbers."""
import csv
import json
import math
import os
import subprocess
from fractions import Fraction
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CSV = ROOT / "crumbs" / "loans.csv"


def to_even(x):
    return round(x)                                   # Python rounds a dead half to the even number


def nearest(x):
    return math.floor(x + Fraction(1, 2))


WAYS = {"nearest": nearest, "even": to_even, "down": math.floor, "up": math.ceil}


def work_out(loans):
    total = dict.fromkeys(["fair", *WAYS], 0)
    for loan in loans:
        owed, pay = Fraction(loan["amount"]) * 100, Fraction(loan["payment"]) * 100
        for _ in range(12):
            if owed <= 0:
                break
            night = owed * Fraction(loan["rate"]) / 36500
            month = nearest(night * 30)
            total["fair"] += month
            for name, cut in WAYS.items():
                total[name] += cut(night) * 30
            owed = max(0, owed + month - pay)
    return total


def cobol(path):
    env = {**os.environ, "LOANCSV": str(path), "DD_LOANCSV": str(path)}
    said = subprocess.run([ROOT / "bin" / "LNCRUMB"], env=env, capture_output=True, text=True)
    rows = {w[0].lower(): w[1] for w in map(str.split, said.stdout.splitlines()) if len(w) == 2}
    return said.returncode, {k: round(Fraction(v) * 100) for k, v in rows.items() if k != "loans"}


def test_cobol_the_page_and_exact_fractions_agree_to_the_cent():
    want = work_out(csv.DictReader(CSV.open()))
    assert cobol(CSV) == (0, want)
    page = json.loads((ROOT / "crumbs" / "results.json").read_text())
    assert {"fair": page["fair"], **{k: page["ways"][k]["total"] for k in WAYS}} == want


def test_a_dead_half_goes_where_each_way_says(tmp_path):
    # these three owe exactly 0.5, 1.5 and 2.5 cents a night
    small = tmp_path / "small.csv"
    small.write_text("amount,rate,months,payment\n36.50,5.00,12,0.15\n109.50,5.00,12,0.45\n182.50,5.00,12,0.75\n")
    want = work_out(csv.DictReader(small.open()))
    assert cobol(small) == (0, want)
    assert want["nearest"] > want["even"] > want["down"]


def test_a_missing_file_stops_it(tmp_path):
    assert cobol(tmp_path / "nothing.csv")[0] == 16
