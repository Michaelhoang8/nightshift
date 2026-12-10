       IDENTIFICATION DIVISION.
       PROGRAM-ID. LNVAL.
      *================================================================*
      * LNVAL     VALIDATE THE DAILY TRANSACTION FILE                  *
      *                                                                *
      * PARM='YYYYMMDD'  BUSINESS DATE BEING PROCESSED                 *
      *                                                                *
      * DD TRANIN   DAILY TRANSACTIONS WITH HEADER AND TRAILER         *
      * DD LOANMST  LOAN MASTER (INDEXED, READ ONLY)                   *
      * DD VALIDOUT DETAIL RECORDS THAT PASSED                         *
      * DD REJECTS  DETAIL RECORDS THAT FAILED, WITH A REASON CODE     *
      *                                                                *
      * REASON CODES                                                   *
      *   R01 LOAN NOT ON MASTER       R04 NOT FOR THIS BUSINESS DATE  *
      *   R02 UNKNOWN TRANSACTION TYPE R05 LOAN CLOSED OR WRITTEN OFF  *
      *   R03 AMOUNT NOT NUMERIC/ZERO  R06 DRAW ON A NON-CREDIT-LINE   *
      *                                                                *
      * RC  0 ALL VALID                                                *
      *     4 SOME REJECTS                                             *
      *     8 MORE THAN 5 PERCENT REJECTED (FILE LOOKS WRONG)          *
      *    16 HEADER OR TRAILER DOES NOT MATCH: DO NOT POST THIS FILE  *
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
           SELECT VALID-FILE ASSIGN TO 'VALIDOUT'
               ORGANIZATION LINE SEQUENTIAL.
           SELECT REJ-FILE ASSIGN TO 'REJECTS'
               ORGANIZATION LINE SEQUENTIAL.

       DATA DIVISION.
       FILE SECTION.
       FD  TRAN-FILE.
       COPY TRANREC.
       FD  LOAN-FILE.
       COPY LOANREC.
       FD  VALID-FILE.
       01  VALID-REC                   PIC X(80).
       FD  REJ-FILE.
       COPY REJREC.

       WORKING-STORAGE SECTION.
       01  WS-TRAN-STATUS              PIC X(02).
       01  WS-LOAN-STATUS              PIC X(02).
       01  WS-PARM                     PIC X(40).
       01  WS-BUS-DATE                 PIC 9(08).
       01  WS-EOF                      PIC X VALUE 'N'.
           88  END-OF-TRANS                      VALUE 'Y'.
       01  WS-TRAILER-SEEN             PIC X VALUE 'N'.
       01  WS-REJECT-CODE              PIC X(03).
       01  WS-REJECT-TEXT              PIC X(37).
       01  WS-COUNTS.
           05  WS-DETAILS              PIC 9(07) VALUE 0.
           05  WS-VALID                PIC 9(07) VALUE 0.
           05  WS-REJECTED             PIC 9(07) VALUE 0.
       01  WS-HASH                     PIC 9(13)V99 VALUE 0.
       01  WS-REJECT-PCT               PIC 9(03)V99 VALUE 0.
      *    REJECT COUNTS BY REASON R01..R06
       01  WS-REASONS.
           05  WS-REASON-COUNT         PIC 9(07) OCCURS 6 TIMES
                                       VALUE 0.
       01  WS-REASON-IX                PIC 9(01).
      *    VALID AMOUNTS BY TYPE
       01  WS-TYPE-TABLE.
           05  FILLER  PIC X(03) VALUE 'PMT'.
           05  FILLER  PIC X(03) VALUE 'DSB'.
           05  FILLER  PIC X(03) VALUE 'FEE'.
           05  FILLER  PIC X(03) VALUE 'REV'.
           05  FILLER  PIC X(03) VALUE 'HON'.
           05  FILLER  PIC X(03) VALUE 'HOF'.
       01  WS-TYPES REDEFINES WS-TYPE-TABLE.
           05  WS-TYPE-CODE            PIC X(03) OCCURS 6 TIMES.
       01  WS-TYPE-TOTALS.
           05  WS-TYPE-ENTRY OCCURS 6 TIMES.
               10  WS-TYPE-COUNT       PIC 9(07) VALUE 0.
               10  WS-TYPE-AMOUNT      PIC 9(11)V99 VALUE 0.
       01  WS-T                        PIC 9(01).
       01  WS-ED-COUNT                 PIC Z,ZZZ,ZZ9.
       01  WS-ED-MONEY                 PIC ZZZ,ZZZ,ZZZ,ZZ9.99.
       01  WS-ED-PCT                   PIC ZZ9.99.

       PROCEDURE DIVISION.
       0000-MAIN.
           PERFORM 1000-INIT
           PERFORM 2000-PROCESS-RECORD
               UNTIL END-OF-TRANS OR WS-TRAILER-SEEN = 'Y'
           PERFORM 3000-CHECK-TRAILER
           PERFORM 9000-FINISH
           STOP RUN.

       1000-INIT.
           ACCEPT WS-PARM FROM COMMAND-LINE
           IF WS-PARM(1:8) NOT NUMERIC
               DISPLAY 'LNVAL   BAD PARM: ' WS-PARM
               MOVE 16 TO RETURN-CODE
               STOP RUN
           END-IF
           MOVE WS-PARM(1:8) TO WS-BUS-DATE
           OPEN INPUT TRAN-FILE LOAN-FILE
                OUTPUT VALID-FILE REJ-FILE
           IF WS-TRAN-STATUS NOT = '00' OR WS-LOAN-STATUS NOT = '00'
               DISPLAY 'LNVAL   OPEN FAILED  TRANIN=' WS-TRAN-STATUS
                       ' LOANMST=' WS-LOAN-STATUS
               MOVE 16 TO RETURN-CODE
               STOP RUN
           END-IF
           DISPLAY 'LNVAL   BUSINESS DATE ' WS-BUS-DATE
           PERFORM 8000-READ-TRAN
           IF END-OF-TRANS OR NOT TR-IS-HEADER
               DISPLAY 'LNVAL   *** FIRST RECORD IS NOT A HEADER'
               PERFORM 9900-STOP-FILE
           END-IF
           IF TH-BUS-DATE NOT = WS-BUS-DATE
               DISPLAY 'LNVAL   *** HEADER DATE ' TH-BUS-DATE
                       ' IS NOT THE BUSINESS DATE'
               PERFORM 9900-STOP-FILE
           END-IF
           DISPLAY 'LNVAL   FILE FROM ' TH-SOURCE
           PERFORM 8000-READ-TRAN.

       2000-PROCESS-RECORD.
           EVALUATE TRUE
               WHEN TR-IS-TRAILER
                   MOVE 'Y' TO WS-TRAILER-SEEN
               WHEN TR-IS-DETAIL
                   PERFORM 2100-VALIDATE-DETAIL
                   PERFORM 8000-READ-TRAN
               WHEN OTHER
                   DISPLAY 'LNVAL   *** UNEXPECTED RECORD TYPE '
                           TR-REC-TYPE
                   PERFORM 9900-STOP-FILE
           END-EVALUATE.

       2100-VALIDATE-DETAIL.
           ADD 1 TO WS-DETAILS
           IF TR-AMOUNT IS NUMERIC
               ADD TR-AMOUNT TO WS-HASH
           END-IF
           MOVE SPACES TO WS-REJECT-CODE
           EVALUATE TRUE
               WHEN NOT TR-VALID-TYPE
                   MOVE 'R02' TO WS-REJECT-CODE
                   MOVE 'UNKNOWN TRANSACTION TYPE'
                       TO WS-REJECT-TEXT
               WHEN TR-AMOUNT IS NOT NUMERIC
                   MOVE 'R03' TO WS-REJECT-CODE
                   MOVE 'AMOUNT NOT NUMERIC' TO WS-REJECT-TEXT
               WHEN TR-AMOUNT = 0
                AND NOT TR-HARDSHIP-ON AND NOT TR-HARDSHIP-OFF
                   MOVE 'R03' TO WS-REJECT-CODE
                   MOVE 'AMOUNT IS ZERO' TO WS-REJECT-TEXT
               WHEN TR-EFF-DATE NOT = WS-BUS-DATE
                   MOVE 'R04' TO WS-REJECT-CODE
                   MOVE 'NOT FOR THIS BUSINESS DATE'
                       TO WS-REJECT-TEXT
               WHEN OTHER
                   PERFORM 2200-CHECK-AGAINST-MASTER
           END-EVALUATE
           IF WS-REJECT-CODE = SPACES
               MOVE TRAN-REC TO VALID-REC
               WRITE VALID-REC
               ADD 1 TO WS-VALID
               PERFORM 2300-ADD-TYPE-TOTAL
           ELSE
               MOVE TRAN-REC       TO RJ-TRAN
               MOVE WS-REJECT-CODE TO RJ-CODE
               MOVE WS-REJECT-TEXT TO RJ-TEXT
               WRITE REJ-REC
               ADD 1 TO WS-REJECTED
               MOVE WS-REJECT-CODE(3:1) TO WS-REASON-IX
               ADD 1 TO WS-REASON-COUNT(WS-REASON-IX)
           END-IF.

       2200-CHECK-AGAINST-MASTER.
           MOVE TR-LOAN-ID TO LN-ID
           READ LOAN-FILE
               INVALID KEY
                   MOVE 'R01' TO WS-REJECT-CODE
                   MOVE 'LOAN NOT ON MASTER' TO WS-REJECT-TEXT
           END-READ
           IF WS-REJECT-CODE = SPACES
               EVALUATE TRUE
                   WHEN LN-CLOSED OR LN-CHARGED-OFF
                       MOVE 'R05' TO WS-REJECT-CODE
                       MOVE 'LOAN CLOSED OR WRITTEN OFF'
                           TO WS-REJECT-TEXT
                   WHEN TR-DRAW AND NOT LN-IS-LOC
                       MOVE 'R06' TO WS-REJECT-CODE
                       MOVE 'DRAW ON A LOAN THAT IS NOT A LOC'
                           TO WS-REJECT-TEXT
               END-EVALUATE
           END-IF.

       2300-ADD-TYPE-TOTAL.
           PERFORM VARYING WS-T FROM 1 BY 1 UNTIL WS-T > 6
               IF WS-TYPE-CODE(WS-T) = TR-TYPE
                   ADD 1 TO WS-TYPE-COUNT(WS-T)
                   ADD TR-AMOUNT TO WS-TYPE-AMOUNT(WS-T)
               END-IF
           END-PERFORM.

       3000-CHECK-TRAILER.
           IF WS-TRAILER-SEEN NOT = 'Y'
               DISPLAY 'LNVAL   *** NO TRAILER RECORD'
               PERFORM 9900-STOP-FILE
           END-IF
           IF TT-COUNT NOT = WS-DETAILS OR TT-HASH NOT = WS-HASH
               DISPLAY 'LNVAL   *** TRAILER DOES NOT MATCH THE FILE'
               MOVE TT-COUNT TO WS-ED-COUNT
               DISPLAY '        TRAILER COUNT ' WS-ED-COUNT
               MOVE WS-DETAILS TO WS-ED-COUNT
               DISPLAY '        RECORDS READ  ' WS-ED-COUNT
               MOVE TT-HASH TO WS-ED-MONEY
               DISPLAY '        TRAILER HASH  ' WS-ED-MONEY
               MOVE WS-HASH TO WS-ED-MONEY
               DISPLAY '        AMOUNTS READ  ' WS-ED-MONEY
               PERFORM 9900-STOP-FILE
           END-IF.

       8000-READ-TRAN.
           READ TRAN-FILE
               AT END SET END-OF-TRANS TO TRUE
           END-READ.

       9000-FINISH.
           CLOSE TRAN-FILE LOAN-FILE VALID-FILE REJ-FILE
           DISPLAY ' '
           DISPLAY 'LNVAL   CONTROL TOTALS        COUNT'
                   '               AMOUNT'
           PERFORM VARYING WS-T FROM 1 BY 1 UNTIL WS-T > 6
               MOVE WS-TYPE-COUNT(WS-T)  TO WS-ED-COUNT
               MOVE WS-TYPE-AMOUNT(WS-T) TO WS-ED-MONEY
               DISPLAY '  VALID ' WS-TYPE-CODE(WS-T)
                       ' ............ ' WS-ED-COUNT ' ' WS-ED-MONEY
           END-PERFORM
           MOVE WS-DETAILS TO WS-ED-COUNT
           DISPLAY '  DETAIL RECORDS READ . ' WS-ED-COUNT
           MOVE WS-VALID TO WS-ED-COUNT
           DISPLAY '  PASSED .............. ' WS-ED-COUNT
           MOVE WS-REJECTED TO WS-ED-COUNT
           DISPLAY '  REJECTED ............ ' WS-ED-COUNT
           PERFORM VARYING WS-REASON-IX FROM 1 BY 1
                   UNTIL WS-REASON-IX > 6
               IF WS-REASON-COUNT(WS-REASON-IX) > 0
                   MOVE WS-REASON-COUNT(WS-REASON-IX) TO WS-ED-COUNT
                   DISPLAY '    R0' WS-REASON-IX ' ............... '
                           WS-ED-COUNT
               END-IF
           END-PERFORM
           IF WS-DETAILS > 0
               COMPUTE WS-REJECT-PCT ROUNDED =
                   WS-REJECTED * 100 / WS-DETAILS
           END-IF
           MOVE WS-REJECT-PCT TO WS-ED-PCT
           DISPLAY '  REJECT RATE (PCT) ... ' WS-ED-PCT
           EVALUATE TRUE
               WHEN WS-REJECT-PCT > 5
                   DISPLAY 'LNVAL   *** REJECT RATE OVER 5 PERCENT'
                   MOVE 8 TO RETURN-CODE
               WHEN WS-REJECTED > 0
                   MOVE 4 TO RETURN-CODE
               WHEN OTHER
                   MOVE 0 TO RETURN-CODE
           END-EVALUATE.

      *    THE FILE ITSELF CANNOT BE TRUSTED: STOP WITH RC 16
       9900-STOP-FILE.
           CLOSE TRAN-FILE LOAN-FILE VALID-FILE REJ-FILE
           DISPLAY 'LNVAL   *** FILE NOT ACCEPTED, NOTHING WILL POST'
           MOVE 16 TO RETURN-CODE
           STOP RUN.
