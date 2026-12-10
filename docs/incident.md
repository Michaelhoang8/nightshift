# Incident report: S0C7 in the nightly loan batch, 19 November 2026

| | |
|---|---|
| Job | `LNNIGHT` (JOB00021), step `STEP040`, program `LNACCR` |
| Failure | System abend `S0C7` (data exception) at 23:35:24 |
| Impact | Interest and ageing for 19 November stopped part way; statements and the collections extract did not run. No member balances were wrong at any point. |
| Back to normal | 00:27:21, after a one-field correction and a restart from the step |
| Change tickets | CHG0031842 (data correction), plus the code fix described below |

All names, loans and tickets are fictional. The logs quoted here are the real
output of this repository's run of November 2026.

## What happened

**18 Nov, 21:05.** The `LNCONV` job (`jcl/CONVERT.jcl`) added 40 loans taken
over from another credit union to the loan master. One record, loan
`CU20000017`, had six blanks where its interest rate should have been. `LNLOAD`
checked the amount and date fields but copied the rate across as part of the
loan-terms group without checking it. The job ended with a return code of 0.

**18 Nov, 23:30.** The nightly batch ran normally. Newly loaded loans start
accruing the following night, so nothing read the blank rate yet.

**19 Nov, 23:35.** `LNACCR` reached `CU20000017` and multiplied the balance by
the rate. Arithmetic on a "number" field that holds blanks is a data
exception, and the step abended:

```
23.35.24 JOB00021  IEA995I SYMPTOM DUMP OUTPUT  STEP040
23.35.24 JOB00021    SYSTEM COMPLETION CODE=0C7
23.35.24 JOB00021    libcob: src/LNACCR.cbl:202: error: 'LN-RATE' (Type: NUMERIC DISPLAY) not numeric: '      '
23.35.24 JOB00021  IEF450I LNNIGHT STEP040 - ABEND=S0C7
23.35.24 JOB00021  IEF272I LNNIGHT STEP050 - STEP WAS NOT EXECUTED.
23.35.24 JOB00021  IEF272I LNNIGHT STEP060 - STEP WAS NOT EXECUTED.
```

`LNACCR` saves a checkpoint every 2,000 loans: the date, the last loan key
finished and its running control totals. The last checkpoint before the
failure was after `CU10012000`. Every loan up to that key was finished and
rewritten; the loans after it had not been touched.

**20 Nov, 00:11.** Operations confirmed the correct rate, 8.020%, from the
acquired credit union's loan agreement and ran `FIXLOAN` (`jcl/FIXLOAN.jcl`)
under CHG0031842. `LNFIX` accepts one key, one field and one value, and it
checks the value's format. It writes the before and after values to its output:

```
LNFIX   KEY=CU20000017 FIELD=RATE VALUE=0.08020
LNFIX   AUDIT  LOAN CU20000017  RATE        BEFORE "                    "  AFTER "0.08020"
LNFIX   CHANGES APPLIED 00001
```

**20 Nov, 00:22.** `LNNIGHT` was resubmitted with `RESTART=STEP040` and
`ACCRMODE=,RESTART`. `LNACCR` read the checkpoint, started reading the master
just after `CU10012000` and carried on with the totals it had saved:

```
LNACCR  BUSINESS DATE 20261119
LNACCR  RESTARTING AFTER LOAN CU10012000
LNACCR     12,000 LOANS ALREADY DONE BEFORE THE FAILURE
```

`STEP050` (statements; not a month end, so nothing to print) and `STEP060`
(collections extract) followed. The job ended with a return code of 0 at
00:27:21, well inside the batch window.

## Why the restart was safe

There are two ways a restart can go wrong: a loan is charged twice, or a loan
is skipped. Two checks rule both out.

- Each loan records the date it last accrued. `LNACCR` skips any loan already
  done for the business date, so even a restart from the top would not charge
  interest twice. The checkpoint only saves the work of reading those loans
  again.
- The loan book was checked independently after the month finished. A
  separate Python model replays every input file with the same rules. It
  never reads anything the COBOL programs wrote. Its balances, interest,
  fees, days past due and statuses match the COBOL master on every field of
  every loan (`tests/test_month.py`, and the scenario
  `test_restart_resumes_after_the_last_checkpoint_without_double_counting`).

## Root cause

`LNLOAD` validated fields one by one but moved the loan terms (rate and due
day) as a group. A group move copies bytes and checks nothing. The original
load in October never hit this, because every seed record had a rate. Records
from outside sources did.

## Fix

- `LNLOAD` now refuses a record whose rate is not numeric, with reject code
  `L04 INTEREST RATE NOT NUMERIC`, and finishes with a return code of 4. The
  rest of the file still loads, and the rejected record goes to the
  `REJECTS` output for the conversion team. A bad record now stops at the
  door instead of at 23:35 the next night.
- The regression test `test_load_refuses_a_loan_whose_rate_is_not_a_number`
  feeds it the same blank rate.
- Running the month again with the fix in place, the conversion job ends with
  a return code of 4 and lists `CU20000017` with code `L04`. Every night runs
  without an abend, and the COBOL and Python books still agree to the cent.

## What went well

- Checkpoints every 2,000 loans meant the restart repeated nothing and took
  five minutes.
- The symptom dump named the program, the line and the field, so diagnosis
  needed no dump reading.
- One audited fix program for master data, instead of ad-hoc edits.

## Follow-ups

- Conversion files from outside sources should be checked against the full
  field list before they reach a production job. The `L04` check covers the
  rate; a review of every field `LNLOAD` copies without checking is open.
- A return code of 0 from `LNCONV` was taken to mean "all good". Operations
  should look at the conversion job's control totals as well as its return
  code.
