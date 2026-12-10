"""Runs the compiled COBOL programs directly on small hand-made loan books,
and keeps the Python model in step so every test can compare the two."""
from __future__ import annotations

import csv
import os
import subprocess
import sys
from decimal import Decimal
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BIN = ROOT / "bin"
sys.path.insert(0, str(ROOT / "tools"))
sys.path.insert(0, str(Path(__file__).parent))

from gen_data import seed_record  # noqa: E402
from model import Book, loan_row  # noqa: E402


def loan(id: str, product: str = "PER", balance="5000.00", rate="0.09000", due_day: int = 15,
         installment="250.00", limit="0.00", next_due: str = "20261115", past_due="0.00", dpd: int = 0,
         rate_raw: str | None = None) -> dict:
    return {"id": id, "member": "M1234567", "name": f"TEST MEMBER {id[-3:]}", "product": product,
            "open_date": "20240105", "rate_raw": rate_raw if rate_raw is not None else f"{round(float(rate) * 100000):06d}",
            "due_day": due_day, "orig": Decimal("9000.00"), "limit": Decimal(limit), "balance": Decimal(balance),
            "installment": Decimal(installment), "next_due": next_due, "past_due": Decimal(past_due), "dpd": dpd}


def tran(loan_id: str, typ: str, amount, bus_date: str, seq: int, amount_text: str | None = None,
         eff: str | None = None) -> str:
    amt = amount_text if amount_text is not None else f"{int(Decimal(str(amount)) * 100):09d}"
    return f"D{loan_id:<10}{typ}{amt}{eff or bus_date}{seq:06d}ONLTESTREF{seq:010d}"


def trans_file(bus_date: str, details: list[str], count: int | None = None) -> str:
    total = sum(Decimal(int(r[14:23])) / 100 for r in details if r[14:23].isdigit())
    trailer = f"T{(len(details) if count is None else count):07d}{int(total * 100):015d}"
    return "\n".join([f"HCOREPMT {bus_date}"] + details + [trailer]) + "\n"


class Bank:
    """One loan master in a temp folder, plus the model book it should match."""

    def __init__(self, folder: Path):
        self.dir = folder
        self.master = folder / "LOANMST"
        self.ctl = folder / "CTLFILE"
        self.ckpt = folder / "CKPT"
        self.book = Book()

    def run(self, pgm: str, parm: str | None = None, **dds: Path) -> subprocess.CompletedProcess:
        env = {"PATH": os.environ.get("PATH", "/usr/bin:/bin"), "COB_LIBRARY_PATH": str(BIN)}
        env.update({f"DD_{k}": str(v) for k, v in dds.items()})
        return subprocess.run([str(BIN / pgm)] + ([parm] if parm else []), env=env, cwd=self.dir,
                              capture_output=True, text=True)

    def load(self, loans: list[dict], bus_date: str, mode: str = "INIT"):
        seed = self.dir / f"seed.{mode}.{bus_date}"
        seed.write_text("\n".join(seed_record(l) for l in loans) + "\n")
        p = self.run("LNLOAD", f"{mode},{bus_date}", SEEDIN=seed, LOANMST=self.master,
                     REJECTS=self.dir / f"loadrej.{bus_date}")
        if mode == "INIT":
            self.ctl.write_text("0" * 24 + "\n")
            self.ckpt.write_text("")
        model_rejects = self.book.load(seed.read_text().splitlines(), bus_date, mode)
        return p, model_rejects

    def night(self, bus_date: str, details: list[str] | None = None, text: str | None = None,
              accr_mode: str = "") -> dict:
        tin = self.dir / f"trans.{bus_date}"
        tin.write_text(text if text is not None else trans_file(bus_date, details or []))
        valid, rej = self.dir / f"valid.{bus_date}", self.dir / f"rej.{bus_date}"
        rcs = {}
        p = self.run("LNVAL", bus_date, TRANIN=tin, LOANMST=self.master, VALIDOUT=valid, REJECTS=rej)
        rcs["LNVAL"] = p.returncode
        m_rc, m_valid, m_rej = self.book.validate(tin.read_text().splitlines(), bus_date)
        assert m_rc == p.returncode, (p.stdout, m_rc)
        if p.returncode >= 8:
            return rcs | {"rejects": rej.read_text() if rej.exists() else ""}
        recs = [l for l in valid.read_text().splitlines() if l.strip()]
        recs.sort(key=lambda r: (r[1:11], int(r[31:37])))
        sorted_ = self.dir / f"sorted.{bus_date}"
        sorted_.write_text("".join(r + "\n" for r in recs))
        exc = self.dir / f"exc.{bus_date}"
        p = self.run("LNPOST", bus_date, TRANIN=sorted_, LOANMST=self.master, CTLFILE=self.ctl, EXCEPT=exc)
        rcs["LNPOST"] = p.returncode
        self.book.post(m_valid, bus_date)
        rcs.update(self.accrue(bus_date, accr_mode))
        stm = self.dir / f"stmts.{bus_date}"
        p = self.run("LNSTMT", bus_date, LOANMST=self.master, CTLFILE=self.ctl, STMTS=stm)
        rcs["LNSTMT"] = p.returncode
        self.book.statements(bus_date)
        rcs["rejects"] = rej.read_text()
        rcs["exceptions"] = exc.read_text()
        rcs["statements"] = stm.read_text()
        return rcs

    def accrue(self, bus_date: str, mode: str = "") -> dict:
        p = self.run("LNACCR", bus_date + mode, LOANMST=self.master, CTLFILE=self.ctl, CKPT=self.ckpt)
        if p.returncode == 0 and "libcob" not in p.stderr:
            self.book.accrue(bus_date)
        return {"LNACCR": p.returncode, "accr_out": p.stdout + p.stderr}

    def dump(self) -> dict[str, dict]:
        out = self.dir / "unload.csv"
        self.run("LNDUMP", LOANMST=self.master, UNLOAD=out)
        return {r["id"].strip(): {k: v.strip() for k, v in r.items()} for r in csv.DictReader(out.open())}

    def assert_matches_model(self):
        cobol = self.dump()
        assert sorted(cobol) == sorted(self.book.loans)
        for lid, l in self.book.loans.items():
            expected = loan_row(l)
            diff = {k: (cobol[lid][k], v) for k, v in expected.items() if cobol[lid][k] != v}
            assert not diff, f"{lid}: (cobol, model) {diff}"
        return cobol
