"""Package a month's run (job output, datasets, statements) as JSON for the
web viewer in site/.

usage: python tools/build_viewer.py [RUN_DIR]     (default: the repo itself)
"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SITE_DATA = ROOT / "site" / "data"
MAX_DATASET_LINES = 250


def read(p: Path) -> str:
    return p.read_text(errors="replace") if p.exists() else ""


def dd_entries(spool: Path, datasets: Path, job: dict) -> list[dict]:
    out = [{"dd": "JESMSGLG", "step": "JES2", "kind": "log", "text": read(spool / "JESMSGLG.txt")},
           {"dd": "JESJCL", "step": "JES2", "kind": "jcl", "text": read(spool / "JESJCL.txt")}]
    for step in job["steps"]:
        for name in step.get("outputs", []):
            dd = name.split(".")[1]
            out.append({"dd": dd, "step": step["step"], "pgm": step["pgm"], "kind": "sysout",
                        "text": read(spool / name)})
        for dsn in step.get("created", []):
            if ".STMTS." in dsn:
                continue                                  # statements have their own viewer
            lines = read(datasets / dsn).splitlines()
            text = "\n".join(lines[:MAX_DATASET_LINES])
            if len(lines) > MAX_DATASET_LINES:
                text += f"\n... {len(lines) - MAX_DATASET_LINES:,} MORE RECORDS NOT SHOWN"
            if not lines:
                text = "*** DATA SET IS EMPTY ***"
            out.append({"dd": dsn.split(".")[2] if dsn.count(".") >= 2 else dsn, "step": step["step"],
                        "pgm": step["pgm"], "kind": "dataset", "dsn": dsn, "records": len(lines), "text": text})
    return out


def night_figures(job: dict, spool: Path) -> dict:
    figs = {}
    for step in job["steps"]:
        text = read(spool / f"{step['step']}.SYSOUT.txt")
        for label, key in (("INTEREST ACCRUED", "interest"), ("LOANS WRITTEN OFF", "writeoffs"),
                           ("REJECTED", "rejected"), ("PAYMENTS", "payments"), ("CREDIT LINE DRAWS", "draws"),
                           ("EXCEPTIONS", "exceptions"), ("STATEMENTS PRINTED", "statements"), ("LOANS EXTRACTED", "extracted")):
            m = re.search(re.escape(label) + r"[ .]*([\d,]+(?:\.\d\d)?)", text)
            if m:
                figs[key] = m.group(1)
        buckets = dict(re.findall(r"^\s+(CUR|D01|D30|D60|D90) \.+\s+([\d,]+)", text, re.M))
        if buckets:
            figs["buckets"] = {k: int(v.replace(",", "")) for k, v in buckets.items()}
    return figs


def statements(datasets: Path, scenario: dict) -> dict:
    month_end = scenario["days"][-1]
    text = read(datasets / f"CU.LOAN.STMTS.D{month_end}")
    pages = re.split(r"\n(?=1HARBOURLINE)", text.strip("\n"))
    by_loan = {}
    for page in pages:
        m = re.search(r"LOAN   (CU\d{8})", page)
        if m:
            by_loan[m.group(1)] = page
    keep = []
    picks = {"late": [], "writeoff": [], "hardship": [], "credit": [], "migrated": [], "other": []}
    for lid, page in by_loan.items():
        if "WRITTEN OFF" in page:
            picks["writeoff"].append(lid)
        elif "HARDSHIP" in page:
            picks["hardship"].append(lid)
        elif re.search(r"DAYS PAST DUE\s+([1-9]\d*)", page):
            picks["late"].append(lid)
        elif lid.startswith("CU2"):
            picks["migrated"].append(lid)
        elif "LINE OF CREDIT" in page:
            picks["credit"].append(lid)
        else:
            picks["other"].append(lid)
    quotas = {"late": 120, "writeoff": 25, "hardship": 30, "credit": 80, "migrated": 40, "other": 160}
    for k, ids in picks.items():
        keep += ids[:quotas[k]]
    if scenario["bad_rate_loan"] in by_loan and scenario["bad_rate_loan"] not in keep:
        keep.append(scenario["bad_rate_loan"])
    keep.sort()
    return {"date": month_end, "total": len(by_loan), "featured": scenario["bad_rate_loan"],
            "pages": {lid: by_loan[lid] for lid in keep}}


def main():
    run = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT
    spool_root, datasets = run / "spool", run / "datasets"
    scenario = json.loads(read(datasets / "scenario.json"))
    jobs = []
    for jd in sorted(spool_root.glob("JOB*")):
        job = json.loads(read(jd / "job.json"))
        job["bdate"] = job["symbols"].get("BDATE") or job["symbols"].get("LDATE") or ""
        job["figures"] = night_figures(job, jd)
        job["dds"] = dd_entries(jd, datasets, job)
        for s in job["steps"]:
            s.pop("elapsed", None)
        jobs.append(job)
    SITE_DATA.mkdir(parents=True, exist_ok=True)
    run_doc = {"bank": "Harbourline Credit Union", "month": scenario["month"], "loans": scenario["loans"],
               "transactions": scenario["transactions"], "days": scenario["days"],
               "incident": {"loan": scenario["bad_rate_loan"], "fix": scenario["bad_rate_fix"],
                            "conversion": scenario["conversion_day"], "truncated": scenario["truncated_day"]},
               "jobs": jobs}
    (SITE_DATA / "run.json").write_text(json.dumps(run_doc, separators=(",", ":")))
    stm = statements(datasets, scenario)
    (SITE_DATA / "statements.json").write_text(json.dumps(stm, separators=(",", ":")))
    print(f"{len(jobs)} jobs, {len(stm['pages'])} of {stm['total']:,} statements -> {SITE_DATA.relative_to(ROOT)}")
    for f in SITE_DATA.iterdir():
        print(f"  {f.name:<16} {f.stat().st_size / 1024:,.0f} KB")


if __name__ == "__main__":
    main()
