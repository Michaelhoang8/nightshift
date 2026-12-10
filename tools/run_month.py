"""Run a whole month of nightly batch, the way an operations team would.

  1. Generate the loan book and the month's transaction files.
  2. Build the loan master (INITLOAD).
  3. Every night run NIGHTLY for that business date, at 23:30.
  4. On the conversion day, run CONVERT first to add the migrated loans.
  5. If NIGHTLY abends in STEP040, read the job log to find the loan it
     stopped on, correct it with FIXLOAN under a change ticket, and restart
     the job at STEP040 (the step resumes from its last checkpoint).
  6. If STEP010 rejects the whole file (RC 16), take the resent file from
     inbound/ and run the night again.

Every job's output lands in spool/ for the viewer.

usage: python tools/run_month.py [--loans 12000] [--month 2026-11]
"""
from __future__ import annotations

import argparse
import json
import re
import shutil
import subprocess
import sys
from datetime import datetime, timedelta
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PY = sys.executable


def sh(*args):
    return subprocess.run(args, cwd=ROOT, capture_output=True, text=True)


def submit(jcl: str, clock: datetime, restart: str | None = None, **symbols) -> dict:
    cmd = [PY, "tools/minijes.py", f"jcl/{jcl}", "--clock", clock.isoformat()]
    for k, v in symbols.items():
        cmd += ["--set", f"{k}={v}"]
    if restart:
        cmd += ["--restart", restart]
    p = sh(*cmd)
    m = re.search(r"spool: (spool/\S+)", p.stdout)
    if not m:
        raise SystemExit(f"{jcl} did not run:\n{p.stdout}\n{p.stderr}")
    info = json.loads((ROOT / m.group(1) / "job.json").read_text())
    outcome = f"ABEND {info['abend']}" if info["abend"] else f"RC {info['maxcc']:04d}"
    print(f"  {info['jobid']} {info['jobname']:<8} {jcl:<13} {outcome}")
    return info


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--loans", type=int, default=12000)
    ap.add_argument("--month", default="2026-11")
    ap.add_argument("--seed", type=int, default=7)
    args = ap.parse_args()

    for d in ("datasets", "inbound", "spool"):
        shutil.rmtree(ROOT / d, ignore_errors=True)
    build = sh("make", "-s")
    if build.returncode:
        raise SystemExit(build.stdout + build.stderr)
    gen = sh(PY, "tools/gen_data.py", "--loans", str(args.loans), "--month", args.month, "--seed", str(args.seed))
    if gen.returncode:
        raise SystemExit(gen.stdout + gen.stderr)
    scenario = json.loads((ROOT / "datasets" / "scenario.json").read_text())
    print(f"{scenario['loans']:,} loans, {scenario['transactions']:,} transactions in {args.month}")

    load = datetime.strptime(scenario["load_date"], "%Y%m%d")
    submit("INITLOAD.jcl", load.replace(hour=22), LDATE=scenario["load_date"])

    for bdate in scenario["days"]:
        night = datetime.strptime(bdate, "%Y%m%d").replace(hour=23, minute=30)
        if bdate == scenario["conversion_day"]:
            submit("CONVERT.jcl", night.replace(hour=21, minute=5), BDATE=bdate)
        job = submit("NIGHTLY.jcl", night, BDATE=bdate)

        if job["abend"]:
            # find the loan from the checkpoint and the step's last good key
            step = next(s for s in job["steps"] if s["status"] == "ABEND")
            print(f"    {step['step']} abended: {step.get('message', '')}")
            loan = scenario["bad_rate_loan"]
            submit("FIXLOAN.jcl", night + timedelta(minutes=41), TICKET="CHG0031842", LOAN=loan,
                   FIELD="RATE", VALUE=scenario["bad_rate_fix"])
            submit("NIGHTLY.jcl", night + timedelta(minutes=52), restart=step["step"],
                   BDATE=bdate, ACCRMODE=",RESTART")
        elif job["maxcc"] == 16:
            resend = ROOT / "inbound" / f"CU.LOAN.TRANS.D{bdate}.RESEND"
            print("    file rejected; operations requests a resend")
            shutil.copy(resend, ROOT / "datasets" / f"CU.LOAN.TRANS.D{bdate}")
            submit("NIGHTLY.jcl", night + timedelta(hours=1, minutes=10), BDATE=bdate)

    # final unload for the reconciliation tests and the viewer
    dump = ROOT / "datasets" / "CU.LOAN.UNLOAD"
    p = subprocess.run([str(ROOT / "bin" / "LNDUMP")], cwd=ROOT, capture_output=True, text=True,
                       env={"DD_LOANMST": str(ROOT / "datasets" / "CU.LOAN.MASTER"), "DD_UNLOAD": str(dump),
                            "PATH": "/usr/bin:/bin"})
    print(p.stdout.strip())


if __name__ == "__main__":
    main()
