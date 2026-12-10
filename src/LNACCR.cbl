       IDENTIFICATION DIVISION.
       PROGRAM-ID. LNACCR.
      *================================================================*
      * LNACCR    END-OF-DAY PASS OVER EVERY OPEN LOAN                 *
      *                                                                *
      * PARM='YYYYMMDD'          NORMAL RUN                            *
      * PARM='YYYYMMDD,RESTART'  RESUME AFTER THE LAST CHECKPOINT      *
      *                                                                *
      * DD LOANMST  LOAN MASTER (INDEXED, UPDATED IN PLACE)            *
      * DD CTLFILE  RUN CONTROL RECORD                                 *
      * DD CKPT     CHECKPOINT: LAST KEY DONE AND RUNNING TOTALS       *
      * DD STEPLIB  LOAD LIBRARY HOLDING DTUTIL                        *
      *                                                                *
      * FOR EACH OPEN LOAN, IN THIS ORDER                              *
      *  1 AGE: DAYS PAST DUE +1 IF ANYTHING IS PAST DUE (FROZEN       *
      *    WHILE ON HARDSHIP), LATE FEE $25 ON DAY 15, 45, 75 ...      *
      *  2 INTEREST: BALANCE X RATE / 365, ROUNDED (NONE ON HARDSHIP)  *
      *  3 DUE DATE: ON THE DUE DATE THE INSTALMENT, LESS ANY          *
      *    PREPAYMENT, BECOMES PAST DUE AND THE DUE DATE MOVES A MONTH *
      *  4 BUCKET CUR / D01 / D30 / D60 / D90, WRITE OFF AT 120 DAYS   *
      *                                                                *
      * RESTARTABLE: EVERY LOAN CARRIES THE LAST DATE IT WAS ACCRUED,  *
      * SO A RESTART NEVER ACCRUES A LOAN TWICE, AND THE CHECKPOINT    *
      * LETS IT SKIP STRAIGHT TO WHERE THE FAILED RUN LEFT OFF.        *
      *                                                                *
      * RC 0 DONE, 12 DATE ALREADY ACCRUED, 16 BAD PARM OR OPEN        *
      *================================================================*
       ENVIRONMENT DIVISION.
       INPUT-OUTPUT SECTION.
       FILE-CONTROL.
           SELECT LOAN-FILE ASSIGN TO 'LOANMST'
               ORGANIZATION INDEXED
               ACCESS MODE DYNAMIC
               RECORD KEY LN-ID
               FILE STATUS IS WS-LOAN-STATUS.
           SELECT CTL-FILE ASSIGN TO 'CTLFILE'
               ORGANIZATION LINE SEQUENTIAL
               FILE STATUS IS WS-CTL-STATUS.
           SELECT CKPT-FILE ASSIGN TO 'CKPT'
               ORGANIZATION LINE SEQUENTIAL
               FILE STATUS IS WS-CKPT-STATUS.

       DATA DIVISION.
       FILE SECTION.
       FD  LOAN-FILE.
       COPY LOANREC.
       FD  CTL-FILE.
       COPY CTLREC.
       FD  CKPT-FILE.
       01  CKPT-REC.
           05  CK-BUS-DATE             PIC 9(08).
           05  CK-LAST-KEY             PIC X(10).
           05  CK-TOTALS               PIC X(150).

       WORKING-STORAGE SECTION.
       01  WS-LOAN-STATUS              PIC X(02).
       01  WS-CTL-STATUS               PIC X(02).
       01  WS-CKPT-STATUS              PIC X(02).
       01  WS-PARM                     PIC X(40).
       01  WS-PARM-DATE                PIC X(08).
       01  WS-PARM-MODE                PIC X(10).
       01  WS-BUS-DATE                 PIC 9(08).
       01  WS-SAVED-CTL                PIC X(80).
       01  WS-EOF                      PIC X VALUE 'N'.
           88  END-OF-MASTER                     VALUE 'Y'.
       01  WS-CKPT-EVERY               PIC 9(05) VALUE 2000.
       01  WS-SINCE-CKPT               PIC 9(05) VALUE 0.
       01  WS-LATE-FEE                 PIC S9(05)V99 VALUE 25.00.
       01  WS-DAILY-INT                PIC S9(07)V99.
       01  WS-OWED                     PIC S9(09)V99.
       01  WS-DUE-AMT                  PIC S9(09)V99.
       01  WS-CREDIT                   PIC S9(09)V99.
       01  WS-AGE-CYCLE                PIC 9(04).
      *    RUNNING TOTALS, SAVED IN EVERY CHECKPOINT
       01  WS-TOTALS.
           05  WS-READ                 PIC 9(07).
           05  WS-ACCRUED              PIC 9(07).
           05  WS-SKIPPED              PIC 9(07).
           05  WS-INSTALMENTS-DUE      PIC 9(07).
           05  WS-LATE-FEES            PIC 9(07).
           05  WS-WRITTEN-OFF          PIC 9(07).
           05  WS-TOT-INTEREST         PIC S9(11)V99.
           05  WS-TOT-LATE-FEES        PIC S9(11)V99.
           05  WS-TOT-NEW-PAST-DUE     PIC S9(11)V99.
           05  WS-TOT-WRITTEN-OFF      PIC S9(11)V99.
           05  WS-BUCKET-COUNT         PIC 9(07) OCCURS 5 TIMES.
       01  WS-B                        PIC 9(01).
       01  WS-BUCKET-NAMES             PIC X(15)
                                       VALUE 'CURD01D30D60D90'.
       01  WS-ED-COUNT                 PIC Z,ZZZ,ZZ9.
       01  WS-ED-MONEY                 PIC ZZZ,ZZZ,ZZZ,ZZ9.99-.
       COPY DTPARM.

       PROCEDURE DIVISION.
       0000-MAIN.
           PERFORM 1000-INIT
           PERFORM 2000-PROCESS-LOAN UNTIL END-OF-MASTER
           PERFORM 9000-FINISH
           STOP RUN.

       1000-INIT.
           ACCEPT WS-PARM FROM COMMAND-LINE
           UNSTRING WS-PARM DELIMITED BY ','
               INTO WS-PARM-DATE WS-PARM-MODE
           END-UNSTRING
           IF WS-PARM-DATE NOT NUMERIC
               DISPLAY 'LNACCR  BAD PARM: ' WS-PARM
               MOVE 16 TO RETURN-CODE
               STOP RUN
           END-IF
           MOVE WS-PARM-DATE TO WS-BUS-DATE
           INITIALIZE WS-TOTALS
           PERFORM 1100-CHECK-RUN-CONTROL
           OPEN I-O LOAN-FILE
           IF WS-LOAN-STATUS NOT = '00'
               DISPLAY 'LNACCR  OPEN FAILED  LOANMST=' WS-LOAN-STATUS
               MOVE 16 TO RETURN-CODE
               STOP RUN
           END-IF
           DISPLAY 'LNACCR  BUSINESS DATE ' WS-BUS-DATE
           IF WS-PARM-MODE = 'RESTART'
               PERFORM 1200-POSITION-FROM-CHECKPOINT
           END-IF
           PERFORM 8000-READ-NEXT.

       1100-CHECK-RUN-CONTROL.
           OPEN INPUT CTL-FILE
           IF WS-CTL-STATUS NOT = '00'
               DISPLAY 'LNACCR  CANNOT OPEN CTLFILE ' WS-CTL-STATUS
               MOVE 16 TO RETURN-CODE
               STOP RUN
           END-IF
           READ CTL-FILE
               AT END INITIALIZE CTL-REC
           END-READ
           CLOSE CTL-FILE
           IF CTL-LAST-ACCR-DATE >= WS-BUS-DATE
               DISPLAY 'LNACCR  *** ' WS-BUS-DATE ' ALREADY ACCRUED'
               MOVE 12 TO RETURN-CODE
               STOP RUN
           END-IF
           MOVE CTL-REC TO WS-SAVED-CTL.

       1200-POSITION-FROM-CHECKPOINT.
           OPEN INPUT CKPT-FILE
           READ CKPT-FILE
               AT END MOVE SPACES TO CKPT-REC
           END-READ
           CLOSE CKPT-FILE
           IF CK-BUS-DATE = WS-BUS-DATE AND CK-LAST-KEY NOT = SPACES
               MOVE CK-TOTALS TO WS-TOTALS
               MOVE CK-LAST-KEY TO LN-ID
               START LOAN-FILE KEY > LN-ID
                   INVALID KEY SET END-OF-MASTER TO TRUE
               END-START
               DISPLAY 'LNACCR  RESTARTING AFTER LOAN ' CK-LAST-KEY
               MOVE WS-READ TO WS-ED-COUNT
               DISPLAY 'LNACCR  ' WS-ED-COUNT
                       ' LOANS ALREADY DONE BEFORE THE FAILURE'
           ELSE
               DISPLAY 'LNACCR  NO CHECKPOINT FOR THIS DATE, '
                       'STARTING FROM THE FIRST LOAN'
           END-IF.

       2000-PROCESS-LOAN.
           ADD 1 TO WS-READ
           IF LN-OPEN AND LN-LAST-ACCR-DATE < WS-BUS-DATE
               PERFORM 3000-AGE
               PERFORM 4000-ACCRUE-INTEREST
               PERFORM 5000-DUE-DATE
               PERFORM 6000-BUCKET
               MOVE WS-BUS-DATE TO LN-LAST-ACCR-DATE
               REWRITE LOAN-REC
               ADD 1 TO WS-ACCRUED
           ELSE
               ADD 1 TO WS-SKIPPED
           END-IF
           ADD 1 TO WS-SINCE-CKPT
           IF WS-SINCE-CKPT >= WS-CKPT-EVERY
               PERFORM 7000-TAKE-CHECKPOINT
           END-IF
           PERFORM 8000-READ-NEXT.

       3000-AGE.
           IF LN-PAST-DUE > 0
               IF NOT LN-HARDSHIP
                   ADD 1 TO LN-DAYS-PAST-DUE
                   DIVIDE LN-DAYS-PAST-DUE BY 30
                       GIVING WS-B REMAINDER WS-AGE-CYCLE
                   IF WS-AGE-CYCLE = 15
                       ADD WS-LATE-FEE TO LN-FEES-DUE LN-MTD-FEES
                                          WS-TOT-LATE-FEES
                       ADD 1 TO WS-LATE-FEES
                   END-IF
               END-IF
           ELSE
               MOVE 0 TO LN-DAYS-PAST-DUE
           END-IF.

       4000-ACCRUE-INTEREST.
           IF NOT LN-HARDSHIP
               COMPUTE WS-DAILY-INT ROUNDED =
                   LN-BALANCE * LN-RATE / 365
               ADD WS-DAILY-INT TO LN-ACCRUED-INT LN-MTD-INTEREST
                                   WS-TOT-INTEREST
           END-IF.

       5000-DUE-DATE.
           IF LN-NEXT-DUE = WS-BUS-DATE
               IF NOT LN-HARDSHIP
                   COMPUTE WS-OWED = LN-BALANCE + LN-ACCRUED-INT
                                   + LN-FEES-DUE - LN-PAST-DUE
                   IF LN-IS-LOC
      *                CREDIT LINE MINIMUM: 3 PERCENT, AT LEAST $25
                       COMPUTE WS-DUE-AMT ROUNDED =
                           LN-BALANCE * 0.03
                       IF WS-DUE-AMT < 25
                           MOVE 25 TO WS-DUE-AMT
                       END-IF
                   ELSE
                       MOVE LN-INSTALLMENT TO WS-DUE-AMT
                   END-IF
                   IF WS-DUE-AMT > WS-OWED
                       MOVE WS-OWED TO WS-DUE-AMT
                   END-IF
                   IF WS-DUE-AMT < 0
                       MOVE 0 TO WS-DUE-AMT
                   END-IF
                   MOVE FUNCTION MIN(WS-DUE-AMT LN-PREPAID)
                       TO WS-CREDIT
                   SUBTRACT WS-CREDIT FROM LN-PREPAID
                   COMPUTE LN-PAST-DUE = LN-PAST-DUE + WS-DUE-AMT
                                       - WS-CREDIT
                   COMPUTE WS-TOT-NEW-PAST-DUE = WS-TOT-NEW-PAST-DUE
                                       + WS-DUE-AMT - WS-CREDIT
                   ADD 1 TO WS-INSTALMENTS-DUE
               END-IF
               MOVE 'NXDU'      TO DT-FUNCTION
               MOVE WS-BUS-DATE TO DT-DATE-1
               MOVE LN-DUE-DAY  TO DT-DAY
               CALL 'DTUTIL' USING DT-PARM
               MOVE DT-RESULT-DATE TO LN-NEXT-DUE
           END-IF.

       6000-BUCKET.
           EVALUATE TRUE
               WHEN LN-DAYS-PAST-DUE = 0   MOVE 1 TO WS-B
               WHEN LN-DAYS-PAST-DUE < 30  MOVE 2 TO WS-B
               WHEN LN-DAYS-PAST-DUE < 60  MOVE 3 TO WS-B
               WHEN LN-DAYS-PAST-DUE < 90  MOVE 4 TO WS-B
               WHEN OTHER                  MOVE 5 TO WS-B
           END-EVALUATE
           MOVE WS-BUCKET-NAMES((WS-B - 1) * 3 + 1:3) TO LN-BUCKET
           ADD 1 TO WS-BUCKET-COUNT(WS-B)
           IF LN-DAYS-PAST-DUE >= 120
               MOVE 'W' TO LN-STATUS
               ADD 1 TO WS-WRITTEN-OFF
               ADD LN-BALANCE TO WS-TOT-WRITTEN-OFF
           END-IF.

       7000-TAKE-CHECKPOINT.
           MOVE WS-BUS-DATE TO CK-BUS-DATE
           MOVE LN-ID       TO CK-LAST-KEY
           MOVE WS-TOTALS   TO CK-TOTALS
           OPEN OUTPUT CKPT-FILE
           WRITE CKPT-REC
           CLOSE CKPT-FILE
           MOVE 0 TO WS-SINCE-CKPT.

       8000-READ-NEXT.
           IF NOT END-OF-MASTER
               READ LOAN-FILE NEXT RECORD
                   AT END SET END-OF-MASTER TO TRUE
               END-READ
           END-IF.

       9000-FINISH.
           CLOSE LOAN-FILE
           MOVE WS-SAVED-CTL TO CTL-REC
           MOVE WS-BUS-DATE  TO CTL-LAST-ACCR-DATE
           OPEN OUTPUT CTL-FILE
           WRITE CTL-REC
           CLOSE CTL-FILE
      *    A COMPLETED RUN LEAVES AN EMPTY CHECKPOINT BEHIND
           MOVE SPACES TO CKPT-REC
           OPEN OUTPUT CKPT-FILE
           WRITE CKPT-REC
           CLOSE CKPT-FILE
           DISPLAY ' '
           DISPLAY 'LNACCR  CONTROL TOTALS'
           MOVE WS-READ TO WS-ED-COUNT
           DISPLAY '  LOANS READ ............. ' WS-ED-COUNT
           MOVE WS-ACCRUED TO WS-ED-COUNT
           DISPLAY '  LOANS PROCESSED ........ ' WS-ED-COUNT
           MOVE WS-SKIPPED TO WS-ED-COUNT
           DISPLAY '  CLOSED OR ALREADY DONE . ' WS-ED-COUNT
           MOVE WS-INSTALMENTS-DUE TO WS-ED-COUNT
           DISPLAY '  INSTALMENTS FELL DUE ... ' WS-ED-COUNT
           MOVE WS-LATE-FEES TO WS-ED-COUNT
           DISPLAY '  LATE FEES CHARGED ...... ' WS-ED-COUNT
           MOVE WS-WRITTEN-OFF TO WS-ED-COUNT
           DISPLAY '  LOANS WRITTEN OFF ...... ' WS-ED-COUNT
           MOVE WS-TOT-INTEREST TO WS-ED-MONEY
           DISPLAY '  INTEREST ACCRUED ....... ' WS-ED-MONEY
           MOVE WS-TOT-LATE-FEES TO WS-ED-MONEY
           DISPLAY '  LATE FEES .............. ' WS-ED-MONEY
           MOVE WS-TOT-NEW-PAST-DUE TO WS-ED-MONEY
           DISPLAY '  NEWLY PAST DUE ......... ' WS-ED-MONEY
           MOVE WS-TOT-WRITTEN-OFF TO WS-ED-MONEY
           DISPLAY '  BALANCE WRITTEN OFF .... ' WS-ED-MONEY
           DISPLAY '  DELINQUENCY BUCKETS (LOANS PROCESSED)'
           PERFORM VARYING WS-B FROM 1 BY 1 UNTIL WS-B > 5
               MOVE WS-BUCKET-COUNT(WS-B) TO WS-ED-COUNT
               DISPLAY '    ' WS-BUCKET-NAMES((WS-B - 1) * 3 + 1:3)
                       ' .................. ' WS-ED-COUNT
           END-PERFORM
           MOVE 0 TO RETURN-CODE.
