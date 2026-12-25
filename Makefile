# Build the COBOL programs into bin/ (the "load library").
# -debug turns on runtime checks, so bad numeric data stops a step with a
# data exception the way it would on the mainframe.
COBC     ?= cobc
COBFLAGS ?= -debug -I copy -A -U_FORTIFY_SOURCE
PROGRAMS := LNLOAD LNVAL LNPOST LNACCR LNSTMT LNXTRT LNDUMP LNFIX LNCRUMB

all: $(addprefix bin/,$(PROGRAMS)) bin/DTUTIL.so

bin/%: src/%.cbl $(wildcard copy/*.cpy) | bin
	$(COBC) -x $(COBFLAGS) -o $@ $<

bin/DTUTIL.so: src/DTUTIL.cbl copy/DTPARM.cpy | bin
	$(COBC) -m $(COBFLAGS) -o $@ $<

bin:
	mkdir -p bin

clean:
	rm -rf bin datasets inbound spool

.PHONY: all clean

# test-only fixture program
bin/BLANKRT: tests/cobol/BLANKRT.cbl copy/LOANREC.cpy | bin
	$(COBC) -x $(COBFLAGS) -o $@ $<

test: all bin/BLANKRT
	python3 -m pytest -q tests
	node --test crumbs/crumbs.test.mjs
.PHONY: test
