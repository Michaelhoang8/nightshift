"""Scenario tests: small loan books with one behaviour each, run through the
real COBOL programs and checked two ways, against the expected outcome and
field-for-field against the independent Python model."""
from decimal import Decimal

import pytest

from harness import Bank, loan, tran, trans_file

D1, D2, D3 = "20261102", "20261103", "20261104"


@pytest.fixture
def bank(tmp_path):
    return Bank(tmp_path)


def test_payment_pays_fees_then_interest_then_principal(bank):
    bank.load([loan("CU10000001", balance="10000.00", rate="0.12000", due_day=20, next_due="20261120")],
              "20261101")
    bank.night(D1, [tran("CU10000001", "FEE", "15.00", D1, 1)])
    before = bank.dump()["CU10000001"]
    accrued = Decimal(before["accrued_int"])
    assert before["fees_due"] == "15.00" and accrued > 0
    bank.night(D2, [tran("CU10000001", "PMT", "100.00", D2, 1)])
    after = bank.assert_matches_model()["CU10000001"]
    assert after["fees_due"] == "0.00"
    # principal took what was left after the fee and the interest owed
    assert Decimal(after["balance"]) == Decimal("10000.00") - (Decimal("100.00") - Decimal("15.00") - accrued)


def test_returned_payment_puts_the_money_back_and_charges_nsf(bank):
    bank.load([loan("CU10000002", balance="4000.00", installment="200.00", due_day=2, next_due="20261102")],
              "20261101")
    bank.night(D1, [tran("CU10000002", "PMT", "200.00", D1, 1)])
    r = bank.night(D2, [tran("CU10000002", "REV", "200.00", D2, 1)])
    row = bank.assert_matches_model()["CU10000002"]
    assert row["fees_due"] == "45.00"
    assert Decimal(row["past_due"]) == Decimal("200.00")
    assert r["LNPOST"] == 0


def test_reversal_bigger_than_this_months_payments_is_an_exception(bank):
    bank.load([loan("CU10000003")], "20261101")
    r = bank.night(D1, [tran("CU10000003", "REV", "600.00", D1, 1)])
    assert "E02" in r["exceptions"] and r["LNPOST"] == 4
    bank.assert_matches_model()


def test_credit_line_draw_over_the_limit_is_refused(bank):
    bank.load([loan("CU10000004", product="LOC", balance="4000.00", limit="5000.00", installment="0.00")],
              "20261101")
    r = bank.night(D1, [tran("CU10000004", "DSB", "900.00", D1, 1), tran("CU10000004", "DSB", "200.00", D1, 2)])
    row = bank.assert_matches_model()["CU10000004"]
    assert "E01" in r["exceptions"]
    assert row["balance"] == "4900.00"


def test_hardship_stops_interest_and_ageing(bank):
    bank.load([loan("CU10000005", past_due="250.00", dpd=10)], "20261101")
    bank.night(D1, [tran("CU10000005", "HON", 0, D1, 1, amount_text="000000000")])
    for day in (D2, D3):
        bank.night(day, [])
    row = bank.assert_matches_model()["CU10000005"]
    assert row["status"] == "H" and row["accrued_int"] == "0.00" and int(row["days_past_due"]) == 10


def test_late_fee_on_the_fifteenth_day_past_due(bank):
    bank.load([loan("CU10000006", past_due="250.00", dpd=13)], "20261101")
    bank.night(D1, [])
    assert bank.dump()["CU10000006"]["fees_due"] == "0.00"
    bank.night(D2, [])
    row = bank.assert_matches_model()["CU10000006"]
    assert int(row["days_past_due"]) == 15 and row["fees_due"] == "25.00"


def test_written_off_at_120_days(bank):
    bank.load([loan("CU10000007", past_due="1000.00", dpd=119)], "20261101")
    bank.night(D1, [])
    row = bank.assert_matches_model()["CU10000007"]
    assert row["status"] == "W" and row["bucket"] == "D90"


def test_instalment_falls_due_and_prepaid_money_covers_it(bank):
    bank.load([loan("CU10000008", installment="300.00", due_day=3, next_due="20261103")], "20261101")
    bank.night(D1, [tran("CU10000008", "PMT", "300.00", D1, 1)])  # paid early
    bank.night(D2, [])
    row = bank.assert_matches_model()["CU10000008"]
    assert row["past_due"] == "0.00" and row["next_due"] == "20261203"


def test_payoff_closes_the_loan_and_later_payments_are_rejected(bank):
    bank.load([loan("CU10000009", balance="500.00"), loan("CU10000019")], "20261101")
    bank.night(D1, [tran("CU10000009", "PMT", "520.00", D1, 1)])
    assert bank.dump()["CU10000009"]["status"] == "C"
    others = [tran("CU10000019", "PMT", "5.00", D2, n) for n in range(2, 30)]
    r = bank.night(D2, [tran("CU10000009", "PMT", "250.00", D2, 1)] + others)
    assert "R05" in r["rejects"] and r["LNVAL"] == 4      # under 5% rejected: post the rest
    bank.assert_matches_model()


def test_validation_reject_codes(bank):
    bank.load([loan("CU10000010"), loan("CU10000011", product="AUT")], "20261101")
    details = [
        tran("CU10000010", "PMT", "50.00", D1, 1),
        tran("CU10000010", "XFR", "50.00", D1, 2),                      # R02 unknown type
        tran("CU10000010", "PMT", 0, D1, 3, amount_text="0001A2B00"),   # R03 amount not numeric
        tran("CU10000010", "PMT", "50.00", D1, 4, eff="20261101"),      # R04 wrong day
        tran("CU19999999", "PMT", "50.00", D1, 5),                      # R01 no such loan
        tran("CU10000011", "DSB", "50.00", D1, 6),                      # R06 draw on a car loan
    ] + [tran("CU10000010", "PMT", "1.00", D1, 10 + i) for i in range(40)]
    r = bank.night(D1, details)
    for code in ("R01", "R02", "R03", "R04", "R06"):
        assert code in r["rejects"], code
    assert r["LNVAL"] == 8            # over 5% rejected: stop before posting
    assert "LNPOST" not in r


def test_truncated_file_is_refused_whole(bank):
    bank.load([loan("CU10000012")], "20261101")
    details = [tran("CU10000012", "PMT", "10.00", D1, i) for i in range(1, 6)]
    text = trans_file(D1, details[:3], count=5)
    r = bank.night(D1, text=text)
    assert r["LNVAL"] == 16
    assert bank.dump()["CU10000012"]["mtd_payments"] == "0.00"


def test_month_end_statements_balance(bank):
    loans = [loan(f"CU1000002{i}", balance=f"{1000 * (i + 1)}.00", due_day=10 + i, next_due=f"202611{10 + i}")
             for i in range(5)]
    loans.append(loan("CU10000030", product="LOC", balance="2000.00", limit="9000.00", installment="0.00"))
    bank.load(loans, "20261127")
    bank.night("20261128", [tran("CU10000030", "DSB", "300.00", "20261128", 1)])
    bank.night("20261129", [tran("CU10000021", "PMT", "75.00", "20261129", 1)])
    r = bank.night("20261130", [tran("CU10000030", "PMT", "100.00", "20261130", 1)])
    assert r["LNSTMT"] == 0
    assert r["statements"].count("LOAN STATEMENT") == 6
    rows = bank.assert_matches_model()
    # the new month starts from the closing balance, with fresh counters
    assert all(v["mtd_payments"] == "0.00" for v in rows.values())


def test_each_step_refuses_to_run_twice_for_the_same_night(bank):
    bank.load([loan("CU10000040")], "20261101")
    bank.night(D1, [])
    again = bank.accrue(D1)
    assert again["LNACCR"] == 12
    bank.assert_matches_model()


def test_restart_resumes_after_the_last_checkpoint_without_double_counting(bank):
    """The 19 Nov incident in miniature: a blank rate stops accrual part way
    through; after the fix the restart finishes the rest exactly once."""
    loans = [loan(f"CU1{n:07d}", balance=f"{1000 + n}.00", due_day=1 + n % 28,
                  next_due=f"202611{1 + n % 28:02d}" if 1 + n % 28 > 2 else f"202612{1 + n % 28:02d}")
             for n in range(1, 4501)]
    bank.load(loans, "20261101")
    bad = "CU10004400"
    bank.run("BLANKRT", bad, LOANMST=bank.master)
    first = bank.run("LNACCR", D1, LOANMST=bank.master, CTLFILE=bank.ctl, CKPT=bank.ckpt)
    assert "not numeric" in first.stderr               # the S0C7
    fix = bank.run("LNFIX", SYSIN=_card(bank, f"KEY={bad} FIELD=RATE VALUE=0.09000"), LOANMST=bank.master)
    assert fix.returncode == 0
    restart = bank.run("LNACCR", D1 + ",RESTART", LOANMST=bank.master, CTLFILE=bank.ctl, CKPT=bank.ckpt)
    assert restart.returncode == 0 and "RESTARTING AFTER LOAN CU10004000" in restart.stdout
    bank.book.accrue(D1)            # the model accrues every loan once, no failure
    bank.assert_matches_model()


def test_load_refuses_a_loan_whose_rate_is_not_a_number(bank):
    """Regression for the incident: the migrated loan never reaches the master."""
    p, model_rejects = bank.load([loan("CU20000001"), loan("CU20000017", rate_raw="      ")], "20261118")
    assert p.returncode == 4
    assert ("CU20000017", "L04") in model_rejects
    assert "L04" in (bank.dir / "loadrej.20261118").read_text()
    assert list(bank.dump()) == ["CU20000001"]


def _card(bank, text):
    f = bank.dir / "sysin"
    f.write_text(text + "\n")
    return f
