       IDENTIFICATION DIVISION.
       PROGRAM-ID. DTUTIL.
      *================================================================*
      * DTUTIL    DATE ARITHMETIC SUBPROGRAM (CALLED, NOT A JOB STEP)  *
      *                                                                *
      *   NXDU  NEXT DUE DATE ONE MONTH AFTER DT-DATE-1, ON DAY        *
      *         DT-DAY, CLAMPED TO THE LAST DAY OF A SHORT MONTH       *
      *   MEND  DT-RESULT-FLAG = 'Y' WHEN DT-DATE-1 IS A MONTH END     *
      *   DIFF  DT-RESULT-DAYS = DT-DATE-2 MINUS DT-DATE-1 IN DAYS     *
      *                                                                *
      * DT-RC  00 OK, 08 INVALID DATE, 12 UNKNOWN FUNCTION             *
      *================================================================*
       DATA DIVISION.
       WORKING-STORAGE SECTION.
       01  WS-YEAR                     PIC 9(04).
       01  WS-MONTH                    PIC 9(02).
       01  WS-DAY                      PIC 9(02).
       01  WS-LAST-DAY                 PIC 9(02).
       01  WS-DATE                     PIC 9(08).
       01  WS-DATE-R REDEFINES WS-DATE.
           05  WS-DATE-YYYY            PIC 9(04).
           05  WS-DATE-MM              PIC 9(02).
           05  WS-DATE-DD              PIC 9(02).
       01  WS-INT-1                    PIC S9(09) COMP.
       01  WS-INT-2                    PIC S9(09) COMP.
       01  WS-NEXT-MONTH-1ST           PIC 9(08).

       LINKAGE SECTION.
       COPY DTPARM.

       PROCEDURE DIVISION USING DT-PARM.
       0000-MAIN.
           MOVE 0 TO DT-RC
           IF FUNCTION TEST-DATE-YYYYMMDD(DT-DATE-1) NOT = 0
               MOVE 8 TO DT-RC
               GOBACK
           END-IF
           EVALUATE DT-FUNCTION
               WHEN 'NXDU'  PERFORM 1000-NEXT-DUE
               WHEN 'MEND'  PERFORM 2000-MONTH-END
               WHEN 'DIFF'  PERFORM 3000-DIFF
               WHEN OTHER   MOVE 12 TO DT-RC
           END-EVALUATE
           GOBACK.

       1000-NEXT-DUE.
           MOVE DT-DATE-1 TO WS-DATE
           MOVE WS-DATE-YYYY TO WS-YEAR
           MOVE WS-DATE-MM   TO WS-MONTH
           ADD 1 TO WS-MONTH
           IF WS-MONTH > 12
               MOVE 1 TO WS-MONTH
               ADD 1 TO WS-YEAR
           END-IF
           PERFORM 9000-LAST-DAY-OF-MONTH
           IF DT-DAY > WS-LAST-DAY
               MOVE WS-LAST-DAY TO WS-DAY
           ELSE
               MOVE DT-DAY TO WS-DAY
           END-IF
           MOVE WS-YEAR  TO WS-DATE-YYYY
           MOVE WS-MONTH TO WS-DATE-MM
           MOVE WS-DAY   TO WS-DATE-DD
           MOVE WS-DATE  TO DT-RESULT-DATE.

       2000-MONTH-END.
           MOVE DT-DATE-1 TO WS-DATE
           MOVE WS-DATE-YYYY TO WS-YEAR
           MOVE WS-DATE-MM   TO WS-MONTH
           MOVE WS-DATE-DD   TO WS-DAY
           PERFORM 9000-LAST-DAY-OF-MONTH
           IF WS-DAY = WS-LAST-DAY
               MOVE 'Y' TO DT-RESULT-FLAG
           ELSE
               MOVE 'N' TO DT-RESULT-FLAG
           END-IF.

       3000-DIFF.
           IF FUNCTION TEST-DATE-YYYYMMDD(DT-DATE-2) NOT = 0
               MOVE 8 TO DT-RC
           ELSE
               COMPUTE WS-INT-1 = FUNCTION INTEGER-OF-DATE(DT-DATE-1)
               COMPUTE WS-INT-2 = FUNCTION INTEGER-OF-DATE(DT-DATE-2)
               COMPUTE DT-RESULT-DAYS = WS-INT-2 - WS-INT-1
           END-IF.

      *    LAST DAY OF WS-YEAR/WS-MONTH = DAY BEFORE THE 1ST OF NEXT
       9000-LAST-DAY-OF-MONTH.
           IF WS-MONTH = 12
               COMPUTE WS-NEXT-MONTH-1ST = (WS-YEAR + 1) * 10000
                                         + 101
           ELSE
               COMPUTE WS-NEXT-MONTH-1ST = WS-YEAR * 10000
                                         + (WS-MONTH + 1) * 100 + 1
           END-IF
           COMPUTE WS-INT-1 =
               FUNCTION INTEGER-OF-DATE(WS-NEXT-MONTH-1ST) - 1
           MOVE FUNCTION DATE-OF-INTEGER(WS-INT-1) TO WS-DATE
           MOVE WS-DATE-DD TO WS-LAST-DAY.
