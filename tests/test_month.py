"""The whole of November 2026: run every night through the JCL runner, then
replay the same input files through the Python model and compare the two
loan books field by field, to the cent.

Set NIGHTSHIFT_LOANS to change the book size (default 12000, the size of
the published run)."""
import csv
import json
import os
import subprocess
import sys

import pytest

from harness import ROOT
from model import loan_row
from replay import replay


@pytest.fixture(scope="module")
def month():
    loans = os.environ.get("NIGHTSHIFT_LOANS", "12000")
    p = subprocess.run([sys.executable, "tools/run_month.py", "--loans", loans], cwd=ROOT,
                       capture_output=True, text=True)
    assert p.returncode == 0, p.stdout + p.stderr
    return p.stdout


def _jobs():
    return [json.loads(f.read_text()) for f in sorted((ROOT / "spool").glob("JOB*/job.json"))]


def test_every_night_finished(month):
    nights = [j for j in _jobs() if j["jobname"] == "LNNIGHT"]
    last_run = {j["symbols"]["BDATE"]: j for j in nights}
    assert len(last_run) == 30
    assert all(not j["abend"] and j["maxcc"] < 8 for j in last_run.values())
    assert [j["maxcc"] for j in nights].count(16) == 1     # the truncated file


def test_nothing_abends_since_the_load_fix(month):
    assert not [j["jobid"] for j in _jobs() if j["abend"]]


def test_cobol_and_model_agree_to_the_cent(month):
    book, stats = replay()
    rows = {r["id"].strip(): {k: v.strip() for k, v in r.items()}
            for r in csv.DictReader((ROOT / "datasets" / "CU.LOAN.UNLOAD").open())}
    assert sorted(rows) == sorted(book.loans)
    bad = [(lid, k) for lid, l in book.loans.items() for k, v in loan_row(l).items() if rows[lid][k] != v]
    assert not bad, bad[:10]
    assert stats["out_of_balance"] == 0


def test_migrated_loan_with_no_rate_was_held_back(month):
    scenario = json.loads((ROOT / "datasets" / "scenario.json").read_text())
    conv = next(j for j in _jobs() if j["jobname"] == "LNCONV")
    assert conv["maxcc"] == 4
    rejects = (ROOT / "spool" / conv["jobid"] / "STEP010.REJECTS.txt").read_text()
    assert scenario["bad_rate_loan"] in rejects and "L04" in rejects
