      *================================================================*
      * LOANREC   LOAN MASTER RECORD                                   *
      *           INDEXED FILE CU.LOAN.MASTER, PRIME KEY LN-ID         *
      *           MONEY FIELDS ARE PACKED DECIMAL (COMP-3)             *
      *================================================================*
       01  LOAN-REC.
           05  LN-ID                   PIC X(10).
           05  LN-MEMBER-ID            PIC X(08).
           05  LN-MEMBER-NAME          PIC X(30).
           05  LN-PRODUCT              PIC X(03).
               88  LN-IS-AUTO                    VALUE 'AUT'.
               88  LN-IS-MORTGAGE                VALUE 'MTG'.
               88  LN-IS-PERSONAL                VALUE 'PER'.
               88  LN-IS-LOC                     VALUE 'LOC'.
           05  LN-STATUS               PIC X(01).
               88  LN-ACTIVE                     VALUE 'A'.
               88  LN-HARDSHIP                   VALUE 'H'.
               88  LN-CLOSED                     VALUE 'C'.
               88  LN-CHARGED-OFF                VALUE 'W'.
               88  LN-OPEN                       VALUE 'A' 'H'.
           05  LN-OPEN-DATE            PIC 9(08).
      *    TERMS IS MOVED AS A GROUP BY LNLOAD (SAME LAYOUT IN SEEDREC)
           05  LN-TERMS.
               10  LN-RATE             PIC 9V9(05).
               10  LN-DUE-DAY          PIC 9(02).
           05  LN-ORIG-AMT             PIC S9(09)V99 COMP-3.
           05  LN-CREDIT-LIMIT         PIC S9(09)V99 COMP-3.
           05  LN-BALANCE              PIC S9(09)V99 COMP-3.
           05  LN-ACCRUED-INT          PIC S9(07)V99 COMP-3.
           05  LN-FEES-DUE             PIC S9(07)V99 COMP-3.
           05  LN-INSTALLMENT          PIC S9(07)V99 COMP-3.
           05  LN-PAST-DUE             PIC S9(09)V99 COMP-3.
           05  LN-PREPAID              PIC S9(09)V99 COMP-3.
           05  LN-UNAPPLIED            PIC S9(07)V99 COMP-3.
           05  LN-NEXT-DUE             PIC 9(08).
           05  LN-DAYS-PAST-DUE        PIC 9(04).
           05  LN-BUCKET               PIC X(03).
               88  LN-CURRENT                    VALUE 'CUR'.
           05  LN-LAST-PMT-DATE        PIC 9(08).
           05  LN-LAST-PMT-AMT         PIC S9(07)V99 COMP-3.
           05  LN-LAST-ACCR-DATE       PIC 9(08).
           05  LN-OPEN-BAL             PIC S9(09)V99 COMP-3.
           05  LN-MTD-PAYMENTS         PIC S9(09)V99 COMP-3.
           05  LN-MTD-INTEREST         PIC S9(07)V99 COMP-3.
           05  LN-MTD-FEES             PIC S9(07)V99 COMP-3.
           05  LN-MTD-DRAWS            PIC S9(09)V99 COMP-3.
           05  FILLER                  PIC X(20).
