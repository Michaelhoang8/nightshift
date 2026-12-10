       IDENTIFICATION DIVISION.
       PROGRAM-ID. LNFIX.
      *================================================================*
      * LNFIX     CORRECT ONE FIELD ON ONE LOAN, WITH AN AUDIT TRAIL   *
      *                                                                *
      * DD SYSIN    ONE CONTROL STATEMENT PER LINE, FOR EXAMPLE        *
      *               KEY=CU00012345 FIELD=RATE VALUE=0.06750          *
      *               KEY=CU00012345 FIELD=STATUS VALUE=A              *
      * DD LOANMST  LOAN MASTER (INDEXED, UPDATED)                     *
      *                                                                *
      * EVERY CHANGE IS LISTED WITH ITS BEFORE AND AFTER VALUE         *
      *                                                                *
      * RC 0 ALL APPLIED, 8 A LOAN WAS NOT FOUND, 12 BAD STATEMENT     *
      *================================================================*
       ENVIRONMENT DIVISION.
       INPUT-OUTPUT SECTION.
       FILE-CONTROL.
           SELECT CARD-FILE ASSIGN TO 'SYSIN'
               ORGANIZATION LINE SEQUENTIAL.
           SELECT LOAN-FILE ASSIGN TO 'LOANMST'
               ORGANIZATION INDEXED
               ACCESS MODE RANDOM
               RECORD KEY LN-ID
               FILE STATUS IS WS-LOAN-STATUS.

       DATA DIVISION.
       FILE SECTION.
       FD  CARD-FILE.
       01  CARD                        PIC X(80).
       FD  LOAN-FILE.
       COPY LOANREC.

       WORKING-STORAGE SECTION.
       01  WS-LOAN-STATUS              PIC X(02).
       01  WS-EOF                      PIC X VALUE 'N'.
           88  END-OF-CARDS                      VALUE 'Y'.
       01  WS-PART                     PIC X(40) OCCURS 3 TIMES.
       01  WS-KEY                      PIC X(10).
       01  WS-FIELD                    PIC X(10).
       01  WS-VALUE                    PIC X(20).
       01  WS-RATE-IN                  PIC 9V9(05).
       01  WS-RATE-X REDEFINES WS-RATE-IN PIC X(06).
       01  WS-BEFORE                   PIC X(20).
       01  WS-WORST-RC                 PIC 9(02) VALUE 0.
       01  WS-APPLIED                  PIC 9(05) VALUE 0.

       PROCEDURE DIVISION.
       0000-MAIN.
           OPEN INPUT CARD-FILE I-O LOAN-FILE
           IF WS-LOAN-STATUS NOT = '00'
               DISPLAY 'LNFIX   OPEN FAILED  LOANMST=' WS-LOAN-STATUS
               MOVE 16 TO RETURN-CODE
               STOP RUN
           END-IF
           PERFORM UNTIL END-OF-CARDS
               READ CARD-FILE
                   AT END SET END-OF-CARDS TO TRUE
                   NOT AT END PERFORM 2000-ONE-CARD
               END-READ
           END-PERFORM
           CLOSE CARD-FILE LOAN-FILE
           DISPLAY 'LNFIX   CHANGES APPLIED ' WS-APPLIED
           MOVE WS-WORST-RC TO RETURN-CODE
           STOP RUN.

       2000-ONE-CARD.
           IF CARD(1:1) = '*' OR CARD = SPACES
               EXIT PARAGRAPH
           END-IF
           DISPLAY 'LNFIX   ' CARD
           MOVE SPACES TO WS-PART(1) WS-PART(2) WS-PART(3)
           UNSTRING CARD DELIMITED BY ALL SPACES
               INTO WS-PART(1) WS-PART(2) WS-PART(3)
           END-UNSTRING
           IF WS-PART(1)(1:4) NOT = 'KEY=' OR
              WS-PART(2)(1:6) NOT = 'FIELD=' OR
              WS-PART(3)(1:6) NOT = 'VALUE='
               DISPLAY 'LNFIX   *** STATEMENT NOT UNDERSTOOD'
               MOVE 12 TO WS-WORST-RC
               EXIT PARAGRAPH
           END-IF
           MOVE WS-PART(1)(5:10) TO WS-KEY
           MOVE WS-PART(2)(7:10) TO WS-FIELD
           MOVE WS-PART(3)(7:20) TO WS-VALUE
           MOVE WS-KEY TO LN-ID
           READ LOAN-FILE
               INVALID KEY
                   DISPLAY 'LNFIX   *** LOAN ' WS-KEY ' NOT FOUND'
                   IF WS-WORST-RC < 8
                       MOVE 8 TO WS-WORST-RC
                   END-IF
                   EXIT PARAGRAPH
           END-READ
           EVALUATE WS-FIELD
               WHEN 'RATE'
                   MOVE WS-VALUE(1:1) TO WS-RATE-X(1:1)
                   MOVE WS-VALUE(3:5) TO WS-RATE-X(2:5)
                   IF WS-VALUE(2:1) NOT = '.' OR
                      WS-RATE-IN NOT NUMERIC
                       DISPLAY 'LNFIX   *** RATE MUST LOOK LIKE 0.06750'
                       MOVE 12 TO WS-WORST-RC
                       EXIT PARAGRAPH
                   END-IF
                   MOVE LN-TERMS(1:6) TO WS-BEFORE
                   MOVE WS-RATE-IN TO LN-RATE
               WHEN 'STATUS'
                   IF WS-VALUE(1:1) NOT = 'A' AND NOT = 'H'
                      AND NOT = 'C' AND NOT = 'W'
                       DISPLAY 'LNFIX   *** STATUS MUST BE A H C OR W'
                       MOVE 12 TO WS-WORST-RC
                       EXIT PARAGRAPH
                   END-IF
                   MOVE LN-STATUS TO WS-BEFORE
                   MOVE WS-VALUE(1:1) TO LN-STATUS
               WHEN OTHER
                   DISPLAY 'LNFIX   *** FIELD ' WS-FIELD
                           ' CANNOT BE CHANGED HERE'
                   MOVE 12 TO WS-WORST-RC
                   EXIT PARAGRAPH
           END-EVALUATE
           REWRITE LOAN-REC
           ADD 1 TO WS-APPLIED
           DISPLAY 'LNFIX   AUDIT  LOAN ' WS-KEY '  ' WS-FIELD
                   '  BEFORE "' WS-BEFORE '"  AFTER "'
                   FUNCTION TRIM(WS-VALUE) '"'.
