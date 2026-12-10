"""minijes: run z/OS-style JCL against GnuCOBOL programs on Linux or Windows.

It implements the subset of JCL this project's job decks use:

  JOB    with RESTART=stepname
  EXEC   PGM=name, PARM='...', COND=(code,op) or COND=((code,op,step),...),
         COND=EVEN / COND=ONLY
  DD     DSN=name, DSN=name(+1) / name(0) generation data groups, DSN=&&temp,
         DISP=(status,normal,abnormal), SYSOUT=*, DUMMY, DD * instream data,
         STEPLIB (where called subprograms are loaded from)
  SET    symbolic parameters (&NAME), overridable with --set NAME=value

Built-in programs: IEFBR14 (does nothing; used for its DD dispositions) and
SORT (a DFSORT subset: SORT FIELDS=(start,length,CH|ZD,A|D,...) and
SORT FIELDS=COPY).

Every COBOL step runs bin/<PGM> with each DD exported as DD_<ddname>, which
is how GnuCOBOL resolves ASSIGN names. A GnuCOBOL runtime error ends the step
with an abend (S0C7 for bad numeric data, U4038 for anything else), the same
way Language Environment reports a COBOL failure on the mainframe. Later steps
are then flushed unless they say COND=EVEN or COND=ONLY.

Output goes to spool/JOBnnnnn/: the job log, the JCL, each step's SYSOUT and
a job.json summary that the web viewer reads.

usage: python tools/minijes.py jcl/NIGHTLY.jcl --set BDATE=20261101 \
           [--restart STEP040] [--clock 2026-11-01T23:30:00]
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import time
from dataclasses import dataclass, field
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BIN = ROOT / "bin"
DATASETS = ROOT / "datasets"
SPOOL = ROOT / "spool"
LOADLIB = "CU.LOADLIB"          # DSN that means "the compiled programs"


# ------------------------------------------------------------------ parsing
@dataclass
class DD:
    name: str
    params: dict
    instream: list[str] | None = None


@dataclass
class Step:
    name: str
    pgm: str
    params: dict
    dds: list[DD] = field(default_factory=list)


@dataclass
class Job:
    name: str
    params: dict
    steps: list[Step]
    symbols: dict


def split_operands(text: str) -> list[str]:
    """Split JCL operands on commas that are not inside quotes or brackets."""
    out, depth, quote, cur = [], 0, False, ""
    for ch in text:
        if ch == "'" :
            quote = not quote
        elif not quote and ch == "(":
            depth += 1
        elif not quote and ch == ")":
            depth -= 1
        if ch == "," and depth == 0 and not quote:
            out.append(cur)
            cur = ""
        else:
            cur += ch
    if cur:
        out.append(cur)
    return out


def keyword_params(operands: str) -> dict:
    params = {}
    for op in split_operands(operands):
        if "=" in op:
            k, v = op.split("=", 1)
            params[k.strip().upper()] = v.strip()
        elif op.strip():
            params.setdefault("_POSITIONAL", []).append(op.strip())
    return params


def strip_quotes(v: str) -> str:
    if len(v) >= 2 and v[0] == "'" and v[-1] == "'":
        return v[1:-1].replace("''", "'")
    return v


def substitute(text: str, symbols: dict) -> str:
    # &&NAME is a temporary dataset, not a symbol
    def rep(m):
        if m.group(0).startswith("&&"):
            return m.group(0)
        name = m.group(2)
        if name not in symbols:
            raise SystemExit(f"JCL error: symbolic parameter &{name} has no value")
        return symbols[name]
    return re.sub(r"(&&?)([A-Z@#$][A-Z0-9@#$]*)\.?", rep, text)


def parse_jcl(path: Path, overrides: dict) -> Job:
    raw = path.read_text().splitlines()
    statements, instream_for, i = [], None, 0
    while i < len(raw):
        line = raw[i][:72]
        if instream_for is not None:
            if line.startswith("/*") or (line.startswith("//") and not line.startswith("//*")):
                instream_for = None
                if line.startswith("/*"):
                    i += 1
                continue
            statements[-1]["instream"].append(raw[i].rstrip("\n"))
            i += 1
            continue
        if line.startswith("//*") or not line.strip() or line.strip() == "//":
            i += 1
            continue
        if not line.startswith("//"):
            raise SystemExit(f"JCL error line {i + 1}: {line!r}")
        text = line[2:].rstrip()
        # continuation: operand field ends with a comma
        while text.endswith(",") and i + 1 < len(raw) and raw[i + 1].startswith("//") \
                and not raw[i + 1].startswith("//*"):
            i += 1
            text += raw[i][2:72].strip()
        m = re.match(r"^(\S*)\s+(\S+)\s*(.*)$", text)
        if not m:
            raise SystemExit(f"JCL error line {i + 1}: {line!r}")
        name, op, operands = m.group(1), m.group(2), m.group(3)
        # comments after the operands start after the first blank outside quotes
        operands = cut_comment(operands)
        stmt = {"name": name, "op": op, "operands": operands, "instream": []}
        statements.append(stmt)
        if op == "DD" and (operands.startswith("*") or operands.startswith("DATA")):
            instream_for = stmt
        i += 1

    symbols = {}
    for s in statements:
        if s["op"] == "SET":
            for k, v in keyword_params(s["operands"]).items():
                if k != "_POSITIONAL":
                    symbols[k] = strip_quotes(v)
    symbols.update(overrides)

    job, steps, current = None, [], None
    for s in statements:
        operands = substitute(s["operands"], symbols)
        if s["op"] == "JOB":
            job = Job(s["name"], keyword_params(operands), steps, symbols)
        elif s["op"] == "EXEC":
            params = keyword_params(operands)
            current = Step(s["name"], params.get("PGM", "").upper(), params)
            steps.append(current)
        elif s["op"] == "DD":
            if current is None:
                raise SystemExit("JCL error: DD before the first EXEC")
            params = keyword_params(operands)
            instream = [substitute(x, symbols) for x in s["instream"]] \
                if (operands.startswith("*") or operands.startswith("DATA")) else None
            current.dds.append(DD(s["name"].upper(), params, instream))
    if job is None:
        raise SystemExit("JCL error: no JOB statement")
    return job


def cut_comment(operands: str) -> str:
    quote, depth = False, 0
    for k, ch in enumerate(operands):
        if ch == "'":
            quote = not quote
        elif ch == "(" and not quote:
            depth += 1
        elif ch == ")" and not quote:
            depth -= 1
        elif ch == " " and not quote and depth == 0:
            return operands[:k]
    return operands


# ------------------------------------------------------------------ catalog
class Catalog:
    """Datasets are files under datasets/; generations are NAME.GnnnnV00."""

    def __init__(self, root: Path):
        self.root = root
        root.mkdir(parents=True, exist_ok=True)

    def path(self, dsn: str) -> Path:
        return self.root / dsn

    def generations(self, base: str) -> list[str]:
        pat = re.compile(re.escape(base) + r"\.G(\d{4})V00$")
        return sorted(p.name for p in self.root.iterdir() if pat.match(p.name))

    def resolve(self, dsn: str) -> tuple[str, bool]:
        """Return (actual name, is_new_generation)."""
        m = re.match(r"^(.+)\(([+-]?\d+)\)$", dsn)
        if not m:
            return dsn, False
        base, rel = m.group(1), int(m.group(2))
        gens = self.generations(base)
        if rel > 0:
            last = int(gens[-1][-7:-3]) if gens else 0
            return f"{base}.G{last + rel:04d}V00", True
        idx = len(gens) - 1 + rel
        if idx < 0:
            raise FileNotFoundError(f"{dsn}: no such generation")
        return gens[idx], False


# ------------------------------------------------------------------ COND
def cond_bypass(cond: str | None, step_rcs: dict, any_abend: bool) -> bool:
    """True if the step should be bypassed (JCL semantics: the test TRUE means skip)."""
    if cond is None:
        return any_abend
    c = cond.strip("()").upper()
    if c == "EVEN":
        return False
    if c == "ONLY":
        return not any_abend
    if any_abend:
        return True
    tests = re.findall(r"\((\d+),(GT|GE|EQ|LT|LE|NE)(?:,(\w+))?\)", cond.upper())
    if not tests:
        m = re.match(r"^\(?(\d+),(GT|GE|EQ|LT|LE|NE)\)?$", cond.upper())
        tests = [(m.group(1), m.group(2), "")] if m else []
    ops = {"GT": lambda a, b: a > b, "GE": lambda a, b: a >= b, "EQ": lambda a, b: a == b,
           "LT": lambda a, b: a < b, "LE": lambda a, b: a <= b, "NE": lambda a, b: a != b}
    for code, op, stepname in tests:
        rcs = [step_rcs[stepname]] if stepname else list(step_rcs.values())
        if any(ops[op](int(code), rc) for rc in rcs if rc is not None):
            return True
    return False


# ------------------------------------------------------------------ runner
class Runner:
    def __init__(self, job: Job, jcl_path: Path, restart: str | None, clock: dt.datetime | None):
        self.job, self.jcl_path = job, jcl_path
        self.catalog = Catalog(DATASETS)
        SPOOL.mkdir(exist_ok=True)
        counter = SPOOL / ".jobnum"
        n = int(counter.read_text()) + 1 if counter.exists() else 1
        counter.write_text(str(n))
        self.jobid = f"JOB{n:05d}"
        self.spool = SPOOL / self.jobid
        self.spool.mkdir()
        self.temp = self.spool / "temp"
        self.temp.mkdir()
        self.clock0 = clock or dt.datetime.now()
        self.t0 = time.monotonic()
        self.fixed_clock = clock is not None
        self.sim = 0.0
        self.log: list[str] = []
        self.restart = restart or job.params.get("RESTART")
        self.passed: dict[str, Path] = {}

    def now(self) -> dt.datetime:
        if self.fixed_clock:
            # replaying a past night: time moves with the work each step did,
            # so the same inputs always give the same log
            return self.clock0 + dt.timedelta(seconds=int(self.sim))
        return self.clock0 + dt.timedelta(seconds=time.monotonic() - self.t0)

    def msg(self, text: str):
        self.log.append(f"{self.now():%H.%M.%S} {self.jobid}  {text}")

    def run(self) -> int:
        job = self.job
        self.msg(f"---- {self.clock0:%A, %d %b %Y} ----".upper())
        self.msg(f"$HASP373 {job.name:<8} STARTED - CLASS {job.params.get('CLASS', 'A')}")
        if self.restart:
            self.msg(f"IEF000I {job.name} RESTARTED AT STEP {self.restart}")
        step_rcs: dict[str, int | None] = {}
        summary, any_abend, maxcc, abend_code = [], False, 0, None
        started = self.restart is None
        for step in job.steps:
            if not started:
                if step.name == self.restart:
                    started = True
                else:
                    summary.append({"step": step.name, "pgm": step.pgm, "status": "SKIPPED (RESTART)"})
                    continue
            cond = step.params.get("COND")
            if cond_bypass(cond, step_rcs, any_abend):
                self.msg(f"IEF272I {job.name} {step.name} - STEP WAS NOT EXECUTED.")
                step_rcs[step.name] = None
                summary.append({"step": step.name, "pgm": step.pgm, "status": "FLUSHED"})
                continue
            result = self.run_step(step)
            summary.append(result)
            if result["status"] == "ABEND":
                any_abend = True
                abend_code = result["abend"]
                step_rcs[step.name] = None
            else:
                step_rcs[step.name] = result["rc"]
                maxcc = max(maxcc, result["rc"])
        ended = self.now()
        if any_abend:
            self.msg(f"$HASP395 {job.name:<8} ENDED - ABEND={abend_code}")
        else:
            self.msg(f"$HASP395 {job.name:<8} ENDED - RC={maxcc:04d}")
        (self.spool / "JESMSGLG.txt").write_text("\n".join(self.log) + "\n")
        shutil.copy(self.jcl_path, self.spool / "JESJCL.txt")
        info = {"jobid": self.jobid, "jobname": job.name, "jcl": self.jcl_path.name,
                "symbols": {k: v for k, v in job.symbols.items()}, "restart": self.restart,
                "submitted": f"{self.clock0:%Y-%m-%dT%H:%M:%S}", "ended": f"{ended:%Y-%m-%dT%H:%M:%S}",
                "maxcc": None if any_abend else maxcc, "abend": abend_code, "steps": summary}
        (self.spool / "job.json").write_text(json.dumps(info, indent=2) + "\n")
        shutil.rmtree(self.temp, ignore_errors=True)
        return 99 if any_abend else maxcc

    # ---------------------------------------------------------- one step
    def run_step(self, step: Step) -> dict:
        t_start = time.monotonic()
        env = {k: v for k, v in os.environ.items() if not k.startswith("DD_")}
        env.setdefault("COB_LIBRARY_PATH", "")
        sysout_dds, new_datasets, outputs = {}, [], []
        dd_files: dict[str, Path] = {}
        try:
            for dd in step.dds:
                p = self.allocate(step, dd, sysout_dds, new_datasets)
                if dd.name == "STEPLIB":
                    env["COB_LIBRARY_PATH"] = str(p)
                    continue
                if p is not None:
                    dd_files[dd.name] = p
                    env[f"DD_{dd.name}"] = str(p)
        except FileNotFoundError as e:
            self.msg(f"IEF212I {self.job.name} {step.name} - DATA SET NOT FOUND: {e}")
            self.msg(f"IEF272I {self.job.name} {step.name} - STEP WAS NOT EXECUTED.")
            return {"step": step.name, "pgm": step.pgm, "status": "JCL ERROR", "rc": 12, "error": str(e)}

        parm = strip_quotes(step.params.get("PARM", ""))
        abend = None
        if step.pgm == "IEFBR14":
            for _, _, path in new_datasets:      # allocating is all it does
                path.touch()
            rc, out, err = 0, "", ""
        elif step.pgm == "SORT":
            rc, out, err = run_sort(dd_files)
        else:
            exe = BIN / step.pgm
            if not exe.exists() and not exe.with_suffix(".exe").exists():
                self.msg(f"CSV003I REQUESTED MODULE {step.pgm} NOT FOUND")
                abend = "S806"
                rc, out, err = None, "", f"module {step.pgm} not found"
            else:
                proc = subprocess.run([str(exe)] + ([parm] if parm else []), env=env,
                                      capture_output=True, text=True, cwd=self.temp)
                rc, out, err = proc.returncode, proc.stdout, proc.stderr
                if "libcob:" in err:
                    abend = "S0C7" if "not numeric" in err else "U4038"
                    rc = None
        elapsed = time.monotonic() - t_start
        # a mainframe step costs start-up time plus time per byte it reads
        read = sum(f.stat().st_size for n, f in dd_files.items() if f.is_file() and n not in sysout_dds)
        self.sim += 2 + read / 30_000

        sysout = out
        if err.strip():
            sysout += ("\n" if sysout and not sysout.endswith("\n") else "") + "*** RUNTIME MESSAGES ***\n" + err
        (self.spool / f"{step.name}.SYSOUT.txt").write_text(sysout)
        outputs.append(f"{step.name}.SYSOUT.txt")
        for ddname, p in sysout_dds.items():
            target = self.spool / f"{step.name}.{ddname}.txt"
            shutil.copy(p, target) if p.exists() else target.write_text("")
            outputs.append(target.name)

        # dispositions
        created = []
        for ds in new_datasets:
            disp_ok, disp_bad, path = ds
            keep = disp_ok if abend is None else disp_bad
            if keep == "DELETE" and path.exists():
                path.unlink()
            elif keep == "CATLG" and path.parent == DATASETS:
                created.append(path.name)

        if abend:
            code = abend[1:] if abend.startswith("S") else abend
            self.msg(f"IEA995I SYMPTOM DUMP OUTPUT  {step.name}")
            self.msg(f"  {'SYSTEM' if abend.startswith('S') else 'USER'} COMPLETION CODE={code}")
            for line in err.strip().splitlines()[:3]:
                self.msg(f"  {line.strip()}")
            self.msg(f"IEF450I {self.job.name} {step.name} - ABEND={abend}")
            status = {"status": "ABEND", "abend": abend, "message": err.strip().splitlines()[0] if err.strip() else ""}
        else:
            self.msg(f"IEF142I {self.job.name} {step.name} - STEP WAS EXECUTED - COND CODE {rc:04d}")
            status = {"status": "OK", "rc": rc}
        return {"step": step.name, "pgm": step.pgm, "parm": parm, "elapsed": round(elapsed, 2),
                "outputs": outputs, "created": created, **status}

    def allocate(self, step: Step, dd: DD, sysout_dds: dict, new_datasets: list) -> Path | None:
        p = dd.params
        if dd.instream is not None:
            path = self.temp / f"{step.name}.{dd.name}.instream"
            path.write_text("\n".join(dd.instream) + "\n")
            return path
        if "SYSOUT" in p:
            path = self.temp / f"{step.name}.{dd.name}.sysout"
            path.write_text("")
            sysout_dds[dd.name] = path
            return path
        if "_POSITIONAL" in p and "DUMMY" in p["_POSITIONAL"]:
            return Path(os.devnull)
        dsn = p.get("DSN") or p.get("DSNAME")
        if not dsn:
            raise FileNotFoundError(f"DD {dd.name} has no DSN")
        disp = p.get("DISP", "OLD").strip("()").split(",")
        status = (disp[0] or "NEW").upper()
        normal = (disp[1] if len(disp) > 1 and disp[1] else ("PASS" if dsn.startswith("&&") else "KEEP")).upper()
        abnormal = (disp[2] if len(disp) > 2 and disp[2] else ("DELETE" if status == "NEW" else "KEEP")).upper()
        if dsn == LOADLIB:
            return BIN
        if dsn.startswith("&&"):
            name = dsn[2:]
            if status == "NEW":
                path = self.temp / f"TEMP.{name}"
                self.passed[name] = path
            else:
                if name not in self.passed:
                    raise FileNotFoundError(dsn)
                path = self.passed[name]
            return path
        actual, _ = self.catalog.resolve(dsn)
        path = self.catalog.path(actual)
        if status == "NEW":
            if path.exists():
                raise FileNotFoundError(f"{actual} ALREADY EXISTS (DISP=NEW)")
            new_datasets.append((normal, abnormal, path))
        elif status == "MOD":
            if not path.exists():
                path.write_text("")
        else:
            if not path.exists():
                raise FileNotFoundError(actual)
            if normal == "DELETE":
                new_datasets.append(("DELETE", abnormal, path))
        return path


# ------------------------------------------------------------------ DFSORT subset
def run_sort(dds: dict) -> tuple[int, str, str]:
    if "SYSIN" not in dds or "SORTIN" not in dds or "SORTOUT" not in dds:
        return 16, "ICE056A SORTIN, SORTOUT AND SYSIN ARE REQUIRED\n", ""
    control = " ".join(l.strip() for l in dds["SYSIN"].read_text().splitlines() if l.strip())
    m = re.search(r"SORT\s+FIELDS=\(([^)]*)\)|SORT\s+FIELDS=COPY", control)
    if not m:
        return 16, f"ICE005A STATEMENT NOT UNDERSTOOD: {control}\n", ""
    records = dds["SORTIN"].read_text().splitlines()
    width = max((len(r) for r in records), default=0)
    padded = [r.ljust(width) for r in records]
    out = [f" {control}", ""]
    if m.group(1):
        parts = m.group(1).split(",")
        keys = []
        for k in range(0, len(parts), 4):
            start, length, fmt, order = int(parts[k]), int(parts[k + 1]), parts[k + 2].upper(), parts[k + 3].upper()
            keys.append((start, length, fmt, order))
        for start, length, fmt, order in reversed(keys):   # stable sort, last key first
            def keyf(r, s=start, n=length, f=fmt):
                v = r[s - 1:s - 1 + n]
                if f == "ZD":
                    try:
                        return int(v)
                    except ValueError:
                        return 0
                return v
            padded.sort(key=keyf, reverse=(order == "D"))
    dds["SORTOUT"].write_text("".join(r.rstrip() + "\n" for r in padded))
    out.append(f"ICE054I 0 RECORDS - IN: {len(records)}, OUT: {len(padded)}")
    out.append("ICE052I 0 END OF DFSORT")
    return 0, "\n".join(out) + "\n", ""


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("jcl", type=Path)
    ap.add_argument("--set", action="append", default=[], metavar="NAME=VALUE")
    ap.add_argument("--restart", help="start at this step (same as RESTART= on the JOB card)")
    ap.add_argument("--clock", help="wall-clock time the job starts at, for repeatable logs")
    args = ap.parse_args(argv)
    overrides = dict(s.split("=", 1) for s in args.set)
    job = parse_jcl(args.jcl, overrides)
    clock = dt.datetime.fromisoformat(args.clock) if args.clock else None
    runner = Runner(job, args.jcl, args.restart, clock)
    cc = runner.run()
    print("\n".join(runner.log))
    print(f"spool: {runner.spool.relative_to(ROOT)}")
    return 0 if cc == 0 else (4 if cc == 4 else (8 if cc < 99 else 12))


if __name__ == "__main__":
    sys.exit(main())
