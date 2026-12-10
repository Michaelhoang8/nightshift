"""Replay a month's input files through the Python model, in the same order
operations ran the jobs, and return the model's loan book.

The model never reads anything the COBOL programs wrote: only the inputs
(seed, conversion, daily transaction files) and the operator's fix.
"""
from __future__ import annotations

import json
from pathlib import Path

from model import Book

ROOT = Path(__file__).resolve().parent.parent


def replay(datasets: Path = ROOT / "datasets", inbound: Path = ROOT / "inbound") -> tuple[Book, dict]:
    scenario = json.loads((datasets / "scenario.json").read_text())
    book = Book()
    stats = {"rejects": 0, "exceptions": 0, "statements": 0, "out_of_balance": 0, "flushed_days": []}
    book.load((datasets / "CU.LOAN.SEED").read_text().splitlines(), scenario["load_date"], "INIT")
    for bdate in scenario["days"]:
        if bdate == scenario["conversion_day"]:
            book.load((datasets / f"CU.LOAN.CONVERT.D{bdate}").read_text().splitlines(), bdate, "ADD")
        trans = datasets / f"CU.LOAN.TRANS.D{bdate}"
        if bdate == scenario["truncated_day"]:
            # the night first ran against the cut-short file and posted nothing;
            # the rerun used the resent copy
            first_rc, _, _ = book.validate(_truncated(trans, inbound, bdate), bdate)
            assert first_rc == 16, "the truncated file should have been refused"
            trans = inbound / f"CU.LOAN.TRANS.D{bdate}.RESEND"
        rc, valid, rejects = book.validate(trans.read_text().splitlines(), bdate)
        stats["rejects"] += len(rejects)
        if rc >= 8:
            stats["flushed_days"].append(bdate)
            continue
        stats["exceptions"] += len(book.post(valid, bdate))
        # the operator's change ticket on the night of the abend
        loan = book.loans.get(scenario["bad_rate_loan"])
        if loan is not None and not loan.rate_raw.strip() and bdate > scenario["conversion_day"]:
            loan.rate_raw = scenario["bad_rate_fix"].replace(".", "")
        book.accrue(bdate)
        printed, oob = book.statements(bdate)
        stats["statements"] += printed
        stats["out_of_balance"] += oob
    return book, stats


def _truncated(trans: Path, inbound: Path, bdate: str) -> list[str]:
    """The cut-short file as it first arrived (the resend replaced it on disk)."""
    full = (inbound / f"CU.LOAN.TRANS.D{bdate}.RESEND").read_text().splitlines()
    details = [l for l in full if l.startswith("D")]
    return [full[0]] + details[:len(details) - 25] + [full[-1]]
