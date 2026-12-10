       IDENTIFICATION DIVISION.
       PROGRAM-ID. LNSTMT.
      *================================================================*
      * LNSTMT    MONTH-END LOAN STATEMENTS                            *
      *                                                                *
      * PARM='YYYYMMDD'  BUSINESS DATE. ON ANY DAY THAT IS NOT THE     *
      *                  LAST DAY OF THE MONTH THE STEP ENDS RC 0      *
      *                                                                *
      * DD LOANMST  LOAN MASTER (INDEXED, UPDATED: MONTH-TO-DATE       *
      *             FIGURES ARE RESET AFTER EACH STATEMENT PRINTS)     *
      * DD CTLFILE  RUN CONTROL RECORD                                 *
      * DD STMTS    PRINT FILE, 132 COLUMNS, ASA CARRIAGE CONTROL      *
      * DD STEPLIB  LOAD LIBRARY HOLDING DTUTIL                        *
      *                                                                *
      * EVERY STATEMENT PROVES ITSELF: OPENING AMOUNT OWING + DRAWS +  *
      * INTEREST + FEES - PAYMENTS MUST EQUAL THE CLOSING AMOUNT.      *
      *                                                                *
      * RC 0 OK, 8 A STATEMENT IS OUT OF BALANCE, 12 ALREADY PRINTED,  *
      *    16 BAD PARM OR OPEN FAILURE                                 *
      *================================================================*
       ENVIRONMENT DIVISION.
       INPUT-OUTPUT SECTION.
       FILE-CONTROL.
           SELECT LOAN-FILE ASSIGN TO 'LOANMST'
               ORGANIZATION INDEXED
               ACCESS MODE SEQUENTIAL
               RECORD KEY LN-ID
               FILE STATUS IS WS-LOAN-STATUS.
           SELECT CTL-FILE ASSIGN TO 'CTLFILE'
               ORGANIZATION LINE SEQUENTIAL
               FILE STATUS IS WS-CTL-STATUS.
           SELECT PRINT-FILE ASSIGN TO 'STMTS'
               ORGANIZATION LINE SEQUENTIAL.

       DATA DIVISION.
       FILE SECTION.
       FD  LOAN-FILE.
       COPY LOANREC.
       FD  CTL-FILE.
       COPY CTLREC.
       FD  PRINT-FILE.
       01  PRINT-LINE.
           05  PL-ASA                  PIC X(01).
           05  PL-TEXT                 PIC X(132).

       WORKING-STORAGE SECTION.
       01  WS-LOAN-STATUS              PIC X(02).
       01  WS-CTL-STATUS               PIC X(02).
       01  WS-PARM                     PIC X(40).
       01  WS-BUS-DATE                 PIC 9(08).
       01  WS-BUS-DATE-R REDEFINES WS-BUS-DATE.
           05  WS-BD-YYYY              PIC 9(04).
           05  WS-BD-MM                PIC 9(02).
           05  WS-BD-DD                PIC 9(02).
       01  WS-SAVED-CTL                PIC X(80).
       01  WS-EOF                      PIC X VALUE 'N'.
           88  END-OF-MASTER                     VALUE 'Y'.
       01  WS-PAGE                     PIC 9(05) VALUE 0.
       01  WS-PRINTED                  PIC 9(07) VALUE 0.
       01  WS-OUT-OF-BALANCE           PIC 9(07) VALUE 0.
       01  WS-CLOSING                  PIC S9(09)V99.
       01  WS-EXPECTED                 PIC S9(09)V99.
       01  WS-NEXT-AMT                 PIC S9(09)V99.
       01  WS-RATE-PCT                 PIC 9(02)V9(03).
       01  WS-TOT-OWING                PIC S9(13)V99 VALUE 0.
       01  WS-DATE-ED.
           05  WS-DE-YYYY              PIC 9(04).
           05  FILLER                  PIC X VALUE '-'.
           05  WS-DE-MM                PIC 9(02).
           05  FILLER                  PIC X VALUE '-'.
           05  WS-DE-DD                PIC 9(02).
       01  WS-ANY-DATE                 PIC 9(08).
       01  WS-ANY-DATE-R REDEFINES WS-ANY-DATE.
           05  WS-AD-YYYY              PIC 9(04).
           05  WS-AD-MM                PIC 9(02).
           05  WS-AD-DD                PIC 9(02).
       01  WS-STMT-DATE-ED             PIC X(10).
       01  WS-PRODUCT-NAME             PIC X(20).
       01  WS-STATUS-TEXT              PIC X(28).

       01  HDR-1.
           05  FILLER  PIC X(30) VALUE 'HARBOURLINE CREDIT UNION'.
           05  FILLER  PIC X(32) VALUE 'LOAN STATEMENT'.
           05  FILLER  PIC X(15) VALUE 'STATEMENT DATE '.
           05  H1-DATE PIC X(10).
           05  FILLER  PIC X(08) VALUE '   PAGE '.
           05  H1-PAGE PIC ZZZZ9.
       01  HDR-2.
           05  FILLER  PIC X(09) VALUE 'MEMBER  '.
           05  H2-MEMBER-ID    PIC X(08).
           05  FILLER          PIC X(02) VALUE SPACES.
           05  H2-NAME         PIC X(30).
           05  FILLER          PIC X(07) VALUE 'LOAN  '.
           05  H2-LOAN-ID      PIC X(10).
           05  FILLER          PIC X(02) VALUE SPACES.
           05  H2-PRODUCT      PIC X(20).
           05  FILLER          PIC X(06) VALUE 'RATE  '.
           05  H2-RATE         PIC Z9.999.
           05  FILLER          PIC X(01) VALUE '%'.
       01  DTL-LINE.
           05  FILLER          PIC X(03) VALUE SPACES.
           05  DL-LABEL        PIC X(32).
           05  DL-AMOUNT       PIC ZZZ,ZZZ,ZZ9.99-.
       01  STATUS-LINE.
           05  FILLER          PIC X(03) VALUE SPACES.
           05  FILLER          PIC X(15) VALUE 'PAST DUE      '.
           05  SL-PAST-DUE     PIC ZZZ,ZZZ,ZZ9.99.
           05  FILLER          PIC X(19) VALUE '    DAYS PAST DUE '.
           05  SL-DPD          PIC ZZZ9.
           05  FILLER          PIC X(12) VALUE '    STATUS '.
           05  SL-STATUS       PIC X(28).
       01  NEXT-LINE.
           05  FILLER          PIC X(03) VALUE SPACES.
           05  FILLER          PIC X(15) VALUE 'NEXT PAYMENT  '.
           05  NL-AMOUNT       PIC ZZZ,ZZZ,ZZ9.99.
           05  FILLER          PIC X(09) VALUE '    DUE '.
           05  NL-DATE         PIC X(10).
           05  FILLER          PIC X(16) VALUE '    PREPAID   '.
           05  NL-PREPAID      PIC ZZZ,ZZ9.99.
       01  OOB-LINE.
           05  FILLER          PIC X(03) VALUE SPACES.
           05  FILLER          PIC X(40)
               VALUE '*** OUT OF BALANCE, EXPECTED CLOSING '.
           05  OL-EXPECTED     PIC ZZZ,ZZZ,ZZ9.99-.
       01  WS-ED-COUNT                 PIC Z,ZZZ,ZZ9.
       01  WS-ED-MONEY                 PIC ZZZ,ZZZ,ZZZ,ZZ9.99-.
       COPY DTPARM.

       PROCEDURE DIVISION.
       0000-MAIN.
           PERFORM 1000-INIT
           PERFORM 2000-ONE-LOAN UNTIL END-OF-MASTER
           PERFORM 9000-FINISH
           STOP RUN.

       1000-INIT.
           ACCEPT WS-PARM FROM COMMAND-LINE
           IF WS-PARM(1:8) NOT NUMERIC
               DISPLAY 'LNSTMT  BAD PARM: ' WS-PARM
               MOVE 16 TO RETURN-CODE
               STOP RUN
           END-IF
           MOVE WS-PARM(1:8) TO WS-BUS-DATE
           MOVE 'MEND'      TO DT-FUNCTION
           MOVE WS-BUS-DATE TO DT-DATE-1
           CALL 'DTUTIL' USING DT-PARM
           IF DT-RESULT-FLAG NOT = 'Y'
               DISPLAY 'LNSTMT  ' WS-BUS-DATE ' IS NOT A MONTH END, '
                       'NO STATEMENTS TONIGHT'
               OPEN OUTPUT PRINT-FILE
               CLOSE PRINT-FILE
               MOVE 0 TO RETURN-CODE
               STOP RUN
           END-IF
           OPEN INPUT CTL-FILE
           IF WS-CTL-STATUS NOT = '00'
               DISPLAY 'LNSTMT  CANNOT OPEN CTLFILE ' WS-CTL-STATUS
               MOVE 16 TO RETURN-CODE
               STOP RUN
           END-IF
           READ CTL-FILE
               AT END INITIALIZE CTL-REC
           END-READ
           CLOSE CTL-FILE
           IF CTL-LAST-STMT-DATE >= WS-BUS-DATE
               DISPLAY 'LNSTMT  *** STATEMENTS FOR ' WS-BUS-DATE
                       ' ALREADY PRINTED'
               MOVE 12 TO RETURN-CODE
               STOP RUN
           END-IF
           MOVE CTL-REC TO WS-SAVED-CTL
           OPEN I-O LOAN-FILE
                OUTPUT PRINT-FILE
           IF WS-LOAN-STATUS NOT = '00'
               DISPLAY 'LNSTMT  OPEN FAILED  LOANMST=' WS-LOAN-STATUS
               MOVE 16 TO RETURN-CODE
               STOP RUN
           END-IF
           MOVE WS-BUS-DATE TO WS-ANY-DATE
           PERFORM 8100-EDIT-DATE
           MOVE WS-DATE-ED TO WS-STMT-DATE-ED
           DISPLAY 'LNSTMT  PRINTING STATEMENTS FOR ' WS-STMT-DATE-ED
           PERFORM 8000-READ-NEXT.

       2000-ONE-LOAN.
           IF LN-OPEN
              OR LN-MTD-PAYMENTS NOT = 0 OR LN-MTD-INTEREST NOT = 0
              OR LN-MTD-FEES NOT = 0 OR LN-MTD-DRAWS NOT = 0
               PERFORM 3000-PRINT-STATEMENT
               MOVE WS-CLOSING TO LN-OPEN-BAL
               MOVE 0 TO LN-MTD-PAYMENTS LN-MTD-INTEREST
                         LN-MTD-FEES LN-MTD-DRAWS
               REWRITE LOAN-REC
           END-IF
           PERFORM 8000-READ-NEXT.

       3000-PRINT-STATEMENT.
           ADD 1 TO WS-PAGE WS-PRINTED
           COMPUTE WS-CLOSING = LN-BALANCE + LN-ACCRUED-INT
                              + LN-FEES-DUE - LN-UNAPPLIED
           COMPUTE WS-EXPECTED = LN-OPEN-BAL + LN-MTD-DRAWS
                               + LN-MTD-INTEREST + LN-MTD-FEES
                               - LN-MTD-PAYMENTS
           ADD WS-CLOSING TO WS-TOT-OWING
           PERFORM 3100-DESCRIBE-LOAN
      *    PAGE HEADER
           MOVE WS-STMT-DATE-ED TO H1-DATE
           MOVE WS-PAGE         TO H1-PAGE
           MOVE '1' TO PL-ASA
           MOVE HDR-1 TO PL-TEXT
           WRITE PRINT-LINE
           MOVE LN-MEMBER-ID   TO H2-MEMBER-ID
           MOVE LN-MEMBER-NAME TO H2-NAME
           MOVE LN-ID          TO H2-LOAN-ID
           MOVE WS-PRODUCT-NAME TO H2-PRODUCT
           COMPUTE WS-RATE-PCT = LN-RATE * 100
           MOVE WS-RATE-PCT    TO H2-RATE
           MOVE '0' TO PL-ASA
           MOVE HDR-2 TO PL-TEXT
           WRITE PRINT-LINE
      *    ACCOUNT ACTIVITY
           MOVE 'OPENING AMOUNT OWING ..........' TO DL-LABEL
           MOVE LN-OPEN-BAL TO DL-AMOUNT
           MOVE '0' TO PL-ASA
           PERFORM 3200-WRITE-DETAIL
           MOVE 'PAYMENTS RECEIVED .............' TO DL-LABEL
           COMPUTE DL-AMOUNT = 0 - LN-MTD-PAYMENTS
           PERFORM 3200-WRITE-DETAIL
           MOVE 'CREDIT LINE ADVANCES ..........' TO DL-LABEL
           MOVE LN-MTD-DRAWS TO DL-AMOUNT
           PERFORM 3200-WRITE-DETAIL
           MOVE 'INTEREST CHARGED ..............' TO DL-LABEL
           MOVE LN-MTD-INTEREST TO DL-AMOUNT
           PERFORM 3200-WRITE-DETAIL
           MOVE 'FEES CHARGED ..................' TO DL-LABEL
           MOVE LN-MTD-FEES TO DL-AMOUNT
           PERFORM 3200-WRITE-DETAIL
           MOVE 'CLOSING AMOUNT OWING ..........' TO DL-LABEL
           MOVE WS-CLOSING TO DL-AMOUNT
           MOVE '0' TO PL-ASA
           PERFORM 3200-WRITE-DETAIL
      *    DELINQUENCY AND NEXT PAYMENT
           MOVE LN-PAST-DUE      TO SL-PAST-DUE
           MOVE LN-DAYS-PAST-DUE TO SL-DPD
           MOVE WS-STATUS-TEXT   TO SL-STATUS
           MOVE '0' TO PL-ASA
           MOVE STATUS-LINE TO PL-TEXT
           WRITE PRINT-LINE
           IF LN-OPEN
               MOVE LN-NEXT-DUE TO WS-ANY-DATE
               PERFORM 8100-EDIT-DATE
               MOVE WS-DATE-ED TO NL-DATE
               MOVE WS-NEXT-AMT TO NL-AMOUNT
               MOVE LN-PREPAID  TO NL-PREPAID
               MOVE ' ' TO PL-ASA
               MOVE NEXT-LINE TO PL-TEXT
               WRITE PRINT-LINE
           END-IF
           IF WS-CLOSING NOT = WS-EXPECTED
               ADD 1 TO WS-OUT-OF-BALANCE
               MOVE WS-EXPECTED TO OL-EXPECTED
               MOVE '0' TO PL-ASA
               MOVE OOB-LINE TO PL-TEXT
               WRITE PRINT-LINE
               DISPLAY 'LNSTMT  *** OUT OF BALANCE ' LN-ID
           END-IF.

       3100-DESCRIBE-LOAN.
           EVALUATE TRUE
               WHEN LN-IS-AUTO      MOVE 'AUTO LOAN'     TO
                                         WS-PRODUCT-NAME
               WHEN LN-IS-MORTGAGE  MOVE 'MORTGAGE'      TO
                                         WS-PRODUCT-NAME
               WHEN LN-IS-PERSONAL  MOVE 'PERSONAL LOAN' TO
                                         WS-PRODUCT-NAME
               WHEN LN-IS-LOC       MOVE 'LINE OF CREDIT' TO
                                         WS-PRODUCT-NAME
               WHEN OTHER           MOVE LN-PRODUCT TO
                                         WS-PRODUCT-NAME
           END-EVALUATE
           EVALUATE TRUE
               WHEN LN-CLOSED       MOVE 'PAID IN FULL' TO
                                         WS-STATUS-TEXT
               WHEN LN-CHARGED-OFF  MOVE 'WRITTEN OFF, CALL US' TO
                                         WS-STATUS-TEXT
               WHEN LN-HARDSHIP     MOVE 'HARDSHIP ARRANGEMENT' TO
                                         WS-STATUS-TEXT
               WHEN LN-BUCKET = 'CUR'
                                    MOVE 'CURRENT' TO WS-STATUS-TEXT
               WHEN LN-BUCKET = 'D01'
                                    MOVE 'PAYMENT LATE' TO
                                         WS-STATUS-TEXT
               WHEN OTHER           MOVE 'SERIOUSLY PAST DUE' TO
                                         WS-STATUS-TEXT
           END-EVALUATE
           IF LN-IS-LOC
               COMPUTE WS-NEXT-AMT ROUNDED = LN-BALANCE * 0.03
               IF WS-NEXT-AMT < 25
                   MOVE 25 TO WS-NEXT-AMT
               END-IF
           ELSE
               MOVE LN-INSTALLMENT TO WS-NEXT-AMT
           END-IF
           IF LN-HARDSHIP
               MOVE 0 TO WS-NEXT-AMT
           END-IF
           ADD LN-PAST-DUE TO WS-NEXT-AMT
           IF WS-NEXT-AMT > WS-CLOSING
               MOVE WS-CLOSING TO WS-NEXT-AMT
           END-IF
           IF WS-NEXT-AMT < 0
               MOVE 0 TO WS-NEXT-AMT
           END-IF.

       3200-WRITE-DETAIL.
           MOVE DTL-LINE TO PL-TEXT
           WRITE PRINT-LINE
           MOVE ' ' TO PL-ASA.

       8000-READ-NEXT.
           READ LOAN-FILE NEXT RECORD
               AT END SET END-OF-MASTER TO TRUE
           END-READ.

       8100-EDIT-DATE.
           MOVE WS-AD-YYYY TO WS-DE-YYYY
           MOVE WS-AD-MM   TO WS-DE-MM
           MOVE WS-AD-DD   TO WS-DE-DD.

       9000-FINISH.
           CLOSE LOAN-FILE PRINT-FILE
           MOVE WS-SAVED-CTL TO CTL-REC
           MOVE WS-BUS-DATE  TO CTL-LAST-STMT-DATE
           OPEN OUTPUT CTL-FILE
           WRITE CTL-REC
           CLOSE CTL-FILE
           DISPLAY ' '
           DISPLAY 'LNSTMT  CONTROL TOTALS'
           MOVE WS-PRINTED TO WS-ED-COUNT
           DISPLAY '  STATEMENTS PRINTED ..... ' WS-ED-COUNT
           MOVE WS-OUT-OF-BALANCE TO WS-ED-COUNT
           DISPLAY '  OUT OF BALANCE ......... ' WS-ED-COUNT
           MOVE WS-TOT-OWING TO WS-ED-MONEY
           DISPLAY '  TOTAL AMOUNT OWING ..... ' WS-ED-MONEY
           IF WS-OUT-OF-BALANCE > 0
               MOVE 8 TO RETURN-CODE
           ELSE
               MOVE 0 TO RETURN-CODE
           END-IF.
