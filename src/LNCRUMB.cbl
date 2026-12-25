       IDENTIFICATION DIVISION.
       PROGRAM-ID. LNCRUMB.
      *================================================================*
      * LNCRUMB   WHERE DO THE FRACTIONS OF A CENT GO?                 *
      *                                                                *
      * WORKS OUT A YEAR OF NIGHTLY INTEREST ON EVERY LOAN FIVE WAYS   *
      * AND PRINTS THE TOTALS. THE ONLY THING THAT CHANGES BETWEEN     *
      * THEM IS THE WORD ROUNDED.                                      *
      *                                                                *
      * DD LOANCSV  AMOUNT,RATE,MONTHS,PAYMENT WITH A HEADING LINE     *
      *                                                                *
      * FAIR     KEEPS EVERY FRACTION, ROUNDS ONCE AT MONTH END. THE   *
      *          PAYMENTS FOLLOW THIS ONE, SO ALL FIVE SEE THE SAME    *
      *          BALANCE EVERY NIGHT.                                  *
      * NEAREST  ROUNDED, WHAT LNACCR DOES                             *
      * EVEN     A DEAD HALF GOES TO THE EVEN CENT                     *
      * DOWN     NO ROUNDED AT ALL: COBOL DROPS THE FRACTION           *
      * UP       ALWAYS TO THE NEXT CENT                               *
      *                                                                *
      * RC 0 DONE, 16 CANNOT OPEN THE FILE                             *
      *================================================================*
       ENVIRONMENT DIVISION.
       INPUT-OUTPUT SECTION.
       FILE-CONTROL.
           SELECT CSV-FILE ASSIGN TO 'LOANCSV'
               ORGANIZATION LINE SEQUENTIAL
               FILE STATUS IS WS-STATUS.

       DATA DIVISION.
       FILE SECTION.
       FD  CSV-FILE.
       01  CSV-REC                     PIC X(80).

       WORKING-STORAGE SECTION.
       01  WS-STATUS                   PIC X(02).
       01  WS-EOF                      PIC X VALUE 'N'.
           88  END-OF-FILE                       VALUE 'Y'.
       01  WS-FIELDS.
           05  WS-F-AMOUNT             PIC X(12).
           05  WS-F-RATE               PIC X(12).
           05  WS-F-MONTHS             PIC X(12).
           05  WS-F-PAYMENT            PIC X(12).
       01  WS-OWED                     PIC S9(09)V99 COMP-3.
       01  WS-RATE                     PIC S9(03)V99 COMP-3.
       01  WS-PAYMENT                  PIC S9(09)V99 COMP-3.
       01  WS-NIGHT                    PIC S9(07)V99 COMP-3.
       01  WS-MONTH                    PIC S9(07)V99 COMP-3.
       01  WS-LOANS                    PIC 9(07) COMP-3 VALUE 0.
       01  WS-T-FAIR                   PIC S9(11)V99 COMP-3 VALUE 0.
       01  WS-T-NEAREST                PIC S9(11)V99 COMP-3 VALUE 0.
       01  WS-T-EVEN                   PIC S9(11)V99 COMP-3 VALUE 0.
       01  WS-T-DOWN                   PIC S9(11)V99 COMP-3 VALUE 0.
       01  WS-T-UP                     PIC S9(11)V99 COMP-3 VALUE 0.
       01  WS-ED-COUNT                 PIC ZZZZZZ9.
       01  WS-ED-MONEY                 PIC ZZZZZZZZZZ9.99-.

       PROCEDURE DIVISION.
       0000-MAIN.
           OPEN INPUT CSV-FILE
           IF WS-STATUS NOT = '00'
               DISPLAY 'LNCRUMB  OPEN FAILED  LOANCSV=' WS-STATUS
               MOVE 16 TO RETURN-CODE
               STOP RUN
           END-IF
           PERFORM 8000-READ-NEXT
           PERFORM 8000-READ-NEXT
           PERFORM 2000-ONE-LOAN UNTIL END-OF-FILE
           CLOSE CSV-FILE
           PERFORM 9000-REPORT
           STOP RUN.

       2000-ONE-LOAN.
           UNSTRING CSV-REC DELIMITED BY ',' OR ALL SPACES
               INTO WS-F-AMOUNT WS-F-RATE WS-F-MONTHS WS-F-PAYMENT
           END-UNSTRING
           COMPUTE WS-OWED = FUNCTION NUMVAL(WS-F-AMOUNT)
           COMPUTE WS-RATE = FUNCTION NUMVAL(WS-F-RATE)
           COMPUTE WS-PAYMENT = FUNCTION NUMVAL(WS-F-PAYMENT)
           ADD 1 TO WS-LOANS
           PERFORM 2100-ONE-MONTH 12 TIMES
           PERFORM 8000-READ-NEXT.

      *    THE BALANCE DOES NOT CHANGE DURING A MONTH, SO ONE NIGHT'S
      *    INTEREST IS THE SAME THIRTY TIMES OVER
       2100-ONE-MONTH.
           IF WS-OWED > 0
               COMPUTE WS-MONTH ROUNDED =
                   WS-OWED * WS-RATE * 30 / 36500
               ADD WS-MONTH TO WS-T-FAIR

               COMPUTE WS-NIGHT ROUNDED = WS-OWED * WS-RATE / 36500
               COMPUTE WS-T-NEAREST = WS-T-NEAREST + WS-NIGHT * 30

               COMPUTE WS-NIGHT ROUNDED MODE IS NEAREST-EVEN =
                   WS-OWED * WS-RATE / 36500
               COMPUTE WS-T-EVEN = WS-T-EVEN + WS-NIGHT * 30

               COMPUTE WS-NIGHT = WS-OWED * WS-RATE / 36500
               COMPUTE WS-T-DOWN = WS-T-DOWN + WS-NIGHT * 30

               COMPUTE WS-NIGHT ROUNDED MODE IS AWAY-FROM-ZERO =
                   WS-OWED * WS-RATE / 36500
               COMPUTE WS-T-UP = WS-T-UP + WS-NIGHT * 30

               COMPUTE WS-OWED = WS-OWED + WS-MONTH - WS-PAYMENT
           END-IF.

       8000-READ-NEXT.
           READ CSV-FILE
               AT END SET END-OF-FILE TO TRUE
           END-READ.

       9000-REPORT.
           MOVE WS-LOANS TO WS-ED-COUNT
           DISPLAY 'LOANS   ' WS-ED-COUNT
           MOVE WS-T-FAIR TO WS-ED-MONEY
           DISPLAY 'FAIR    ' WS-ED-MONEY
           MOVE WS-T-NEAREST TO WS-ED-MONEY
           DISPLAY 'NEAREST ' WS-ED-MONEY
           MOVE WS-T-EVEN TO WS-ED-MONEY
           DISPLAY 'EVEN    ' WS-ED-MONEY
           MOVE WS-T-DOWN TO WS-ED-MONEY
           DISPLAY 'DOWN    ' WS-ED-MONEY
           MOVE WS-T-UP TO WS-ED-MONEY
           DISPLAY 'UP      ' WS-ED-MONEY.
