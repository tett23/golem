$EMET build sum.emet -o - --dump-mssa 2>&1 >/dev/null | sed -n '/^ssa fn total__cps(/,/^}/p' | cut -c1-58
