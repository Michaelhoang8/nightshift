       IDENTIFICATION DIVISION.
       PROGRAM-ID. LNXTRT.
      *================================================================*
      * LNXTRT    COLLECTIONS EXTRACT FOR THE CRM                      *
      *                                                                *
      * PARM='YYYYMMDD'  BUSINESS DATE (WRITTEN ON EVERY ROW)          *
      *                                                                *
      * DD LOANMST  LOAN MASTER (INDEXED, READ ONLY)                   *
      * DD EXTRACT  CSV, ONE ROW PER LOAN THAT NEEDS ATTENTION:        *
      *             PAST DUE, ON HARDSHIP OR WRITTEN OFF               *
      *                                                                *
      * RC 0 OK, 16 BAD PARM OR OPEN FAILURE                           *
      *================================================================*
       ENVIRONMENT DIVISION.
       INPUT-OUTPUT SECTION.
       FILE-CONTROL.
           SELECT LOAN-FILE ASSIGN TO 'LOANMST'
               ORGANIZATION INDEXED
               ACCESS MODE SEQUENTIAL
               RECORD KEY LN-ID
               FILE STATUS IS WS-LOAN-STATUS.
           SELECT CSV-FILE ASSIGN TO 'EXTRACT'
               ORGANIZATION LINE SEQUENTIAL.

       DATA DIVISION.
       FILE SECTION.
       FD  LOAN-FILE.
       COPY LOANREC.
       FD  CSV-FILE.
       01  CSV-LINE                    PIC X(250).

       WORKING-STORAGE SECTION.
       01  WS-LOAN-STATUS              PIC X(02).
       01  WS-PARM                     PIC X(40).
       01  WS-BUS-DATE                 PIC 9(08).
       01  WS-EOF                      PIC X VALUE 'N'.
           88  END-OF-MASTER                     VALUE 'Y'.
       01  WS-WRITTEN                  PIC 9(07) VALUE 0.
       01  WS-TOT-PAST-DUE             PIC S9(13)V99 VALUE 0.
       01  WS-PTR                      PIC 9(03).
       01  ED-BAL                      PIC -(9)9.99.
       01  ED-PD                       PIC -(9)9.99.
       01  ED-LPA                      PIC -(7)9.99.
       01  ED-DPD                      PIC Z(3)9.
       01  WS-ED-COUNT                 PIC Z,ZZZ,ZZ9.
       01  WS-ED-MONEY                 PIC ZZZ,ZZZ,ZZZ,ZZ9.99-.

       PROCEDURE DIVISION.
       0000-MAIN.
           ACCEPT WS-PARM FROM COMMAND-LINE
           IF WS-PARM(1:8) NOT NUMERIC
               DISPLAY 'LNXTRT  BAD PARM: ' WS-PARM
               MOVE 16 TO RETURN-CODE
               STOP RUN
           END-IF
           MOVE WS-PARM(1:8) TO WS-BUS-DATE
           OPEN INPUT LOAN-FILE OUTPUT CSV-FILE
           IF WS-LOAN-STATUS NOT = '00'
               DISPLAY 'LNXTRT  OPEN FAILED  LOANMST=' WS-LOAN-STATUS
               MOVE 16 TO RETURN-CODE
               STOP RUN
           END-IF
           MOVE 'loan_id,member_id,member_name,product,status,'
             & 'balance,past_due,days_past_due,bucket,next_due,'
             & 'last_payment_date,last_payment_amount,business_date'
               TO CSV-LINE
           WRITE CSV-LINE
           PERFORM 8000-READ-NEXT
           PERFORM UNTIL END-OF-MASTER
               IF LN-HARDSHIP OR LN-CHARGED-OFF
                  OR (LN-ACTIVE AND NOT LN-CURRENT)
                   PERFORM 2000-WRITE-ROW
               END-IF
               PERFORM 8000-READ-NEXT
           END-PERFORM
           CLOSE LOAN-FILE CSV-FILE
           MOVE WS-WRITTEN TO WS-ED-COUNT
           DISPLAY 'LNXTRT  LOANS EXTRACTED ...... ' WS-ED-COUNT
           MOVE WS-TOT-PAST-DUE TO WS-ED-MONEY
           DISPLAY 'LNXTRT  PAST DUE EXTRACTED ... ' WS-ED-MONEY
           MOVE 0 TO RETURN-CODE
           STOP RUN.

       2000-WRITE-ROW.
           MOVE LN-BALANCE       TO ED-BAL
           MOVE LN-PAST-DUE      TO ED-PD
           MOVE LN-DAYS-PAST-DUE TO ED-DPD
           MOVE LN-LAST-PMT-AMT  TO ED-LPA
           MOVE SPACES TO CSV-LINE
           MOVE 1 TO WS-PTR
           STRING LN-ID                        DELIMITED BY SIZE
                  ','                          DELIMITED BY SIZE
                  LN-MEMBER-ID                 DELIMITED BY SIZE
                  ','                          DELIMITED BY SIZE
                  FUNCTION TRIM(LN-MEMBER-NAME) DELIMITED BY SIZE
                  ','                          DELIMITED BY SIZE
                  LN-PRODUCT                   DELIMITED BY SIZE
                  ','                          DELIMITED BY SIZE
                  LN-STATUS                    DELIMITED BY SIZE
                  ','                          DELIMITED BY SIZE
                  FUNCTION TRIM(ED-BAL)        DELIMITED BY SIZE
                  ','                          DELIMITED BY SIZE
                  FUNCTION TRIM(ED-PD)         DELIMITED BY SIZE
                  ','                          DELIMITED BY SIZE
                  FUNCTION TRIM(ED-DPD)        DELIMITED BY SIZE
                  ','                          DELIMITED BY SIZE
                  LN-BUCKET                    DELIMITED BY SIZE
                  ','                          DELIMITED BY SIZE
                  LN-NEXT-DUE                  DELIMITED BY SIZE
                  ','                          DELIMITED BY SIZE
                  LN-LAST-PMT-DATE             DELIMITED BY SIZE
                  ','                          DELIMITED BY SIZE
                  FUNCTION TRIM(ED-LPA)        DELIMITED BY SIZE
                  ','                          DELIMITED BY SIZE
                  WS-BUS-DATE                  DELIMITED BY SIZE
               INTO CSV-LINE WITH POINTER WS-PTR
           END-STRING
           WRITE CSV-LINE
           ADD 1 TO WS-WRITTEN
           ADD LN-PAST-DUE TO WS-TOT-PAST-DUE.

       8000-READ-NEXT.
           READ LOAN-FILE NEXT RECORD
               AT END SET END-OF-MASTER TO TRUE
           END-READ.
