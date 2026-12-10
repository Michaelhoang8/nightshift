      ******************************************************************
      * BLANKRT  TEST FIXTURE ONLY - NOT PART OF THE BATCH             *
      *          BLANKS THE INTEREST RATE OF ONE LOAN (KEY IN PARM),   *
      *          RECREATING THE MIGRATED RECORD FROM 18 NOV 2026 SO    *
      *          THE TESTS CAN DRIVE LNACCR INTO A DATA EXCEPTION.     *
      ******************************************************************
       IDENTIFICATION DIVISION.
       PROGRAM-ID. BLANKRT.
       ENVIRONMENT DIVISION.
       INPUT-OUTPUT SECTION.
       FILE-CONTROL.
           SELECT LOAN-FILE ASSIGN TO 'LOANMST'
               ORGANIZATION INDEXED
               ACCESS MODE RANDOM
               RECORD KEY LN-ID
               FILE STATUS IS WS-LOAN-STATUS.
       DATA DIVISION.
       FILE SECTION.
       FD  LOAN-FILE.
       COPY LOANREC.
       WORKING-STORAGE SECTION.
       01  WS-LOAN-STATUS              PIC X(02).
       PROCEDURE DIVISION.
           OPEN I-O LOAN-FILE
           ACCEPT LN-ID FROM COMMAND-LINE
           READ LOAN-FILE
               INVALID KEY
                   DISPLAY 'BLANKRT NOT FOUND ' LN-ID
                   MOVE 8 TO RETURN-CODE
                   CLOSE LOAN-FILE
                   STOP RUN
           END-READ
           MOVE SPACES TO LN-TERMS(1:6)
           REWRITE LOAN-REC
           CLOSE LOAN-FILE
           STOP RUN.
