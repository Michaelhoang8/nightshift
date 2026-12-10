      *================================================================*
      * CTLREC    RUN CONTROL RECORD (CU.LOAN.CONTROL, ONE RECORD)     *
      *           STOPS A STEP FROM PROCESSING THE SAME DAY TWICE      *
      *================================================================*
       01  CTL-REC.
           05  CTL-LAST-POST-DATE      PIC 9(08).
           05  CTL-LAST-ACCR-DATE      PIC 9(08).
           05  CTL-LAST-STMT-DATE      PIC 9(08).
           05  FILLER                  PIC X(56).
