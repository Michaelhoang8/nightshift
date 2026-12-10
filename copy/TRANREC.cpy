      *================================================================*
      * TRANREC   DAILY TRANSACTION FILE (FIXED 80)                    *
      *           H = HEADER, D = DETAIL, T = TRAILER                  *
      *================================================================*
       01  TRAN-REC.
           05  TR-REC-TYPE             PIC X(01).
               88  TR-IS-HEADER                  VALUE 'H'.
               88  TR-IS-DETAIL                  VALUE 'D'.
               88  TR-IS-TRAILER                 VALUE 'T'.
           05  TR-BODY                 PIC X(79).
           05  TR-DETAIL REDEFINES TR-BODY.
               10  TR-LOAN-ID          PIC X(10).
               10  TR-TYPE             PIC X(03).
                   88  TR-PAYMENT                VALUE 'PMT'.
                   88  TR-DRAW                   VALUE 'DSB'.
                   88  TR-FEE                    VALUE 'FEE'.
                   88  TR-REVERSAL               VALUE 'REV'.
                   88  TR-HARDSHIP-ON            VALUE 'HON'.
                   88  TR-HARDSHIP-OFF           VALUE 'HOF'.
                   88  TR-VALID-TYPE             VALUE 'PMT' 'DSB'
                                                 'FEE' 'REV'
                                                 'HON' 'HOF'.
               10  TR-AMOUNT           PIC 9(07)V99.
               10  TR-AMOUNT-X REDEFINES TR-AMOUNT
                                       PIC X(09).
               10  TR-EFF-DATE         PIC 9(08).
               10  TR-SEQ              PIC 9(06).
               10  TR-CHANNEL          PIC X(03).
               10  TR-REF              PIC X(16).
               10  FILLER              PIC X(24).
           05  TR-HEADER REDEFINES TR-BODY.
               10  TH-SOURCE           PIC X(08).
               10  TH-BUS-DATE         PIC 9(08).
               10  FILLER              PIC X(63).
           05  TR-TRAILER REDEFINES TR-BODY.
               10  TT-COUNT            PIC 9(07).
               10  TT-HASH             PIC 9(13)V99.
               10  FILLER              PIC X(57).
