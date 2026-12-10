       IDENTIFICATION DIVISION.
       PROGRAM-ID. LNDUMP.
      *================================================================*
      * LNDUMP    UNLOAD THE WHOLE LOAN MASTER TO CSV                  *
      *           (EVERY FIELD, PACKED FIELDS SHOWN AS PLAIN NUMBERS)  *
      *           USED BY THE RECONCILIATION TESTS AND THE VIEWER      *
      *                                                                *
      * DD LOANMST  LOAN MASTER (INDEXED, READ ONLY)                   *
      * DD UNLOAD   CSV OUTPUT                                         *
      *================================================================*
       ENVIRONMENT DIVISION.
       INPUT-OUTPUT SECTION.
       FILE-CONTROL.
           SELECT LOAN-FILE ASSIGN TO 'LOANMST'
               ORGANIZATION INDEXED
               ACCESS MODE SEQUENTIAL
               RECORD KEY LN-ID
               FILE STATUS IS WS-LOAN-STATUS.
           SELECT CSV-FILE ASSIGN TO 'UNLOAD'
               ORGANIZATION LINE SEQUENTIAL.

       DATA DIVISION.
       FILE SECTION.
       FD  LOAN-FILE.
       COPY LOANREC.
       FD  CSV-FILE.
       01  CSV-LINE                    PIC X(400).

       WORKING-STORAGE SECTION.
       01  WS-LOAN-STATUS              PIC X(02).
       01  WS-EOF                      PIC X VALUE 'N'.
           88  END-OF-MASTER                     VALUE 'Y'.
       01  WS-COUNT                    PIC 9(07) VALUE 0.
       01  WS-PTR                      PIC 9(03).
       01  WS-AMT-IN                   PIC S9(09)V99.
       01  WS-AMT-ED                   PIC -(9)9.99.
       01  WS-RATE-ED                  PIC 9.9(05).

       PROCEDURE DIVISION.
       0000-MAIN.
           OPEN INPUT LOAN-FILE OUTPUT CSV-FILE
           IF WS-LOAN-STATUS NOT = '00'
               DISPLAY 'LNDUMP  OPEN FAILED  LOANMST=' WS-LOAN-STATUS
               MOVE 16 TO RETURN-CODE
               STOP RUN
           END-IF
           MOVE 'id,member_id,name,product,status,open_date,rate,'
             & 'due_day,orig_amt,credit_limit,balance,accrued_int,'
             & 'fees_due,installment,past_due,prepaid,unapplied,'
             & 'next_due,days_past_due,bucket,last_pmt_date,'
             & 'last_pmt_amt,last_accr_date,open_bal,mtd_payments,'
             & 'mtd_interest,mtd_fees,mtd_draws' TO CSV-LINE
           WRITE CSV-LINE
           PERFORM UNTIL END-OF-MASTER
               READ LOAN-FILE NEXT RECORD
                   AT END SET END-OF-MASTER TO TRUE
                   NOT AT END PERFORM 2000-WRITE-ROW
               END-READ
           END-PERFORM
           CLOSE LOAN-FILE CSV-FILE
           DISPLAY 'LNDUMP  LOANS UNLOADED ' WS-COUNT
           MOVE 0 TO RETURN-CODE
           STOP RUN.

       2000-WRITE-ROW.
           MOVE SPACES TO CSV-LINE
           MOVE 1 TO WS-PTR
           STRING LN-ID ',' LN-MEMBER-ID ','
                  FUNCTION TRIM(LN-MEMBER-NAME) ',' LN-PRODUCT ','
                  LN-STATUS ',' LN-OPEN-DATE ','
               DELIMITED BY SIZE INTO CSV-LINE WITH POINTER WS-PTR
           END-STRING
      *    RATE IS PRINTED AS TEXT SO A BAD VALUE CANNOT STOP THE DUMP
           STRING LN-RATE ',' LN-DUE-DAY ','
               DELIMITED BY SIZE INTO CSV-LINE WITH POINTER WS-PTR
           END-STRING
           MOVE LN-ORIG-AMT     TO WS-AMT-IN  PERFORM 2100-AMT
           MOVE LN-CREDIT-LIMIT TO WS-AMT-IN  PERFORM 2100-AMT
           MOVE LN-BALANCE      TO WS-AMT-IN  PERFORM 2100-AMT
           MOVE LN-ACCRUED-INT  TO WS-AMT-IN  PERFORM 2100-AMT
           MOVE LN-FEES-DUE     TO WS-AMT-IN  PERFORM 2100-AMT
           MOVE LN-INSTALLMENT  TO WS-AMT-IN  PERFORM 2100-AMT
           MOVE LN-PAST-DUE     TO WS-AMT-IN  PERFORM 2100-AMT
           MOVE LN-PREPAID      TO WS-AMT-IN  PERFORM 2100-AMT
           MOVE LN-UNAPPLIED    TO WS-AMT-IN  PERFORM 2100-AMT
           STRING LN-NEXT-DUE ',' LN-DAYS-PAST-DUE ',' LN-BUCKET ','
                  LN-LAST-PMT-DATE ','
               DELIMITED BY SIZE INTO CSV-LINE WITH POINTER WS-PTR
           END-STRING
           MOVE LN-LAST-PMT-AMT TO WS-AMT-IN  PERFORM 2100-AMT
           STRING LN-LAST-ACCR-DATE ','
               DELIMITED BY SIZE INTO CSV-LINE WITH POINTER WS-PTR
           END-STRING
           MOVE LN-OPEN-BAL     TO WS-AMT-IN  PERFORM 2100-AMT
           MOVE LN-MTD-PAYMENTS TO WS-AMT-IN  PERFORM 2100-AMT
           MOVE LN-MTD-INTEREST TO WS-AMT-IN  PERFORM 2100-AMT
           MOVE LN-MTD-FEES     TO WS-AMT-IN  PERFORM 2100-AMT
           MOVE LN-MTD-DRAWS    TO WS-AMT-IN  PERFORM 2100-AMT
      *    DROP THE TRAILING COMMA
           MOVE SPACE TO CSV-LINE(WS-PTR - 1:1)
           WRITE CSV-LINE
           ADD 1 TO WS-COUNT.

       2100-AMT.
           MOVE WS-AMT-IN TO WS-AMT-ED
           STRING FUNCTION TRIM(WS-AMT-ED) ','
               DELIMITED BY SIZE INTO CSV-LINE WITH POINTER WS-PTR
           END-STRING.
