      *================================================================*
      * SEEDREC   LOAN LOAD / CONVERSION RECORD (FIXED 133, DISPLAY)   *
      *           USED FOR THE INITIAL LOAD AND FOR LOANS MIGRATED     *
      *           FROM OTHER INSTITUTIONS                              *
      *================================================================*
       01  SEED-REC.
           05  SD-ID                   PIC X(10).
           05  SD-MEMBER-ID            PIC X(08).
           05  SD-MEMBER-NAME          PIC X(30).
           05  SD-PRODUCT              PIC X(03).
           05  SD-OPEN-DATE            PIC 9(08).
           05  SD-TERMS.
               10  SD-RATE             PIC 9V9(05).
               10  SD-DUE-DAY          PIC 9(02).
           05  SD-ORIG-AMT             PIC 9(09)V99.
           05  SD-CREDIT-LIMIT         PIC 9(09)V99.
           05  SD-BALANCE              PIC 9(09)V99.
           05  SD-INSTALLMENT          PIC 9(07)V99.
           05  SD-NEXT-DUE             PIC 9(08).
           05  SD-PAST-DUE             PIC 9(07)V99.
           05  SD-DAYS-PAST-DUE        PIC 9(04).
           05  FILLER                  PIC X(03).
