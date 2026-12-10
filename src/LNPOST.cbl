       IDENTIFICATION DIVISION.
       PROGRAM-ID. LNPOST.
      *================================================================*
      * LNPOST    POST VALIDATED TRANSACTIONS TO THE LOAN MASTER       *
      *                                                                *
      * PARM='YYYYMMDD'  BUSINESS DATE                                 *
      *                                                                *
      * DD TRANIN   VALID TRANSACTIONS, SORTED BY LOAN AND SEQUENCE    *
      * DD LOANMST  LOAN MASTER (INDEXED, UPDATED IN PLACE)            *
      * DD CTLFILE  RUN CONTROL RECORD                                 *
      * DD EXCEPT   TRANSACTIONS THAT FAILED A POSTING RULE            *
      *                                                                *
      * PAYMENTS ARE APPLIED FEES FIRST, THEN INTEREST, THEN           *
      * PRINCIPAL. THEY CLEAR THE PAST-DUE AMOUNT FIRST AND ANY        *
      * REMAINDER IS HELD AS A PREPAYMENT TOWARD THE NEXT INSTALMENT.  *
      * A REVERSAL (NSF) PUTS THE PAYMENT BACK AND ADDS A $45 FEE.     *
      *                                                                *
      * EXCEPTION CODES  E01 DRAW OVER THE CREDIT LIMIT                *
      *                  E02 REVERSAL BIGGER THAN PAYMENTS THIS MONTH  *
      *                  E03 LOAN NO LONGER ON MASTER                  *
      *                                                                *
      * RC 0 POSTED, 4 SOME EXCEPTIONS, 12 DATE ALREADY POSTED,        *
      *    16 BAD PARM OR OPEN FAILURE                                 *
      *================================================================*
       ENVIRONMENT DIVISION.
       INPUT-OUTPUT SECTION.
       FILE-CONTROL.
           SELECT TRAN-FILE ASSIGN TO 'TRANIN'
               ORGANIZATION LINE SEQUENTIAL
               FILE STATUS IS WS-TRAN-STATUS.
           SELECT LOAN-FILE ASSIGN TO 'LOANMST'
               ORGANIZATION INDEXED
               ACCESS MODE RANDOM
               RECORD KEY LN-ID
               FILE STATUS IS WS-LOAN-STATUS.
           SELECT CTL-FILE ASSIGN TO 'CTLFILE'
               ORGANIZATION LINE SEQUENTIAL
               FILE STATUS IS WS-CTL-STATUS.
           SELECT EXC-FILE ASSIGN TO 'EXCEPT'
               ORGANIZATION LINE SEQUENTIAL.

       DATA DIVISION.
       FILE SECTION.
       FD  TRAN-FILE.
       COPY TRANREC.
       FD  LOAN-FILE.
       COPY LOANREC.
       FD  CTL-FILE.
       COPY CTLREC.
       FD  EXC-FILE.
       COPY REJREC.

       WORKING-STORAGE SECTION.
       01  WS-TRAN-STATUS              PIC X(02).
       01  WS-LOAN-STATUS              PIC X(02).
       01  WS-CTL-STATUS               PIC X(02).
       01  WS-PARM                     PIC X(40).
       01  WS-BUS-DATE                 PIC 9(08).
       01  WS-EOF                      PIC X VALUE 'N'.
           88  END-OF-TRANS                      VALUE 'Y'.
       01  WS-SAVED-CTL                PIC X(80).
       01  WS-NSF-FEE                  PIC S9(05)V99 VALUE 45.00.
       01  WS-REMAINING                PIC S9(09)V99.
       01  WS-PART                     PIC S9(09)V99.
       01  WS-EXC-CODE                 PIC X(03).
       01  WS-EXC-TEXT                 PIC X(37).
       01  WS-COUNTS.
           05  WS-READ                 PIC 9(07) VALUE 0.
           05  WS-POSTED               PIC 9(07) VALUE 0.
           05  WS-EXCEPTIONS           PIC 9(07) VALUE 0.
           05  WS-PAID-OFF             PIC 9(07) VALUE 0.
       01  WS-TOTALS.
           05  WS-TOT-PAYMENTS         PIC S9(11)V99 VALUE 0.
           05  WS-TOT-TO-FEES          PIC S9(11)V99 VALUE 0.
           05  WS-TOT-TO-INTEREST      PIC S9(11)V99 VALUE 0.
           05  WS-TOT-TO-PRINCIPAL     PIC S9(11)V99 VALUE 0.
           05  WS-TOT-UNAPPLIED        PIC S9(11)V99 VALUE 0.
           05  WS-TOT-DRAWS            PIC S9(11)V99 VALUE 0.
           05  WS-TOT-FEES             PIC S9(11)V99 VALUE 0.
           05  WS-TOT-REVERSALS        PIC S9(11)V99 VALUE 0.
           05  WS-TOT-NSF-FEES         PIC S9(11)V99 VALUE 0.
           05  WS-HARDSHIP-ON          PIC 9(07) VALUE 0.
           05  WS-HARDSHIP-OFF         PIC 9(07) VALUE 0.
       01  WS-ED-COUNT                 PIC Z,ZZZ,ZZ9.
       01  WS-ED-MONEY                 PIC ZZZ,ZZZ,ZZZ,ZZ9.99-.

       PROCEDURE DIVISION.
       0000-MAIN.
           PERFORM 1000-INIT
           PERFORM 2000-POST-ONE UNTIL END-OF-TRANS
           PERFORM 9000-FINISH
           STOP RUN.

       1000-INIT.
           ACCEPT WS-PARM FROM COMMAND-LINE
           IF WS-PARM(1:8) NOT NUMERIC
               DISPLAY 'LNPOST  BAD PARM: ' WS-PARM
               MOVE 16 TO RETURN-CODE
               STOP RUN
           END-IF
           MOVE WS-PARM(1:8) TO WS-BUS-DATE
           PERFORM 1100-CHECK-RUN-CONTROL
           OPEN INPUT TRAN-FILE
                I-O   LOAN-FILE
                OUTPUT EXC-FILE
           IF WS-TRAN-STATUS NOT = '00' OR WS-LOAN-STATUS NOT = '00'
               DISPLAY 'LNPOST  OPEN FAILED  TRANIN=' WS-TRAN-STATUS
                       ' LOANMST=' WS-LOAN-STATUS
               MOVE 16 TO RETURN-CODE
               STOP RUN
           END-IF
           DISPLAY 'LNPOST  BUSINESS DATE ' WS-BUS-DATE
           PERFORM 8000-READ-TRAN.

      *    REFUSE TO POST THE SAME BUSINESS DATE TWICE
       1100-CHECK-RUN-CONTROL.
           OPEN INPUT CTL-FILE
           IF WS-CTL-STATUS NOT = '00'
               DISPLAY 'LNPOST  CANNOT OPEN CTLFILE ' WS-CTL-STATUS
               MOVE 16 TO RETURN-CODE
               STOP RUN
           END-IF
           READ CTL-FILE
               AT END INITIALIZE CTL-REC
           END-READ
           CLOSE CTL-FILE
           IF CTL-LAST-POST-DATE >= WS-BUS-DATE
               DISPLAY 'LNPOST  *** ' WS-BUS-DATE ' ALREADY POSTED '
                       '(LAST POSTED ' CTL-LAST-POST-DATE ')'
               MOVE 12 TO RETURN-CODE
               STOP RUN
           END-IF
           MOVE CTL-REC TO WS-SAVED-CTL.

       2000-POST-ONE.
           ADD 1 TO WS-READ
           MOVE SPACES TO WS-EXC-CODE
           MOVE TR-LOAN-ID TO LN-ID
           READ LOAN-FILE
               INVALID KEY
                   MOVE 'E03' TO WS-EXC-CODE
                   MOVE 'LOAN NO LONGER ON MASTER' TO WS-EXC-TEXT
           END-READ
           IF WS-EXC-CODE = SPACES
               EVALUATE TRUE
                   WHEN TR-PAYMENT       PERFORM 3000-PAYMENT
                   WHEN TR-DRAW          PERFORM 4000-DRAW
                   WHEN TR-FEE           PERFORM 5000-FEE
                   WHEN TR-REVERSAL      PERFORM 6000-REVERSAL
                   WHEN TR-HARDSHIP-ON   PERFORM 7000-HARDSHIP-ON
                   WHEN TR-HARDSHIP-OFF  PERFORM 7100-HARDSHIP-OFF
               END-EVALUATE
           END-IF
           IF WS-EXC-CODE = SPACES
               REWRITE LOAN-REC
               ADD 1 TO WS-POSTED
           ELSE
               MOVE TRAN-REC    TO RJ-TRAN
               MOVE WS-EXC-CODE TO RJ-CODE
               MOVE WS-EXC-TEXT TO RJ-TEXT
               WRITE REJ-REC
               ADD 1 TO WS-EXCEPTIONS
           END-IF
           PERFORM 8000-READ-TRAN.

       3000-PAYMENT.
           MOVE TR-AMOUNT TO WS-REMAINING
           ADD TR-AMOUNT TO WS-TOT-PAYMENTS
      *    WATERFALL: FEES, INTEREST, PRINCIPAL, THEN UNAPPLIED
           MOVE FUNCTION MIN(WS-REMAINING LN-FEES-DUE) TO WS-PART
           SUBTRACT WS-PART FROM LN-FEES-DUE WS-REMAINING
           ADD WS-PART TO WS-TOT-TO-FEES
           MOVE FUNCTION MIN(WS-REMAINING LN-ACCRUED-INT) TO WS-PART
           SUBTRACT WS-PART FROM LN-ACCRUED-INT WS-REMAINING
           ADD WS-PART TO WS-TOT-TO-INTEREST
           MOVE FUNCTION MIN(WS-REMAINING LN-BALANCE) TO WS-PART
           SUBTRACT WS-PART FROM LN-BALANCE WS-REMAINING
           ADD WS-PART TO WS-TOT-TO-PRINCIPAL
           IF WS-REMAINING > 0
               ADD WS-REMAINING TO LN-UNAPPLIED WS-TOT-UNAPPLIED
           END-IF
      *    DELINQUENCY: CLEAR PAST DUE FIRST, THE REST IS A PREPAYMENT
           MOVE FUNCTION MIN(TR-AMOUNT LN-PAST-DUE) TO WS-PART
           SUBTRACT WS-PART FROM LN-PAST-DUE
           COMPUTE LN-PREPAID = LN-PREPAID + TR-AMOUNT - WS-PART
           ADD TR-AMOUNT TO LN-MTD-PAYMENTS
           MOVE TR-AMOUNT   TO LN-LAST-PMT-AMT
           MOVE WS-BUS-DATE TO LN-LAST-PMT-DATE
      *    PAID IN FULL: CLOSE IT (A CREDIT LINE STAYS OPEN AT ZERO)
           IF LN-BALANCE = 0 AND LN-ACCRUED-INT = 0
              AND LN-FEES-DUE = 0 AND NOT LN-IS-LOC
               MOVE 'C'   TO LN-STATUS
               MOVE 0     TO LN-PAST-DUE LN-PREPAID LN-DAYS-PAST-DUE
               MOVE 'CUR' TO LN-BUCKET
               ADD 1 TO WS-PAID-OFF
           END-IF.

       4000-DRAW.
           IF LN-BALANCE + TR-AMOUNT > LN-CREDIT-LIMIT
               MOVE 'E01' TO WS-EXC-CODE
               MOVE 'DRAW WOULD EXCEED THE CREDIT LIMIT'
                   TO WS-EXC-TEXT
           ELSE
               ADD TR-AMOUNT TO LN-BALANCE LN-MTD-DRAWS WS-TOT-DRAWS
           END-IF.

       5000-FEE.
           ADD TR-AMOUNT TO LN-FEES-DUE LN-MTD-FEES WS-TOT-FEES.

       6000-REVERSAL.
           IF TR-AMOUNT > LN-MTD-PAYMENTS
               MOVE 'E02' TO WS-EXC-CODE
               MOVE 'REVERSAL BIGGER THAN PAYMENTS IN MONTH'
                   TO WS-EXC-TEXT
           ELSE
      *        THE RETURNED PAYMENT GOES BACK ON THE BALANCE, TAKES
      *        BACK ANY PREPAYMENT IT CREATED, AND THE REST IS PAST DUE
               ADD TR-AMOUNT TO LN-BALANCE WS-TOT-REVERSALS
               SUBTRACT TR-AMOUNT FROM LN-MTD-PAYMENTS
               MOVE FUNCTION MIN(TR-AMOUNT LN-PREPAID) TO WS-PART
               SUBTRACT WS-PART FROM LN-PREPAID
               COMPUTE LN-PAST-DUE = LN-PAST-DUE + TR-AMOUNT - WS-PART
               ADD WS-NSF-FEE TO LN-FEES-DUE LN-MTD-FEES
                                 WS-TOT-NSF-FEES
           END-IF.

       7000-HARDSHIP-ON.
           IF LN-ACTIVE
               MOVE 'H' TO LN-STATUS
               ADD 1 TO WS-HARDSHIP-ON
           END-IF.

       7100-HARDSHIP-OFF.
           IF LN-HARDSHIP
               MOVE 'A' TO LN-STATUS
               ADD 1 TO WS-HARDSHIP-OFF
           END-IF.

       8000-READ-TRAN.
           READ TRAN-FILE
               AT END SET END-OF-TRANS TO TRUE
           END-READ.

       9000-FINISH.
           CLOSE TRAN-FILE LOAN-FILE EXC-FILE
           MOVE WS-SAVED-CTL TO CTL-REC
           MOVE WS-BUS-DATE  TO CTL-LAST-POST-DATE
           OPEN OUTPUT CTL-FILE
           WRITE CTL-REC
           CLOSE CTL-FILE
           DISPLAY ' '
           DISPLAY 'LNPOST  CONTROL TOTALS'
           MOVE WS-READ TO WS-ED-COUNT
           DISPLAY '  TRANSACTIONS READ ...... ' WS-ED-COUNT
           MOVE WS-POSTED TO WS-ED-COUNT
           DISPLAY '  POSTED ................. ' WS-ED-COUNT
           MOVE WS-EXCEPTIONS TO WS-ED-COUNT
           DISPLAY '  EXCEPTIONS ............. ' WS-ED-COUNT
           MOVE WS-PAID-OFF TO WS-ED-COUNT
           DISPLAY '  LOANS PAID OFF ......... ' WS-ED-COUNT
           MOVE WS-HARDSHIP-ON TO WS-ED-COUNT
           DISPLAY '  HARDSHIP STARTED ....... ' WS-ED-COUNT
           MOVE WS-HARDSHIP-OFF TO WS-ED-COUNT
           DISPLAY '  HARDSHIP ENDED ......... ' WS-ED-COUNT
           MOVE WS-TOT-PAYMENTS TO WS-ED-MONEY
           DISPLAY '  PAYMENTS ............... ' WS-ED-MONEY
           MOVE WS-TOT-TO-FEES TO WS-ED-MONEY
           DISPLAY '    TO FEES .............. ' WS-ED-MONEY
           MOVE WS-TOT-TO-INTEREST TO WS-ED-MONEY
           DISPLAY '    TO INTEREST .......... ' WS-ED-MONEY
           MOVE WS-TOT-TO-PRINCIPAL TO WS-ED-MONEY
           DISPLAY '    TO PRINCIPAL ......... ' WS-ED-MONEY
           MOVE WS-TOT-UNAPPLIED TO WS-ED-MONEY
           DISPLAY '    UNAPPLIED ............ ' WS-ED-MONEY
           MOVE WS-TOT-DRAWS TO WS-ED-MONEY
           DISPLAY '  CREDIT LINE DRAWS ...... ' WS-ED-MONEY
           MOVE WS-TOT-FEES TO WS-ED-MONEY
           DISPLAY '  FEES CHARGED ........... ' WS-ED-MONEY
           MOVE WS-TOT-REVERSALS TO WS-ED-MONEY
           DISPLAY '  PAYMENTS REVERSED ...... ' WS-ED-MONEY
           MOVE WS-TOT-NSF-FEES TO WS-ED-MONEY
           DISPLAY '  NSF FEES ............... ' WS-ED-MONEY
           IF WS-EXCEPTIONS > 0
               MOVE 4 TO RETURN-CODE
           ELSE
               MOVE 0 TO RETURN-CODE
           END-IF.
