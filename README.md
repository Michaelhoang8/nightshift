# Nightshift

**Every night a bank's computers settle the day. This is that overnight run
for a made-up credit union, written in COBOL, and a month of it running:
12,000 loans, 30 nights, and one crash at 23:35 that was fixed and restarted
before half past midnight.**

[**See the month's output in your browser →**](https://michaelhoang8.github.io/nightshift/)

![Browsing the month's job output and statements](docs/media/demo.webp)

Each night the batch checks the day's loan payments and refuses anything
that doesn't add up. It posts the payments and charges interest. It notices
who has missed a payment, adds late fees, and writes off loans 120 days
behind. It sends the late ones to collections, and at month end it prints a
statement for every loan.

The site shows the job output on a working 3270-style screen and the
statements on line-printer paper, exactly as the programs wrote them.

The list of late loans the batch writes each night feeds
[**dayshift**](https://github.com/Michaelhoang8/dayshift), a Salesforce app
where the collections team works it in the morning.

## The month in three nights

| | |
|---|---|
| ![SDSF status display with the abended job](docs/media/status.png) | **19 November: the crash.** The night before, 40 loans came over from a credit union Harbourline took over, and one had a blank interest rate. The interest step reached it and stopped with an **S0C7**: COBOL won't do arithmetic on something that isn't a number. |
| ![Job log showing the S0C7 abend](docs/media/abend-log.png) | **00:11: the fix.** Operations set the rate with the audited fix job, under a change ticket. **00:22**: the job restarted from the failed step. The step had saved its place every 2,000 loans, so it picked up after the last saved loan and nobody was charged twice. The full write-up is in [docs/incident.md](docs/incident.md). |
| ![Restarted step picking up after the checkpoint](docs/media/restart.png) | **23 November: a file arrives cut short.** Its last record says how many payments and dollars it should hold, and they don't match, so the batch refuses the whole file (return code 16) rather than post half a day. A full copy is sent and the night runs again. |

![A month-end statement on greenbar paper](docs/media/statement.png)

## Is it right?

The batch is tested against a second, independent version of the same rules,
written in Python. The model reads only the input files and never anything
the COBOL programs wrote. After the whole month it is compared with the COBOL
loan master field by field: **12,040 loans × 28 fields, every one equal to
the cent.**

Scenario tests then check one behaviour at a time on small books:

- the payment order
- returned payments and the $45 fee
- credit-line limits and hardship
- the 15th-day late fee and write-off at 120 days
- statements that balance
- refusing a truncated file
- refusing to run the same night twice
- restarting from a checkpoint without double-charging, using the same kind of bad record as the incident

```
$ make test
..................                                                       [100%]
19 passed in 8.0s
```

## What's in here

| | |
|---|---|
| `src/` | Nine COBOL programs: load, validate, post, accrue, statements, extract, fix, unload, and a date subprogram (rules in [docs/how-it-works.md](docs/how-it-works.md)) |
| `copy/` | Record layouts (copybooks). Money is packed decimal. |
| `jcl/` | The job decks: `NIGHTLY`, `INITLOAD`, `CONVERT`, `FIXLOAN` |
| `tools/minijes.py` | Runs the JCL: steps, return codes, `COND`, `RESTART`, generation data sets, temporary data sets, SORT, and job logs in JES2 style |
| `tools/gen_data.py` | Makes the fictional loan book and a month of daily transaction files, with the incidents built in |
| `tools/run_month.py` | Runs the month the way operations would, including the fix and the restart |
| `tests/` | The Python model, the month reconciliation and the scenario tests |
| `site/` | The browser viewer, with the November run's output in `site/data/` |

## Run it

You need GnuCOBOL 3 (`apt install gnucobol3`) and Python 3.11 or newer.

```
make                          # compile into bin/
python tools/run_month.py     # 12,000 loans through November; output in spool/
make test                     # scenario tests plus the whole month, checked against the model
python tools/build_viewer.py  # package spool/ for the viewer
python -m http.server -d site
```

## Honest scope

- This runs on Linux with GnuCOBOL, not on z/OS. The programs use plain
  COBOL that would carry over: indexed files, `COMP-3`, ASA print control,
  `CALL`. The data sets are files, and `tools/minijes.py` only imitates JES2
  for the JCL these jobs use. It is not an emulator, and there is no real
  SORT, VSAM, CICS or DB2.
- The data is generated. The credit union, its members, its loans and the
  change tickets are invented. The rules are simplified versions of real
  ones (simple daily interest, one late fee schedule, no tax slips or
  regulatory reports).
- The viewer shows November as it happened, crash included, using the
  programs as they were then. The fix to `LNLOAD` came afterwards, in its own
  commit, and today's code catches that record at load time.
