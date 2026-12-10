"""An independent model of the loan batch rules, written in Python.

It reads the same input files as the COBOL programs and applies the same
business rules, written separately from the COBOL. The tests run both and
require every loan's every field to agree to the cent. Decimal arithmetic
with ROUND_HALF_UP matches COBOL's ROUNDED.
"""
from __future__ import annotations

import calendar
from dataclasses import dataclass, field
from datetime import date
from decimal import ROUND_HALF_UP, Decimal

ZERO = Decimal("0")
CENT = Decimal("0.01")
NSF_FEE = Decimal("45.00")
LATE_FEE = Decimal("25.00")
VALID_TYPES = {"PMT", "DSB", "FEE", "REV", "HON", "HOF"}


def q2(x: Decimal) -> Decimal:
    return x.quantize(CENT, rounding=ROUND_HALF_UP)


def d(s: str, scale: int) -> Decimal:
    """Unsigned display numeric with an implied decimal point."""
    return Decimal(int(s)).scaleb(-scale)


class DataException(Exception):
    """The model's equivalent of the COBOL data exception (S0C7)."""

    def __init__(self, loan_id: str):
        super().__init__(loan_id)
        self.loan_id = loan_id


@dataclass
class Loan:
    id: str
    member_id: str
    name: str
    product: str
    status: str
    open_date: str
    rate_raw: str           # six characters, exactly as stored
    due_day: int
    orig_amt: Decimal
    credit_limit: Decimal
    balance: Decimal
    installment: Decimal
    next_due: str
    past_due: Decimal = ZERO
    days_past_due: int = 0
    bucket: str = "CUR"
    accrued_int: Decimal = ZERO
    fees_due: Decimal = ZERO
    prepaid: Decimal = ZERO
    unapplied: Decimal = ZERO
    last_pmt_date: str = "00000000"
    last_pmt_amt: Decimal = ZERO
    last_accr_date: str = "00000000"
    open_bal: Decimal = ZERO
    mtd_payments: Decimal = ZERO
    mtd_interest: Decimal = ZERO
    mtd_fees: Decimal = ZERO
    mtd_draws: Decimal = ZERO

    @property
    def is_open(self) -> bool:
        return self.status in ("A", "H")

    @property
    def rate(self) -> Decimal:
        if not self.rate_raw.isdigit():
            raise DataException(self.id)
        return d(self.rate_raw, 5)


def bucket_for(dpd: int) -> str:
    if dpd == 0:
        return "CUR"
    if dpd < 30:
        return "D01"
    if dpd < 60:
        return "D30"
    if dpd < 90:
        return "D60"
    return "D90"


def next_due(bus_date: str, due_day: int) -> str:
    y, m = int(bus_date[:4]), int(bus_date[4:6]) + 1
    if m > 12:
        y, m = y + 1, 1
    last = calendar.monthrange(y, m)[1]
    return f"{y:04d}{m:02d}{min(due_day, last):02d}"


def is_month_end(bus_date: str) -> bool:
    y, m, dd = int(bus_date[:4]), int(bus_date[4:6]), int(bus_date[6:])
    return dd == calendar.monthrange(y, m)[1]


@dataclass
class Book:
    loans: dict[str, Loan] = field(default_factory=dict)

    # ---------------------------------------------------------- LNLOAD
    def load(self, lines: list[str], bus_date: str, mode: str) -> list[tuple[str, str]]:
        rejects = []
        if mode == "INIT":
            self.loans.clear()
        for raw in lines:
            r = raw.ljust(133)
            # the numeric checks LNLOAD makes: L01 amounts, L02 dates
            amounts = [r[67:78], r[78:89], r[89:100], r[100:109], r[117:126], r[126:130]]
            dates = [r[109:117], r[51:59]]
            if not all(a.isdigit() for a in amounts):
                rejects.append((r[:10], "L01"))
                continue
            if not all(x.isdigit() for x in dates):
                rejects.append((r[:10], "L02"))
                continue
            if not r[59:65].isdigit():
                rejects.append((r[:10], "L04"))
                continue
            if r[:10] in self.loans:
                rejects.append((r[:10], "L03"))
                continue
            loan = Loan(
                id=r[:10], member_id=r[10:18], name=r[18:48].rstrip(), product=r[48:51], status="A",
                open_date=r[51:59], rate_raw=r[59:65],
                due_day=int(r[65:67]) if r[65:67].isdigit() else 0,
                orig_amt=d(r[67:78], 2),
                credit_limit=d(r[78:89], 2), balance=d(r[89:100], 2), installment=d(r[100:109], 2),
                next_due=r[109:117], past_due=d(r[117:126], 2), days_past_due=int(r[126:130]),
                bucket=bucket_for(int(r[126:130])), last_accr_date=bus_date)
            loan.open_bal = loan.balance
            self.loans[loan.id] = loan
        return rejects

    # ---------------------------------------------------------- LNVAL
    def validate(self, lines: list[str], bus_date: str):
        """Returns (rc, valid detail lines, [(line, code)])."""
        recs = [l.ljust(80) for l in lines]
        if not recs or recs[0][0] != "H" or recs[0][9:17] != bus_date:
            return 16, [], []
        valid, rejects, details, hash_total, trailer = [], [], 0, ZERO, None
        for r in recs[1:]:
            if r[0] == "T":
                trailer = r
                break
            if r[0] != "D":
                return 16, [], []
            details += 1
            amt_txt, typ = r[14:23], r[11:14]
            if amt_txt.isdigit():
                hash_total += d(amt_txt, 2)
            code = None
            if typ not in VALID_TYPES:
                code = "R02"
            elif not amt_txt.isdigit():
                code = "R03"
            elif int(amt_txt) == 0 and typ not in ("HON", "HOF"):
                code = "R03"
            elif r[23:31] != bus_date:
                code = "R04"
            else:
                loan = self.loans.get(r[1:11])
                if loan is None:
                    code = "R01"
                elif loan.status in ("C", "W"):
                    code = "R05"
                elif typ == "DSB" and loan.product != "LOC":
                    code = "R06"
            if code:
                rejects.append((r.rstrip(), code))
            else:
                valid.append(r)
        if trailer is None or int(trailer[1:8]) != details or d(trailer[8:23], 2) != hash_total:
            return 16, [], []
        pct = q2(Decimal(len(rejects) * 100) / details) if details else ZERO
        rc = 8 if pct > 5 else (4 if rejects else 0)
        return rc, valid, rejects

    # ---------------------------------------------------------- LNPOST
    def post(self, valid: list[str], bus_date: str) -> list[tuple[str, str]]:
        exceptions = []
        for r in sorted(valid, key=lambda x: (x[1:11], int(x[31:37]))):
            loan = self.loans.get(r[1:11])
            typ, amt = r[11:14], d(r[14:23], 2)
            if loan is None:
                exceptions.append((r.rstrip(), "E03"))
                continue
            if typ == "PMT":
                rem = amt
                for attr in ("fees_due", "accrued_int", "balance"):
                    part = min(rem, getattr(loan, attr))
                    setattr(loan, attr, getattr(loan, attr) - part)
                    rem -= part
                if rem > 0:
                    loan.unapplied += rem
                part = min(amt, loan.past_due)
                loan.past_due -= part
                loan.prepaid += amt - part
                loan.mtd_payments += amt
                loan.last_pmt_amt, loan.last_pmt_date = amt, bus_date
                if loan.balance == 0 and loan.accrued_int == 0 and loan.fees_due == 0 and loan.product != "LOC":
                    loan.status, loan.past_due, loan.prepaid = "C", ZERO, ZERO
                    loan.days_past_due, loan.bucket = 0, "CUR"
            elif typ == "DSB":
                if loan.balance + amt > loan.credit_limit:
                    exceptions.append((r.rstrip(), "E01"))
                else:
                    loan.balance += amt
                    loan.mtd_draws += amt
            elif typ == "FEE":
                loan.fees_due += amt
                loan.mtd_fees += amt
            elif typ == "REV":
                if amt > loan.mtd_payments:
                    exceptions.append((r.rstrip(), "E02"))
                else:
                    loan.balance += amt
                    loan.mtd_payments -= amt
                    part = min(amt, loan.prepaid)
                    loan.prepaid -= part
                    loan.past_due += amt - part
                    loan.fees_due += NSF_FEE
                    loan.mtd_fees += NSF_FEE
            elif typ == "HON":
                if loan.status == "A":
                    loan.status = "H"
            elif typ == "HOF":
                if loan.status == "H":
                    loan.status = "A"
        return exceptions

    # ---------------------------------------------------------- LNACCR
    def accrue(self, bus_date: str, after_key: str | None = None):
        for key in sorted(self.loans):
            if after_key is not None and key <= after_key:
                continue
            loan = self.loans[key]
            if not (loan.is_open and loan.last_accr_date < bus_date):
                continue
            hardship = loan.status == "H"
            # 1 age
            if loan.past_due > 0:
                if not hardship:
                    loan.days_past_due += 1
                    if loan.days_past_due % 30 == 15:
                        loan.fees_due += LATE_FEE
                        loan.mtd_fees += LATE_FEE
            else:
                loan.days_past_due = 0
            # 2 interest (a non-numeric rate is a data exception here)
            if not hardship:
                daily = q2(loan.balance * loan.rate / 365)
                loan.accrued_int += daily
                loan.mtd_interest += daily
            # 3 due date
            if loan.next_due == bus_date:
                if not hardship:
                    owed = loan.balance + loan.accrued_int + loan.fees_due - loan.past_due
                    if loan.product == "LOC":
                        due = max(q2(loan.balance * Decimal("0.03")), Decimal(25))
                    else:
                        due = loan.installment
                    due = max(min(due, owed), ZERO)
                    credit = min(due, loan.prepaid)
                    loan.prepaid -= credit
                    loan.past_due += due - credit
                loan.next_due = next_due(bus_date, loan.due_day)
            # 4 bucket and write-off
            loan.bucket = bucket_for(loan.days_past_due)
            if loan.days_past_due >= 120:
                loan.status = "W"
            loan.last_accr_date = bus_date

    # ---------------------------------------------------------- LNSTMT
    def statements(self, bus_date: str) -> tuple[int, int]:
        if not is_month_end(bus_date):
            return 0, 0
        printed = out_of_balance = 0
        for key in sorted(self.loans):
            loan = self.loans[key]
            if loan.is_open or any((loan.mtd_payments, loan.mtd_interest, loan.mtd_fees, loan.mtd_draws)):
                closing = loan.balance + loan.accrued_int + loan.fees_due - loan.unapplied
                expected = loan.open_bal + loan.mtd_draws + loan.mtd_interest + loan.mtd_fees - loan.mtd_payments
                printed += 1
                out_of_balance += closing != expected
                loan.open_bal = closing
                loan.mtd_payments = loan.mtd_interest = loan.mtd_fees = loan.mtd_draws = ZERO
        return printed, out_of_balance

    # ---------------------------------------------------------- LNXTRT
    def extract_ids(self) -> list[str]:
        return [k for k in sorted(self.loans)
                if self.loans[k].status in ("H", "W")
                or (self.loans[k].status == "A" and self.loans[k].bucket != "CUR")]


def money(x: Decimal) -> str:
    return f"{x:.2f}"


def loan_row(loan: Loan) -> dict:
    """The same fields, in the same text form, as LNDUMP's CSV."""
    return {
        "id": loan.id, "member_id": loan.member_id, "name": loan.name, "product": loan.product,
        "status": loan.status, "open_date": loan.open_date, "rate": loan.rate_raw,
        "due_day": f"{loan.due_day:02d}", "orig_amt": money(loan.orig_amt),
        "credit_limit": money(loan.credit_limit), "balance": money(loan.balance),
        "accrued_int": money(loan.accrued_int), "fees_due": money(loan.fees_due),
        "installment": money(loan.installment), "past_due": money(loan.past_due),
        "prepaid": money(loan.prepaid), "unapplied": money(loan.unapplied), "next_due": loan.next_due,
        "days_past_due": f"{loan.days_past_due:04d}", "bucket": loan.bucket,
        "last_pmt_date": loan.last_pmt_date, "last_pmt_amt": money(loan.last_pmt_amt),
        "last_accr_date": loan.last_accr_date, "open_bal": money(loan.open_bal),
        "mtd_payments": money(loan.mtd_payments), "mtd_interest": money(loan.mtd_interest),
        "mtd_fees": money(loan.mtd_fees), "mtd_draws": money(loan.mtd_draws),
    }
