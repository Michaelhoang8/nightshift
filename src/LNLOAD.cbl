       IDENTIFICATION DIVISION.
       PROGRAM-ID. LNLOAD.
      *================================================================*
      * LNLOAD    LOAD LOANS INTO THE LOAN MASTER                      *
      *                                                                *
      * PARM='INIT,YYYYMMDD'  CREATE THE MASTER FROM SEEDIN            *
      * PARM='ADD,YYYYMMDD'   ADD MIGRATED LOANS TO AN EXISTING MASTER *
      *                                                                *
      * DD SEEDIN   LOAN LOAD RECORDS (SEEDREC)                        *
      * DD LOANMST  LOAN MASTER (INDEXED)                              *
      * DD REJECTS  RECORDS THAT COULD NOT BE LOADED (REJREC)          *
      *                                                                *
      * REJECTS  L01 AMOUNT  L02 DATE  L03 DUPLICATE KEY  L04 RATE     *
      *                                                                *
      * RC 0 ALL LOADED, 4 SOME REJECTED, 16 BAD PARM OR OPEN FAILURE  *
      *================================================================*
       ENVIRONMENT DIVISION.
       INPUT-OUTPUT SECTION.
       FILE-CONTROL.
           SELECT SEED-FILE ASSIGN TO 'SEEDIN'
               ORGANIZATION LINE SEQUENTIAL
               FILE STATUS IS WS-SEED-STATUS.
           SELECT LOAN-FILE ASSIGN TO 'LOANMST'
               ORGANIZATION INDEXED
               ACCESS MODE DYNAMIC
               RECORD KEY LN-ID
               FILE STATUS IS WS-LOAN-STATUS.
           SELECT REJ-FILE ASSIGN TO 'REJECTS'
               ORGANIZATION LINE SEQUENTIAL
               FILE STATUS IS WS-REJ-STATUS.

       DATA DIVISION.
       FILE SECTION.
       FD  SEED-FILE.
       COPY SEEDREC.
       FD  LOAN-FILE.
       COPY LOANREC.
       FD  REJ-FILE.
       COPY REJREC.

       WORKING-STORAGE SECTION.
       01  WS-SEED-STATUS              PIC X(02).
       01  WS-LOAN-STATUS              PIC X(02).
       01  WS-REJ-STATUS               PIC X(02).
       01  WS-PARM                     PIC X(40).
       01  WS-MODE                     PIC X(04).
       01  WS-BUS-DATE-X               PIC X(08).
       01  WS-BUS-DATE                 PIC 9(08).
       01  WS-EOF                      PIC X VALUE 'N'.
           88  END-OF-SEED                       VALUE 'Y'.
       01  WS-COUNTS.
           05  WS-READ                 PIC 9(07) VALUE 0.
           05  WS-LOADED               PIC 9(07) VALUE 0.
           05  WS-REJECTED             PIC 9(07) VALUE 0.
       01  WS-TOTAL-BAL                PIC S9(13)V99 VALUE 0.
       01  WS-ED-COUNT                 PIC Z,ZZZ,ZZ9.
       01  WS-ED-MONEY                 PIC Z,ZZZ,ZZZ,ZZZ,ZZ9.99.

       PROCEDURE DIVISION.
       0000-MAIN.
           PERFORM 1000-INIT
           PERFORM 2000-LOAD-ONE UNTIL END-OF-SEED
           PERFORM 9000-FINISH
           STOP RUN.

       1000-INIT.
           ACCEPT WS-PARM FROM COMMAND-LINE
           UNSTRING WS-PARM DELIMITED BY ','
               INTO WS-MODE WS-BUS-DATE-X
           END-UNSTRING
           IF WS-BUS-DATE-X NOT NUMERIC
              OR (WS-MODE NOT = 'INIT' AND WS-MODE NOT = 'ADD')
               DISPLAY 'LNLOAD  BAD PARM: ' WS-PARM
               MOVE 16 TO RETURN-CODE
               STOP RUN
           END-IF
           MOVE WS-BUS-DATE-X TO WS-BUS-DATE
           OPEN INPUT SEED-FILE
           IF WS-MODE = 'INIT'
               OPEN OUTPUT LOAN-FILE
           ELSE
               OPEN I-O LOAN-FILE
           END-IF
           IF WS-LOAN-STATUS NOT = '00' OR WS-SEED-STATUS NOT = '00'
               DISPLAY 'LNLOAD  OPEN FAILED  SEEDIN=' WS-SEED-STATUS
                       ' LOANMST=' WS-LOAN-STATUS
               MOVE 16 TO RETURN-CODE
               STOP RUN
           END-IF
           OPEN OUTPUT REJ-FILE
           DISPLAY 'LNLOAD  MODE ' WS-MODE '  BUSINESS DATE '
                   WS-BUS-DATE
           PERFORM 8000-READ-SEED.

       2000-LOAD-ONE.
           ADD 1 TO WS-READ
           EVALUATE TRUE
               WHEN SD-ORIG-AMT NOT NUMERIC
                 OR SD-BALANCE NOT NUMERIC
                 OR SD-CREDIT-LIMIT NOT NUMERIC
                 OR SD-INSTALLMENT NOT NUMERIC
                 OR SD-PAST-DUE NOT NUMERIC
                 OR SD-DAYS-PAST-DUE NOT NUMERIC
                   MOVE 'L01' TO RJ-CODE
                   MOVE 'AMOUNT FIELD NOT NUMERIC' TO RJ-TEXT
                   PERFORM 7000-REJECT
               WHEN SD-NEXT-DUE NOT NUMERIC
                 OR SD-OPEN-DATE NOT NUMERIC
                   MOVE 'L02' TO RJ-CODE
                   MOVE 'DATE FIELD NOT NUMERIC' TO RJ-TEXT
                   PERFORM 7000-REJECT
      *        ADDED AFTER THE 19 NOV 2026 S0C7 (SEE DOCS/INCIDENT.MD):
      *        A RATE THAT IS NOT A NUMBER NEVER REACHES THE MASTER
               WHEN SD-RATE NOT NUMERIC
                   MOVE 'L04' TO RJ-CODE
                   MOVE 'INTEREST RATE NOT NUMERIC' TO RJ-TEXT
                   PERFORM 7000-REJECT
               WHEN OTHER
                   PERFORM 3000-BUILD-MASTER
           END-EVALUATE
           PERFORM 8000-READ-SEED.

       3000-BUILD-MASTER.
           INITIALIZE LOAN-REC
           MOVE SD-ID              TO LN-ID
           MOVE SD-MEMBER-ID       TO LN-MEMBER-ID
           MOVE SD-MEMBER-NAME     TO LN-MEMBER-NAME
           MOVE SD-PRODUCT         TO LN-PRODUCT
           MOVE 'A'                TO LN-STATUS
           MOVE SD-OPEN-DATE       TO LN-OPEN-DATE
      *    THE TERMS GROUP HAS THE SAME LAYOUT IN BOTH RECORDS
           MOVE SD-TERMS           TO LN-TERMS
           MOVE SD-ORIG-AMT        TO LN-ORIG-AMT
           MOVE SD-CREDIT-LIMIT    TO LN-CREDIT-LIMIT
           MOVE SD-BALANCE         TO LN-BALANCE
           MOVE SD-BALANCE         TO LN-OPEN-BAL
           MOVE SD-INSTALLMENT     TO LN-INSTALLMENT
           MOVE SD-NEXT-DUE        TO LN-NEXT-DUE
           MOVE SD-PAST-DUE        TO LN-PAST-DUE
           MOVE SD-DAYS-PAST-DUE   TO LN-DAYS-PAST-DUE
           EVALUATE TRUE
               WHEN LN-DAYS-PAST-DUE = 0   MOVE 'CUR' TO LN-BUCKET
               WHEN LN-DAYS-PAST-DUE < 30  MOVE 'D01' TO LN-BUCKET
               WHEN LN-DAYS-PAST-DUE < 60  MOVE 'D30' TO LN-BUCKET
               WHEN LN-DAYS-PAST-DUE < 90  MOVE 'D60' TO LN-BUCKET
               WHEN OTHER                  MOVE 'D90' TO LN-BUCKET
           END-EVALUATE
           MOVE WS-BUS-DATE        TO LN-LAST-ACCR-DATE
           WRITE LOAN-REC
               INVALID KEY
                   MOVE 'L03' TO RJ-CODE
                   MOVE 'LOAN ID ALREADY ON MASTER' TO RJ-TEXT
                   PERFORM 7000-REJECT
               NOT INVALID KEY
                   ADD 1 TO WS-LOADED
                   ADD LN-BALANCE TO WS-TOTAL-BAL
           END-WRITE.

       7000-REJECT.
           MOVE SEED-REC TO RJ-TRAN
           WRITE REJ-REC
           ADD 1 TO WS-REJECTED.

       8000-READ-SEED.
           READ SEED-FILE
               AT END SET END-OF-SEED TO TRUE
           END-READ.

       9000-FINISH.
           CLOSE SEED-FILE LOAN-FILE REJ-FILE
           DISPLAY ' '
           DISPLAY 'LNLOAD  CONTROL TOTALS'
           MOVE WS-READ TO WS-ED-COUNT
           DISPLAY '  RECORDS READ ........ ' WS-ED-COUNT
           MOVE WS-LOADED TO WS-ED-COUNT
           DISPLAY '  LOANS LOADED ........ ' WS-ED-COUNT
           MOVE WS-REJECTED TO WS-ED-COUNT
           DISPLAY '  RECORDS REJECTED .... ' WS-ED-COUNT
           MOVE WS-TOTAL-BAL TO WS-ED-MONEY
           DISPLAY '  BALANCE LOADED ...... ' WS-ED-MONEY
           IF WS-REJECTED > 0
               MOVE 4 TO RETURN-CODE
           ELSE
               MOVE 0 TO RETURN-CODE
           END-IF.
