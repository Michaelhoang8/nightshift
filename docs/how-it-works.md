# How the batch works

## The programs

| Program | Job step | What it does |
|---|---|---|
| `LNLOAD` | INITLOAD, CONVERT | Builds the indexed loan master from load records, or adds migrated loans to it. Reject codes L01 amount, L02 date, L03 duplicate, L04 rate. |
| `LNVAL` | NIGHTLY STEP010 | Checks the day's transaction file: header first with the right business date, trailer count and hash total must match. Each detail record must have a known type, a numeric non-zero amount, the business date, and a loan that exists, is open and allows that transaction. |
| `SORT` | NIGHTLY STEP020 | Puts the valid records in loan order, then by sequence number within a loan (`SORT FIELDS=(2,10,CH,A,32,6,ZD,A)`). |
| `LNPOST` | NIGHTLY STEP030 | Applies the transactions to the master. It refuses to post the same business date twice. |
| `LNACCR` | NIGHTLY STEP040 | Daily interest, ageing, payments falling due, late fees, delinquency buckets and write-offs. It saves a checkpoint every 2,000 loans and can restart from one. |
| `LNSTMT` | NIGHTLY STEP050 | At month end only: prints a statement for every open loan or loan with activity on 132-column paper (ASA carriage control), checks every one balances, and starts the next month. |
| `LNXTRT` | NIGHTLY STEP060 | Writes a CSV of loans that are late, in hardship or written off, for the collections team's system. |
| `LNFIX` | FIXLOAN | Changes one field (rate or status) on one loan, with an audit line. |
| `LNDUMP` | tests | Unloads the whole master as CSV so it can be compared with the model. |
| `DTUTIL` | called | Date routines: next due date, month end, days between dates. |

The copybooks in `copy/` define the record layouts. Money on the master is
packed decimal (`COMP-3`). The interchange records are plain text in fixed
columns.

## Return codes

| Code | Meaning | What the JCL does |
|---|---|---|
| 0 | Clean | Carry on |
| 4 | Something was set aside (rejects, exceptions), and the rest is fine | Carry on |
| 8 | Too much was rejected (over 5% of the file) | Later steps are skipped: `COND=(8,LE)` |
| 12 | Already done for this date | Stop. Rerunning a night does no harm. |
| 16 | The input can't be trusted (bad header, trailer mismatch, can't open a file) | Later steps are skipped. Ask for the file again. |
| S0C7 | Data exception: arithmetic on a field that isn't a number | The job stops. See [incident.md](incident.md). |

## Business rules

**Payments** pay, in order: fees, then interest, then principal. A loan paid
off is closed. Money beyond the payoff amount stays as unapplied. Money paid
before the due date is held as prepaid and used when the next instalment
falls due.

**Credit-line draws** are refused (`E01`) if they would take the balance over
the limit. Draws on any other kind of loan are rejected at validation
(`R06`).

**Returned payments** (`REV`) undo a payment: the balance goes back up,
any of it still held as prepaid is taken back, and the rest becomes past
due again. They also charge a $45 NSF fee. A reversal larger
than the month's payments is held for review (`E02`).

**Interest** is charged daily on the balance: balance × rate ÷ 365, rounded to
the cent. Nothing is charged while a loan is in a hardship arrangement.

**Falling due.** On a loan's due date the instalment is added to past due, less
any prepaid money. For a line of credit, the instalment is 3% of the
balance with a minimum of $25. The amount is capped at what is actually owed.

**Ageing.** Each night a loan with money past due is one day later. On the
15th day, and every 30 days after, a $25 late fee is charged. The buckets
are current, 1–29, 30–59, 60–89 and 90+ days. At 120 days the loan is
written off. Hardship pauses ageing and fees.

**Statements** must balance: opening amount + draws + interest + fees −
payments = closing amount. A statement that does not balance makes the step
end with 8.

## The JCL runner

`tools/minijes.py` reads the job decks in `jcl/` and runs them the way JES2
would, for the subset of JCL these jobs use:

- `JOB` and `EXEC`, including `PARM`, `COND` and `RESTART=`.
- `SET` symbols.
- `DD` with `DSN`, `DISP`, `SYSOUT`, `DUMMY` and in-stream data.
- Generation data groups: `(+1)` and `(0)`.
- Temporary `&&` data sets passed between steps.
- `STEPLIB`.
- `IEFBR14`, and a `SORT` that handles `FIELDS` and `COPY`.

Data sets are files in `datasets/`. Job output goes to `spool/JOBnnnnn/`, with
the job log messages an operator would see. When a COBOL program hits a data
exception, the runner reports it as an `S0C7` abend and skips the remaining
steps.

It is an imitation for running and testing these jobs. It is not an
emulator, and it accepts only what these decks need.
