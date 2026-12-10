      *================================================================*
      * DTPARM    PARAMETER BLOCK FOR CALL 'DTUTIL'                    *
      *================================================================*
       01  DT-PARM.
           05  DT-FUNCTION             PIC X(04).
      *        'NXDU' NEXT DUE DATE: ONE MONTH AFTER DT-DATE-1 ON
      *               DAY DT-DAY (CLAMPED TO THE MONTH'S LAST DAY)
      *        'MEND' IS DT-DATE-1 THE LAST DAY OF ITS MONTH (Y/N)
      *        'DIFF' DAYS FROM DT-DATE-1 TO DT-DATE-2
           05  DT-DATE-1               PIC 9(08).
           05  DT-DATE-2               PIC 9(08).
           05  DT-DAY                  PIC 9(02).
           05  DT-RESULT-DATE          PIC 9(08).
           05  DT-RESULT-DAYS          PIC S9(07).
           05  DT-RESULT-FLAG          PIC X(01).
           05  DT-RC                   PIC 9(02).
